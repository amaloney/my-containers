#Requires -Version 5.1
<#
.SYNOPSIS
  winget-free, no-elevation setup for VS Code, its preferences and (optionally) the MSVC Build Tools.

.DESCRIPTION
  This script never elevates and never asks for administrator rights. Every step runs as your own user.

  Components (-Install, default VSCode and Settings):
    VSCode      Latest stable VS Code, User setup. Installs to %LOCALAPPDATA%\Programs\Microsoft VS Code and adds
                `code` to PATH. Then installs -Extension.
    Settings    Applies the preferences in $script:VSCodeSettings to your VS Code settings.json. Keys you already
                have are kept unless -ForceSettings is given. The original file is backed up once as .bak.
    BuildTools  Visual Studio 2022 Build Tools (C++ workload, Windows 11 SDK) via Microsoft's own installer, run as
                YOUR user: it is never elevated (RunAsInvoker, no UAC prompt). Microsoft's documentation says the
                first install of the Visual Studio Installer needs administrator rights unless an administrator
                has enabled the AllowStandardUserControl policy, so this only works on a machine set up that
                way. If it fails, the exit code and the installer's log folder are reported. Opt-in only.

  Every download must carry a valid Microsoft Corporation signature before it is run. The script is safe to
  re-run: anything already present is skipped (VS Code updates itself). -Force reinstalls VS Code and re-runs
  the Build Tools installer.

  Add further machine-build steps as functions, then call them from Invoke-Main.

  If your execution policy blocks the script:
    powershell -ExecutionPolicy Bypass -File .\Install-VSCode.ps1

.EXAMPLE
  .\Install-VSCode.ps1
  .\Install-VSCode.ps1 -Install VSCode,Settings,BuildTools
  .\Install-VSCode.ps1 -Install Settings -ForceSettings
  .\Install-VSCode.ps1 -Extension ms-vscode-remote.remote-ssh
#>
[CmdletBinding()]
param(
    [ValidateSet('VSCode', 'Settings', 'BuildTools')]
    [string[]]$Install = @('VSCode', 'Settings'),
    [ValidateSet('Auto', 'x64', 'arm64')]
    [string]$Architecture = 'Auto',
    [ValidatePattern('\A[A-Za-z0-9][A-Za-z0-9-]*\.[A-Za-z0-9][A-Za-z0-9-]*\z')]
    [string[]]$Extension = @('ms-python.python', 'charliermarsh.ruff', 'ms-toolsai.jupyter'),
    [switch]$ForceSettings,
    [switch]$Force
)

$ErrorActionPreference = 'Stop'

if ($env:_INSTALL_VSCODE_RUNNING) {
    Write-Warning 'Already running in this session (or a previous run was killed). Open a new window and retry.'
    return
}
$env:_INSTALL_VSCODE_RUNNING = '1'

# Windows PowerShell 5.1 may default to older TLS versions; Microsoft's servers need TLS 1.2.
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor
    [Net.SecurityProtocolType]::Tls12

$script:UserInstallDir = [IO.Path]::Combine($env:LOCALAPPDATA, 'Programs', 'Microsoft VS Code')
$script:SystemInstallDir = [IO.Path]::Combine($env:ProgramFiles, 'Microsoft VS Code')
$script:WorkDir = [IO.Path]::Combine([IO.Path]::GetTempPath(), 'vscode-setup')
$script:Utf8 = New-Object Text.UTF8Encoding($false)
$script:SomethingFailed = $false

# VS Code preferences. Edit this table; re-run with -ForceSettings to push changes to an existing file.
$script:VSCodeSettings = [ordered]@{
    'terminal.integrated.scrollback' = 10000000
    # Telemetry, experiments and crash reporting off.
    'telemetry.telemetryLevel' = 'off'
    'workbench.enableExperiments' = $false
    'telemetry.enableCrashReporter' = $false
    # AI features off and the chat sidebar hidden.
    'github.copilot.enable' = @{ '*' = $false }
    'editor.inlineSuggest.enabled' = $false
    'chat.commandCenter.enabled' = $false
    'workbench.secondarySideBar.visible' = $false
    'github.copilot.chat.welcomeMessage' = 'never'
    # Line length.
    'editor.rulers' = @(120)
    'editor.wordWrapColumn' = 119
    # No welcome page or walkthroughs.
    'workbench.startupEditor' = 'none'
    'workbench.welcomePage.walkthroughs.openOnInstall' = $false
    'workbench.colorTheme' = 'Solarized Light'
    # NOTE: this lets VS Code run tasks and extensions from ANY folder you open without asking.
    'security.workspace.trust.enabled' = $false
    'window.restoreWindows' = 'all'
}

function Write-Step {
    param([string]$Message)
    Write-Host "==> $Message" -ForegroundColor Cyan
}

function Test-Selected {
    param([string]$Name)
    $Name -in $Install
}

# Runs a native program without letting its stderr trip $ErrorActionPreference = 'Stop' (Windows PowerShell 5.1).
function Invoke-Native {
    param([string]$File, [string[]]$Arguments)
    $previous = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $output = & $File @Arguments 2>&1
        $exitCode = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $previous
    }
    [pscustomobject]@{ ExitCode = $exitCode; Output = ($output | Out-String).Trim() }
}

# Downloads to a .tmp file and renames on success, so a partial download is never mistaken for the installer.
function Get-Download {
    param([string]$Url, [string]$Name, [long]$MinBytes)
    $null = New-Item -ItemType Directory -Path $script:WorkDir -Force
    $path = Join-Path $script:WorkDir $Name
    $staging = "$path.tmp"
    Write-Step "Downloading $Url"
    # The progress bar makes Invoke-WebRequest much slower in Windows PowerShell 5.1.
    $previous = $ProgressPreference
    $ProgressPreference = 'SilentlyContinue'
    try {
        Invoke-WebRequest -Uri $Url -OutFile $staging -UseBasicParsing -TimeoutSec 600
        if (([IO.FileInfo]$staging).Length -lt $MinBytes) {
            throw "The download is too small to be the real installer ($(([IO.FileInfo]$staging).Length) bytes)."
        }
        Move-Item -LiteralPath $staging -Destination $path -Force
    } finally {
        $ProgressPreference = $previous
        Remove-Item -LiteralPath $staging -Force -ErrorAction SilentlyContinue
    }
    $path
}

function Assert-MicrosoftSigned {
    param([string]$Path)
    $signature = Get-AuthenticodeSignature -LiteralPath $Path
    $subject = if ($signature.SignerCertificate) { $signature.SignerCertificate.Subject } else { '' }
    if ($signature.Status -ne 'Valid' -or $subject -notlike '*O=Microsoft Corporation*') {
        throw "$Path is not validly signed by Microsoft Corporation (status: $($signature.Status))."
    }
}

# Returns the path of code.cmd for an existing install (user first, then system), or $null.
function Get-InstalledCodeCmd {
    foreach ($dir in $script:UserInstallDir, $script:SystemInstallDir) {
        if ([IO.File]::Exists([IO.Path]::Combine($dir, 'Code.exe'))) {
            return [IO.Path]::Combine($dir, 'bin', 'code.cmd')
        }
    }
    $null
}

function Get-VSCodePlatform {
    if ($Architecture -eq 'x64') {
        return 'win32-x64-user'
    }
    if ($Architecture -eq 'arm64') {
        return 'win32-arm64-user'
    }
    $osArchitecture = [Runtime.InteropServices.RuntimeInformation]::OSArchitecture
    if ($osArchitecture -eq [Runtime.InteropServices.Architecture]::Arm64) {
        return 'win32-arm64-user'
    }
    'win32-x64-user'
}

function Install-VSCode {
    $existing = Get-InstalledCodeCmd
    if ($existing -and -not $Force) {
        Write-Host "VS Code is already installed ($existing). Use -Force to reinstall the latest build." `
            -ForegroundColor Yellow
    } else {
        $platform = Get-VSCodePlatform
        $installer = Get-Download -Url "https://update.code.visualstudio.com/latest/$platform/stable" `
            -Name "VSCodeUserSetup-$platform.exe" -MinBytes 10MB
        try {
            Assert-MicrosoftSigned -Path $installer
            Write-Step 'Installing VS Code (silent, current user)'
            $log = Join-Path $script:WorkDir 'vscode-install.log'
            $process = Start-Process -FilePath $installer -Wait -PassThru -ArgumentList @(
                '/VERYSILENT', '/NORESTART', '/SP-', '/SUPPRESSMSGBOXES', '/MERGETASKS=!runcode', "/LOG=`"$log`"")
            if ($process.ExitCode -ne 0) {
                throw "The VS Code installer exited with code $($process.ExitCode). See $log"
            }
            Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
        } finally {
            Remove-Item -LiteralPath $installer -Force -ErrorAction SilentlyContinue
        }
    }

    $codeCmd = Get-InstalledCodeCmd
    if (-not $codeCmd) {
        throw "The installer finished but Code.exe was not found under $script:UserInstallDir."
    }
    # New windows get the updated PATH from the installer; make `code` work in this one too.
    $binDir = Split-Path -Parent $codeCmd
    if (($env:Path -split ';') -notcontains $binDir) {
        $env:Path = "$binDir;$env:Path"
    }
    $version = Invoke-Native -File $codeCmd -Arguments @('--version')
    Write-Host "VS Code version: $(($version.Output -split "`r?`n")[0])" -ForegroundColor Green
    Install-VSCodeExtension -CodeCmd $codeCmd
}

# Extension problems are warnings: a flaky marketplace connection should not fail the whole setup.
function Install-VSCodeExtension {
    param([string]$CodeCmd)
    if ($Extension.Count -eq 0) {
        return
    }
    $listed = Invoke-Native -File $CodeCmd -Arguments @('--list-extensions')
    $installed = if ($listed.ExitCode -eq 0) { $listed.Output -split "`r?`n" } else { @() }
    foreach ($id in $Extension) {
        if ($installed -contains $id) {
            Write-Host "Extension $id is already installed." -ForegroundColor Yellow
            continue
        }
        Write-Step "Installing extension $id"
        $result = Invoke-Native -File $CodeCmd -Arguments @('--install-extension', $id, '--force')
        if ($result.ExitCode -ne 0) {
            Write-Warning "Could not install extension ${id}: $($result.Output)"
            $script:SomethingFailed = $true
        }
    }
}

# settings.json may contain comments and trailing commas (JSONC). Windows PowerShell 5.1 cannot parse those, and a
# simple regex would damage strings such as "**/*.pyc", so this scanner only acts outside of string literals.
function Remove-JsoncExtras {
    param([string]$Text)
    $builder = New-Object Text.StringBuilder
    $inString = $false
    $length = $Text.Length
    for ($i = 0; $i -lt $length; $i++) {
        $c = $Text[$i]
        $next = if ($i + 1 -lt $length) { $Text[$i + 1] } else { [char]0 }
        if ($inString) {
            $null = $builder.Append($c)
            if ($c -eq [char]'\' -and $i + 1 -lt $length) {
                $i++
                $null = $builder.Append($Text[$i])
            } elseif ($c -eq [char]'"') {
                $inString = $false
            }
            continue
        }
        if ($c -eq [char]'"') {
            $inString = $true
            $null = $builder.Append($c)
        } elseif ($c -eq [char]'/' -and $next -eq [char]'/') {
            while ($i -lt $length -and $Text[$i] -ne [char]"`n") {
                $i++
            }
            $null = $builder.Append("`n")
        } elseif ($c -eq [char]'/' -and $next -eq [char]'*') {
            $end = $Text.IndexOf('*/', $i + 2)
            $i = if ($end -lt 0) { $length } else { $end + 1 }
        } elseif ($c -eq [char]',') {
            $j = $i + 1
            while ($j -lt $length -and [char]::IsWhiteSpace($Text[$j])) {
                $j++
            }
            $closes = $j -lt $length -and ($Text[$j] -eq [char]'}' -or $Text[$j] -eq [char]']')
            if (-not $closes) {
                $null = $builder.Append($c)
            }
        } else {
            $null = $builder.Append($c)
        }
    }
    $builder.ToString()
}

function Set-VSCodeSettings {
    $path = [IO.Path]::Combine($env:APPDATA, 'Code', 'User', 'settings.json')
    $current = [ordered]@{}
    if ([IO.File]::Exists($path)) {
        $raw = [IO.File]::ReadAllText($path)
        if (-not [string]::IsNullOrWhiteSpace($raw)) {
            try {
                $parsed = (Remove-JsoncExtras -Text $raw) | ConvertFrom-Json
            } catch {
                # Never overwrite a file we could not read: it holds the user's own settings.
                Write-Warning "Could not parse $path, so it was left untouched: $($_.Exception.Message)"
                $script:SomethingFailed = $true
                return
            }
            foreach ($property in $parsed.PSObject.Properties) {
                $current[$property.Name] = $property.Value
            }
        }
    }

    $changed = 0
    foreach ($key in $script:VSCodeSettings.Keys) {
        if ($ForceSettings -or -not $current.Contains($key)) {
            $current[$key] = $script:VSCodeSettings[$key]
            $changed++
        }
    }
    if ($changed -eq 0) {
        Write-Host 'VS Code settings already contain every managed key. Use -ForceSettings to overwrite.' `
            -ForegroundColor Yellow
        return
    }

    $null = New-Item -ItemType Directory -Path (Split-Path -Parent $path) -Force
    if ([IO.File]::Exists($path) -and -not [IO.File]::Exists("$path.bak")) {
        Copy-Item -LiteralPath $path -Destination "$path.bak"
        Write-Host "Backed up the original settings to $path.bak (comments are not kept in the rewritten file)."
    }
    Write-Step "Writing $changed VS Code setting(s) to $path"
    [IO.File]::WriteAllText($path, ($current | ConvertTo-Json -Depth 10), $script:Utf8)
}

# Returns the install path of a Visual Studio instance that has the C++ x86/x64 toolset, or $null.
function Get-VCToolsPath {
    $vswhere = [IO.Path]::Combine(${env:ProgramFiles(x86)}, 'Microsoft Visual Studio', 'Installer', 'vswhere.exe')
    if (-not [IO.File]::Exists($vswhere)) {
        return $null
    }
    $result = Invoke-Native -File $vswhere -Arguments @(
        '-products', '*', '-requires', 'Microsoft.VisualStudio.Component.VC.Tools.x86.x64',
        '-property', 'installationPath')
    if ($result.ExitCode -ne 0 -or [string]::IsNullOrWhiteSpace($result.Output)) {
        return $null
    }
    ($result.Output -split "`r?`n")[0]
}

# Never elevates. The bootstrapper's manifest asks for administrator rights, which would raise a UAC prompt;
# RunAsInvoker (for this child process only) makes Windows start it with the current user's own rights instead,
# so anything that genuinely needs admin simply fails and is reported. Uses --passive, not --quiet, because
# Microsoft documents --quiet as unavailable to standard users.
function Install-BuildTools {
    $existing = Get-VCToolsPath
    if ($existing -and -not $Force) {
        Write-Host "VS 2022 Build Tools with the C++ toolset are already installed ($existing)." -ForegroundColor Yellow
        return
    }
    $installer = Get-Download -Url 'https://aka.ms/vs/17/release/vs_BuildTools.exe' `
        -Name 'vs_BuildTools.exe' -MinBytes 1MB
    try {
        Assert-MicrosoftSigned -Path $installer
        Write-Step 'Installing VS 2022 Build Tools as the current user (C++ workload, Windows 11 SDK)'
        Write-Host 'This can take several minutes; the installer shows its own progress window.' -ForegroundColor Gray
        $previousLayer = $env:__COMPAT_LAYER
        $env:__COMPAT_LAYER = 'RunAsInvoker'
        try {
            $process = Start-Process -FilePath $installer -Wait -PassThru -ArgumentList @(
                '--passive', '--wait', '--norestart', '--nocache',
                '--add', 'Microsoft.VisualStudio.Workload.VCTools',
                '--add', 'Microsoft.VisualStudio.Component.VC.Tools.x86.x64',
                '--add', 'Microsoft.VisualStudio.Component.Windows11SDK.22621')
        } finally {
            $env:__COMPAT_LAYER = $previousLayer
        }
        # 3010 means success, but Windows wants a restart.
        if ($process.ExitCode -notin 0, 3010) {
            throw ("The Build Tools installer exited with code $($process.ExitCode). Without administrator rights " +
                "this is expected unless the machine allows standard users to use the Visual Studio Installer " +
                "(AllowStandardUserControl). Installer logs: $env:TEMP\dd_*.log")
        }
        if ($process.ExitCode -eq 3010) {
            Write-Warning 'The Build Tools installed, but Windows needs a restart before using them.'
        }
    } finally {
        Remove-Item -LiteralPath $installer -Force -ErrorAction SilentlyContinue
    }
    $vcTools = Get-VCToolsPath
    if (-not $vcTools) {
        throw 'The installer finished but vswhere does not report the C++ toolset (VC.Tools.x86.x64).'
    }
    Write-Host "Verified C++ toolset at: $vcTools" -ForegroundColor Green
}

function Invoke-Main {
    if (Test-Selected 'VSCode') {
        Install-VSCode
    }
    if (Test-Selected 'Settings') {
        Set-VSCodeSettings
    }
    if (Test-Selected 'BuildTools') {
        Install-BuildTools
    }
    # Add further machine-build steps here, one function per step, each safe to re-run.
}

try {
    Invoke-Main
} catch {
    # Write-Error would itself throw under $ErrorActionPreference = 'Stop', so the exit code would never be set.
    Write-Host "Failed: $_" -ForegroundColor Red
    exit 1
} finally {
    $env:_INSTALL_VSCODE_RUNNING = $null
}
if ($script:SomethingFailed) {
    Write-Host 'Finished with warnings (see above).' -ForegroundColor Yellow
    exit 2
}
Write-Host 'Done.' -ForegroundColor Green
exit 0
