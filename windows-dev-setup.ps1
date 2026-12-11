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
    Psmux       psmux (tmux for Windows: psmux, pmux, tmux commands) from its GitHub release zip. No cargo and no
                MSVC needed. Installed to %LOCALAPPDATA%\Programs\Psmux and added to your USER PATH.
    Ripgrep     ripgrep (`rg`, fast recursive grep) from the BurntSushi/ripgrep release zip (MSVC build).
                Installed to %LOCALAPPDATA%\Programs\Ripgrep and added to your USER PATH.
    Neovim      Neovim (`nvim`) from the neovim/neovim release zip. Installed to
                %LOCALAPPDATA%\Programs\Neovim and its bin folder is added to your USER PATH.
    Yazi        Yazi terminal file manager (`yazi`, `ya`) from the sxyazi/yazi release zip. Installed to
                %LOCALAPPDATA%\Programs\Yazi and added to your USER PATH. Theme and config come in a later step.
    Eza         eza (`eza`, a modern `ls`) from the eza-community/eza release zip. Installed to
                %LOCALAPPDATA%\Programs\Eza and added to your USER PATH. Only an x64 Windows build is
                published; it also runs on Windows on ARM through emulation.
    TreeSitter  tree-sitter CLI (`tree-sitter`) from the tree-sitter/tree-sitter release (a single gzipped exe).
                Installed to %LOCALAPPDATA%\Programs\TreeSitter and added to your USER PATH. Compiling grammars
                (which Neovim's nvim-treesitter does) also needs a C compiler, e.g. the BuildTools step.
    Starship    Starship prompt (`starship`) from the starship/starship release zip. Installed to
                %LOCALAPPDATA%\Programs\Starship and added to your USER PATH. It does nothing until your shell
                profile runs `starship init`; that comes with the config step.
    PowerShell7 PowerShell 7 (`pwsh`) from the PowerShell/PowerShell release zip (not the MSI/MSIX, which need
                elevation or the Store). Installed to %LOCALAPPDATA%\Programs\PowerShell7 and added to your USER
                PATH. It sits beside Windows PowerShell 5.1; it does not replace it.
    NerdFont    A Nerd Font (patched with the icons Eza, Starship, Yazi and Neovim use) from the ryanoasis/nerd-fonts
                release (releases/download/<-NerdFontVersion>/<-NerdFontName>.zip).
                Default SourceCodePro (family "SauceCodePro Nerd Font") at v3.5.1; pass -NerdFontVersion latest
                for the newest release, or another name from https://www.nerdfonts.com/font-downloads. Installed for
                YOUR user only: files go to %LOCALAPPDATA%\Microsoft\Windows\Fonts and are registered under HKCU
                (Windows 10 1809 or later). Select the font in your terminal and editor yourself (config step).
    Miniconda   Anaconda's official Miniconda installer for Windows, run silently for YOUR user only
                (JustMe, RunAsInvoker, no UAC) into %USERPROFILE%\miniconda3. It is NOT added to PATH and NOT
                registered as the system Python (shell integration comes with the config step). The installer must
                carry a valid Anaconda, Inc. signature. Also sets the user variable PYTHONUTF8=1.
    CondaTools  Installs constructor, conda-build and nodejs into the base environment of that Miniconda. Anaconda's
                default channels require accepting Anaconda's Terms of Service first: do it yourself with
                `conda tos accept`, or pass -AcceptCondaTos to say YOU accept them (it only sets
                CONDA_PLUGINS_AUTO_ACCEPT_TOS=yes for this one conda call).
    Git         Git for Windows, the official installer that git-scm.com links to (git-for-windows/git release),
                installed for YOUR user only (/CURRENTUSER, RunAsInvoker, no UAC prompt) to
                %LOCALAPPDATA%\Programs\Git. Its `cmd` folder goes on your USER PATH, and the user variable
                YAZI_FILE_ONE is set to the bundled usr\bin\file.exe, which Yazi uses to detect file types.
    DotNet      .NET SDK (default channel 10.0, -DotNetChannel to change) from Microsoft's official zip, the same
                build dotnet-install.ps1 fetches. No installer runs, so nothing elevates. Unpacked to
                %LOCALAPPDATA%\Microsoft\dotnet (other SDKs already there are kept), checked against the SHA-512
                in Microsoft's release metadata and dotnet.exe's Microsoft signature. Sets the user variable
                DOTNET_ROOT and adds the folder to your USER PATH. Windows puts the machine PATH first, so a
                dotnet in Program Files would still win; a marked block in both PowerShell profiles therefore puts
                this SDK first in every PowerShell session and the programs it starts (configs\powershell's
                profile carries the same block). cmd.exe and apps started from Explorer still see the machine one.
                Ends by building a throwaway console project with the `dotnet` PATH resolves.
    NetFxRefs   .NET Framework reference assemblies (what the Developer Pack provides for building) from Microsoft's
                Microsoft.NETFramework.ReferenceAssemblies.net<ver> NuGet package, so no installer and no
                elevation. -NetFxVersion picks the versions (462, 472, 48, 481; default 462). Each goes to
                %LOCALAPPDATA%\Microsoft\NetFxRefAssemblies\.NETFramework\v4.x after the SHA-512 nuget.org publishes
                and mscorlib.dll's Microsoft signature are checked. Build with
                -p:TargetFrameworkRootPath=<that NetFxRefAssemblies folder>, or pass -SetNetFxRootPath to set it as
                a user variable for every build (then Framework versions NOT installed here stop resolving).
                Ends by building a throwaway net4.x console project with the per-user dotnet, if installed. The
                .NET Framework runtime itself is not installed: Windows already ships 4.8.

  Configuration (-Configure, default none; add names one at a time as each tool is confirmed):
    WindowsTerminal  Sets profiles.defaults.font.face in Windows Terminal's settings.json to -TerminalFontFace
                     (default "SauceCodePro Nerd Font Mono", the Mono variant of the NerdFont step). Other settings
                     and the file's own content are kept; the original is backed up once as settings.json.bak.
                     Then reads the file back and reports whether the font is applied.

    Yazi             Applies Yazi's config in %APPDATA%\yazi\config. If -ConfigSource <folder> has a `yazi`
                     subfolder, its files (yazi.toml, theme.toml, keymap.toml, init.lua, package.toml, plugins and
                     so on) are copied there as they are, with a one-time .bak of any file they replace. Without
                     one, a default is written (gruvbox-dark flavor, hidden files shown) but only for files you
                     do not already have. `ya pkg` then fetches the flavors/plugins named by package.toml (it
                     needs Git). Finally every file is checked on disk.
                     Keep personal dotfiles outside the public repo and pass their folder with -ConfigSource.

    Eza              Copies `eza\theme.yml` (and any other files) from -ConfigSource into %APPDATA%\eza and sets
                     the user variable EZA_CONFIG_DIR to that folder, so eza finds it on Windows. Needs
                     -ConfigSource. Verifies the files on disk and the variable.

    Starship         Adds a marked block to the PowerShell 7 and Windows PowerShell profiles that runs
                     `starship init powershell` (only when starship is on PATH), and copies
                     `starship\starship.toml` from -ConfigSource, if present, to %USERPROFILE%\.config\.
                     Profiles are found through your real Documents folder (OneDrive-safe), backed up once as
                     .bak, and the block is replaced, not duplicated, on re-runs. Then checks each profile and
                     the execution policy.

    Conda            Copies `conda\condarc` (or `conda\.condarc`) from -ConfigSource to %USERPROFILE%\.condarc
                     (a replaced file is kept once as .condarc.bak), then asks conda itself to read it:
                     `conda config --show-sources` and `--show solver`. A setting conda cannot load (for example
                     `solver: rattler` without the conda-rattler-solver package) is reported. Needs Miniconda.
                     `auto_accept_tos: true` in your condarc counts as YOU accepting Anaconda's terms.

    Git              Applies `git\config` from -ConfigSource to your global git config (%USERPROFILE%\.gitconfig)
                     key by key, so settings you already have are kept (the file is backed up once as .bak).
                     Empty values are skipped. user.name and user.email come from -GitUserName / -GitUserEmail
                     (keep them out of the public repo); without them the script only checks that git already
                     has them and warns if not. Reads every key back with `git config --global --get`.

    PowerShell       Copies `powershell\Microsoft.PowerShell_profile.ps1` from -ConfigSource over the PowerShell 7
                     and Windows PowerShell profiles (found through your real Documents folder, backed up once as
                     .bak). That profile starts Starship itself, so the Starship step then leaves its own block
                     out, and any block it added earlier is removed by this copy. The profile calls conda.exe, so
                     Miniconda's Scripts folder is added to your USER PATH when Miniconda is installed. Checks
                     the files, PATH, pwsh and the execution policy.

    Psmux            Copies `psmux\psmux.conf` to %USERPROFILE%\.psmux.conf, the first file psmux looks for
                     (backed up once as .bak). Verifies the file; warns if the config's default shell (pwsh) or
                     psmux is not on PATH.

    Ruff             Copies `ruff\ruff.toml` to %APPDATA%\ruff\ruff.toml, ruff's user-level config on Windows.
                     Ruff uses it only for files that have no project config (pyproject.toml / ruff.toml) above
                     them. It does not merge into project configs unless a project config `extend`s it.

    Neovim           Copies the whole `nvim` folder from -ConfigSource (it must hold init.lua) into
                     %LOCALAPPDATA%\nvim, where Neovim looks on Windows. Replaced files get a one-time .bak, every
                     file is hash-checked after the copy. Plugins are NOT installed by this script: the first
                     `nvim` start bootstraps lazy.nvim, which needs git on PATH (and Mason needs node and python
                     on PATH for some tools).

    All              Runs WindowsTerminal plus every step above whose folder exists in -ConfigSource (a step with
                     no folder there, such as Yazi today, is skipped and listed). It can be combined with nothing
                     else; list steps by name instead when you want only some.

  -ConfigSource is a folder holding one sub-folder per tool (yazi, eza, starship, conda, git, powershell, psmux,
  ruff, nvim), e.g. your repo's `configs`.

  Tools are added to this script ONE AT A TIME. Each GitHub tool is a row in $script:GitHubTools. Downloads from
  GitHub must match the SHA-256 that GitHub publishes for the release asset (or its .sha256 file); without
  one the install is refused unless you pass -AllowUnverifiedDownloads. Set GITHUB_TOKEN if GitHub's anonymous
  API rate limit blocks you on a shared network.

  Every Microsoft download must carry a valid Microsoft Corporation signature before it is run. The script is safe to
  re-run: anything already present is skipped (VS Code updates itself). -Force reinstalls VS Code and re-runs
  the Build Tools installer.

  Add further machine-build steps as functions, then call them from Invoke-Main.

  If your execution policy blocks the script:
    powershell -ExecutionPolicy Bypass -File .\windows-dev-setup.ps1

.EXAMPLE
  .\windows-dev-setup.ps1
  .\windows-dev-setup.ps1 -Install VSCode,Settings,BuildTools
  .\windows-dev-setup.ps1 -Install Psmux,Ripgrep,Neovim,Yazi,Git,Eza,TreeSitter,Starship,PowerShell7,NerdFont
  .\windows-dev-setup.ps1 -Install Miniconda,CondaTools -AcceptCondaTos
  .\windows-dev-setup.ps1 -Install DotNet
  .\windows-dev-setup.ps1 -Install DotNet,NetFxRefs -NetFxVersion 462,48 -SetNetFxRootPath
  .\windows-dev-setup.ps1 -Install NerdFont -Configure WindowsTerminal
  .\windows-dev-setup.ps1 -Configure Eza,Starship,Conda,Psmux,Ruff,PowerShell -ConfigSource C:\path\to\configs
  .\windows-dev-setup.ps1 -Configure All -ConfigSource C:\path\to\configs `
    -GitUserName 'A B' -GitUserEmail a@b.c
  .\windows-dev-setup.ps1 -Configure Git -ConfigSource C:\path\to\configs -GitUserName 'A B' -GitUserEmail a@b.c
  .\windows-dev-setup.ps1 -Install Settings -ForceSettings
  .\windows-dev-setup.ps1 -Extension ms-vscode-remote.remote-ssh
#>
[CmdletBinding()]
param(
    [ValidateSet(
        'VSCode', 'Settings', 'BuildTools', 'Psmux', 'Ripgrep', 'Neovim', 'Yazi', 'Git', 'Eza', 'TreeSitter',
        'Starship', 'PowerShell7', 'NerdFont', 'Miniconda', 'CondaTools', 'DotNet', 'NetFxRefs')]
    [string[]]$Install = @('VSCode', 'Settings'),
    [ValidatePattern('\A[0-9]+\.[0-9]+\z')]
    [string]$DotNetChannel = '10.0',
    [ValidateSet('462', '472', '48', '481')]
    [string[]]$NetFxVersion = @('462'),
    [switch]$SetNetFxRootPath,
    [ValidateSet('Auto', 'x64', 'arm64')]
    [string]$Architecture = 'Auto',
    [ValidatePattern('\A[A-Za-z0-9][A-Za-z0-9-]*\.[A-Za-z0-9][A-Za-z0-9-]*\z')]
    [string[]]$Extension = @('ms-python.python', 'charliermarsh.ruff', 'ms-toolsai.jupyter'),
    [ValidatePattern('\A[A-Za-z0-9]+\z')]
    [string]$NerdFontName = 'SourceCodePro',
    [ValidatePattern('\A(latest|v[0-9]+(\.[0-9]+)+)\z')]
    [string]$NerdFontVersion = 'v3.5.1',
    [ValidateSet(
        'WindowsTerminal', 'Yazi', 'Eza', 'Starship', 'Conda', 'Git', 'PowerShell', 'Psmux', 'Ruff', 'Neovim',
        'All')]
    [string[]]$Configure = @(),
    [string]$TerminalFontFace = 'SauceCodePro Nerd Font Mono',
    [string]$ConfigSource,
    [string]$GitUserName,
    [string]$GitUserEmail,
    [switch]$AcceptCondaTos,
    [switch]$ForceSettings,
    [switch]$AllowUnverifiedDownloads,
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

# -Configure All: WindowsTerminal (needs no folder) plus each step whose folder exists in -ConfigSource.
if ($Configure -contains 'All') {
    $configFolders = [ordered]@{
        Yazi = 'yazi'; Eza = 'eza'; Starship = 'starship'; Conda = 'conda'; Git = 'git'
        PowerShell = 'powershell'; Psmux = 'psmux'; Ruff = 'ruff'; Neovim = 'nvim'
    }
    $expanded = @('WindowsTerminal')
    $skipped = @()
    foreach ($name in $configFolders.Keys) {
        if ($ConfigSource -and [IO.Directory]::Exists((Join-Path $ConfigSource $configFolders[$name]))) {
            $expanded += $name
        } else {
            $skipped += $name
        }
    }
    $Configure = $expanded
    Write-Host "-Configure All: $($expanded -join ', ')" -ForegroundColor Cyan
    if ($skipped.Count -gt 0) {
        Write-Host "  skipped (no folder in -ConfigSource): $($skipped -join ', ')" -ForegroundColor Yellow
    }
}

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

# GitHub-release tools. One row per tool, added one at a time. Pattern picks the zip for each architecture,
# Exe is the file whose folder goes on PATH. The zip is unpacked as-is into %LOCALAPPDATA%\Programs\<Name>.
$script:ToolsRoot = [IO.Path]::Combine($env:LOCALAPPDATA, 'Programs')

# Profile block for -Install DotNet. Keep it identical to the dotnet block in configs\powershell's profile, which
# -Configure PowerShell copies over this one.
$script:DotNetProfileLines = @(
    '# Per-user .NET SDK first on PATH, ahead of a machine-wide dotnet in Program Files.',
    '$userDotNet = Join-Path $env:LOCALAPPDATA ''Microsoft\dotnet''',
    'if (Test-Path -LiteralPath (Join-Path $userDotNet ''dotnet.exe'')) {',
    '    $env:DOTNET_ROOT = $userDotNet',
    '    $env:Path = (@($userDotNet) + @($env:Path -split '';'' |',
    '            Where-Object { $_ -and $_.TrimEnd(''\'') -ine $userDotNet })) -join '';''',
    '}')

# -Install NetFxRefs: one shared root, so a single TargetFrameworkRootPath covers every installed version.
$script:NetFxRefsRoot = [IO.Path]::Combine($env:LOCALAPPDATA, 'Microsoft', 'NetFxRefAssemblies')
$script:NetFxRefsPackageVersion = '1.0.3'
$script:NetFxFolders = @{ '462' = 'v4.6.2'; '472' = 'v4.7.2'; '48' = 'v4.8'; '481' = 'v4.8.1' }
$script:GitHubTools = [ordered]@{
    Psmux = @{
        Repo = 'marlocarlo/psmux'
        Pattern = @{ x64 = '(?i)windows-x64.*\.zip\z'; arm64 = '(?i)windows-arm64.*\.zip\z' }
        Exe = 'psmux.exe'
    }
    Ripgrep = @{
        Repo = 'BurntSushi/ripgrep'
        Pattern = @{ x64 = '(?i)x86_64-pc-windows-msvc\.zip\z'; arm64 = '(?i)aarch64-pc-windows-msvc\.zip\z' }
        Exe = 'rg.exe'
    }
    Neovim = @{
        Repo = 'neovim/neovim'
        Pattern = @{ x64 = '(?i)\Anvim-win64\.zip\z'; arm64 = '(?i)\Anvim-win-arm64\.zip\z' }
        Exe = 'nvim.exe'
    }
    Yazi = @{
        Repo = 'sxyazi/yazi'
        Pattern = @{
            x64 = '(?i)\Ayazi-x86_64-pc-windows-msvc\.zip\z'
            arm64 = '(?i)\Ayazi-aarch64-pc-windows-msvc\.zip\z'
        }
        Exe = 'yazi.exe'
    }
    Eza = @{
        Repo = 'eza-community/eza'
        # Only an x64 Windows build is published; Windows on ARM runs it under emulation.
        Pattern = @{
            x64 = '(?i)\Aeza\.exe_x86_64-pc-windows-gnu\.zip\z'
            arm64 = '(?i)\Aeza\.exe_x86_64-pc-windows-gnu\.zip\z'
        }
        Exe = 'eza.exe'
    }
    TreeSitter = @{
        Repo = 'tree-sitter/tree-sitter'
        # The asset is one gzipped exe (not a zip); it is decompressed to tree-sitter.exe.
        Pattern = @{ x64 = '(?i)\Atree-sitter-windows-x64\.gz\z'; arm64 = '(?i)\Atree-sitter-windows-arm64\.gz\z' }
        Exe = 'tree-sitter.exe'
    }
    Starship = @{
        Repo = 'starship/starship'
        Pattern = @{
            x64 = '(?i)\Astarship-x86_64-pc-windows-msvc\.zip\z'
            arm64 = '(?i)\Astarship-aarch64-pc-windows-msvc\.zip\z'
        }
        Exe = 'starship.exe'
    }
    PowerShell7 = @{
        Repo = 'PowerShell/PowerShell'
        Pattern = @{
            x64 = '(?i)\APowerShell-[0-9.]+-win-x64\.zip\z'
            arm64 = '(?i)\APowerShell-[0-9.]+-win-arm64\.zip\z'
        }
        Exe = 'pwsh.exe'
    }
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

# Returns 'x64' or 'arm64'.
function Get-ArchKey {
    if ($Architecture -ne 'Auto') {
        return $Architecture
    }
    $osArchitecture = [Runtime.InteropServices.RuntimeInformation]::OSArchitecture
    if ($osArchitecture -eq [Runtime.InteropServices.Architecture]::Arm64) {
        return 'arm64'
    }
    'x64'
}

function Get-VSCodePlatform {
    "win32-$(Get-ArchKey)-user"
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

# Reads settings.json back from disk and reports, key by key, whether the managed value is what VS Code will use.
function Test-VSCodeSettings {
    $path = [IO.Path]::Combine($env:APPDATA, 'Code', 'User', 'settings.json')
    if (-not [IO.File]::Exists($path)) {
        Write-Warning "Verify: $path does not exist, so no VS Code setting is applied."
        $script:SomethingFailed = $true
        return
    }
    try {
        $actual = (Remove-JsoncExtras -Text ([IO.File]::ReadAllText($path))) | ConvertFrom-Json
    } catch {
        Write-Warning "Verify: could not parse $path : $($_.Exception.Message)"
        $script:SomethingFailed = $true
        return
    }
    $applied = 0
    $kept = @()
    foreach ($key in $script:VSCodeSettings.Keys) {
        $property = $actual.PSObject.Properties[$key]
        $want = ConvertTo-Json -InputObject $script:VSCodeSettings[$key] -Compress -Depth 10
        $have = if ($property) { ConvertTo-Json -InputObject $property.Value -Compress -Depth 10 } else { '(missing)' }
        if ($have -eq $want) {
            $applied++
        } else {
            $kept += "$key = $have (wanted $want)"
        }
    }
    Write-Host "Verify: $applied of $($script:VSCodeSettings.Count) VS Code settings match." -ForegroundColor Green
    foreach ($line in $kept) {
        Write-Host "  differs: $line" -ForegroundColor Yellow
    }
    if ($kept.Count -gt 0) {
        Write-Host '  Your own values were kept. Use -ForceSettings to replace them.' -ForegroundColor Yellow
    }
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

# Zip extraction that refuses any entry that would land outside the destination (zip-slip).
function Expand-ZipSafely {
    param([string]$ZipPath, [string]$Destination)
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $null = New-Item -ItemType Directory -Path $Destination -Force
    $root = [IO.Path]::GetFullPath($Destination).TrimEnd('\') + '\'
    $archive = [IO.Compression.ZipFile]::OpenRead($ZipPath)
    try {
        foreach ($entry in $archive.Entries) {
            $target = [IO.Path]::GetFullPath([IO.Path]::Combine($Destination, $entry.FullName))
            if (-not $target.StartsWith($root, [StringComparison]::OrdinalIgnoreCase)) {
                throw "The archive contains an unsafe path: $($entry.FullName)"
            }
            if ($entry.Name -eq '') {
                $null = New-Item -ItemType Directory -Path $target -Force
                continue
            }
            $null = New-Item -ItemType Directory -Path (Split-Path -Parent $target) -Force
            [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $target, $true)
        }
    } finally {
        $archive.Dispose()
    }
}

# Tells running programs (Explorer, so new terminals) that environment variables changed. Best effort: Add-Type can
# be blocked on locked-down machines, in which case a new sign-in picks the change up.
$script:NativeMethods = @'
[DllImport("user32.dll", SetLastError = true, CharSet = CharSet.Auto)]
public static extern IntPtr SendMessageTimeout(
    IntPtr hWnd, uint Msg, UIntPtr wParam, string lParam,
    uint fuFlags, uint uTimeout, out UIntPtr lpdwResult);
[DllImport("gdi32.dll", CharSet = CharSet.Unicode)]
public static extern int AddFontResourceW(string lpFileName);
'@

# Decompresses a single-file .gz (e.g. tree-sitter-windows-x64.gz) to $Destination, creating its folder.
function Expand-GzipFile {
    param([string]$Path, [string]$Destination)
    $null = New-Item -ItemType Directory -Path (Split-Path -Parent $Destination) -Force
    $source = [IO.File]::OpenRead($Path)
    try {
        $gzip = New-Object IO.Compression.GZipStream($source, [IO.Compression.CompressionMode]::Decompress)
        try {
            $output = [IO.File]::Create($Destination)
            try {
                $gzip.CopyTo($output)
            } finally {
                $output.Dispose()
            }
        } finally {
            $gzip.Dispose()
        }
    } finally {
        $source.Dispose()
    }
}

function Send-EnvironmentChange {
    try {
        if (-not ('PanelSetup.NativeMethods' -as [type])) {
            Add-Type -Namespace PanelSetup -Name NativeMethods -MemberDefinition $script:NativeMethods
        }
        $result = [UIntPtr]::Zero
        $null = [PanelSetup.NativeMethods]::SendMessageTimeout(
            [IntPtr]0xffff, 0x1a, [UIntPtr]::Zero, 'Environment', 2, 5000, [ref]$result)
    } catch {
        Write-Warning 'Could not broadcast the PATH change. Open a new terminal, or sign out and in.'
    }
}

# Adds a folder to the USER PATH (HKCU, no elevation) without expanding or damaging existing entries.
function Add-UserPath {
    param([string]$Directory)
    $normalized = $Directory.TrimEnd('\')
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment', $true)
    try {
        $none = [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames
        $entries = @(([string]$key.GetValue('Path', '', $none)) -split ';' | Where-Object { $_ })
        $present = $entries | Where-Object {
            [Environment]::ExpandEnvironmentVariables($_).TrimEnd('\') -ieq $normalized
        }
        if (-not $present) {
            $value = ($entries + $normalized) -join ';'
            $key.SetValue('Path', $value, [Microsoft.Win32.RegistryValueKind]::ExpandString)
            Write-Host "Added $normalized to your user PATH." -ForegroundColor Gray
            Send-EnvironmentChange
        }
    } finally {
        $key.Dispose()
    }
    if (($env:Path -split ';') -notcontains $normalized) {
        $env:Path = "$normalized;$env:Path"
    }
}

# Sets a USER environment variable (HKCU, no elevation) and the current process, then tells Explorer.
function Set-UserEnvironmentVariable {
    param([string]$Name, [string]$Value)
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment', $true)
    try {
        if ([string]$key.GetValue($Name, '') -ne $Value) {
            $key.SetValue($Name, $Value, [Microsoft.Win32.RegistryValueKind]::String)
            Write-Host "Set user variable $Name=$Value" -ForegroundColor Gray
            Send-EnvironmentChange
        }
    } finally {
        $key.Dispose()
    }
    [Environment]::SetEnvironmentVariable($Name, $Value, 'Process')
}

function Get-LatestRelease {
    param([string]$Repo, [string]$Tag)
    $headers = @{ 'User-Agent' = 'windows-dev-setup.ps1'; Accept = 'application/vnd.github+json' }
    if ($env:GITHUB_TOKEN) {
        $headers['Authorization'] = "Bearer $env:GITHUB_TOKEN"
    }
    $which = if ($Tag) { "tags/$Tag" } else { 'latest' }
    try {
        Invoke-RestMethod -Uri "https://api.github.com/repos/$Repo/releases/$which" -Headers $headers
    } catch {
        throw "Could not read the $which release of $Repo (rate limited? set GITHUB_TOKEN): $($_.Exception.Message)"
    }
}

# The SHA-256 published for an asset: GitHub's API digest, else a sibling .sha256 file, else a line in the release
# notes. $null if none exists.
function Get-ExpectedSha256 {
    param($Release, $Asset)
    if ($Asset.digest -match '\Asha256:([0-9a-fA-F]{64})\z') {
        return $Matches[1].ToLowerInvariant()
    }
    # "<sha256>  <file name>" lines: Neovim in the release notes, Nerd Fonts in SHA-256.txt, eza with a ./path/ prefix.
    $line = '(?m)\b([0-9a-fA-F]{64})[ \t]+\*?(?:\./\S*/)?' + [regex]::Escape($Asset.name) + '[ \t]*\r?$'
    # Git for Windows uses a markdown table row instead: "| <file name> | <sha256> |".
    $row = '(?m)\|[ \t]*' + [regex]::Escape($Asset.name) + '[ \t]*\|[ \t]*([0-9a-fA-F]{64})[ \t]*\|'
    # PowerShell lists a bullet with the file name, then a bullet with its hash on the next line.
    $next = '(?m)' + [regex]::Escape($Asset.name) + '[ \t]*\r?\n[ \t]*[-*•]?[ \t]*([0-9a-fA-F]{64})\b'

    $ownNames = "$($Asset.name).sha256", "$($Asset.name).sha256sum"
    $sidecars = @($Release.assets | Where-Object { $_.name -in ($ownNames + 'SHA-256.txt') })
    foreach ($sidecar in $sidecars) {
        $content = (Invoke-WebRequest -Uri $sidecar.browser_download_url -UseBasicParsing).Content
        $text = if ($content -is [byte[]]) { [Text.Encoding]::UTF8.GetString($content) } else { [string]$content }
        if ($text -match $line) {
            return $Matches[1].ToLowerInvariant()
        }
        # A sidecar named after the asset holds just that file's hash.
        if ($sidecar.name -in $ownNames -and $text -match '(?i)\b([0-9a-f]{64})\b') {
            return $Matches[1].ToLowerInvariant()
        }
    }
    foreach ($candidate in $line, $row, $next) {
        if ([string]$Release.body -match $candidate) {
            return $Matches[1].ToLowerInvariant()
        }
    }
    $null
}

function Install-GitHubTool {
    param([string]$Name)
    $tool = $script:GitHubTools[$Name]
    $installDir = Join-Path $script:ToolsRoot $Name
    $found = Get-ChildItem -LiteralPath $installDir -Filter $tool.Exe -Recurse -File -ErrorAction SilentlyContinue |
        Select-Object -First 1
    if ($found -and -not $Force) {
        Write-Host "$Name is already installed ($($found.DirectoryName)). Use -Force to reinstall." `
            -ForegroundColor Yellow
        Add-UserPath -Directory $found.DirectoryName
        return
    }

    $release = Get-LatestRelease -Repo $tool.Repo
    $pattern = $tool.Pattern[(Get-ArchKey)]
    $asset = $release.assets | Where-Object { $_.name -match $pattern } | Select-Object -First 1
    if (-not $asset) {
        throw "No $Name asset matching '$pattern' in release $($release.tag_name) of $($tool.Repo)."
    }
    # API values are untrusted input: accept only a plain file name and a github.com download URL.
    $safeName = $asset.name -match '\A[A-Za-z0-9._+-]+\z'
    $safeUrl = $asset.browser_download_url -match '\Ahttps://github\.com/'
    if (-not ($safeName -and $safeUrl)) {
        throw "Refusing unexpected release asset '$($asset.name)'."
    }

    Write-Step "Installing $Name $($release.tag_name)"
    $zip = Get-Download -Url $asset.browser_download_url -Name $asset.name -MinBytes 10KB
    $staging = Join-Path $script:WorkDir "extract-$Name"
    try {
        $expected = Get-ExpectedSha256 -Release $release -Asset $asset
        if ($expected) {
            if ((Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash.ToLowerInvariant() -ne $expected) {
                throw "SHA-256 mismatch for $($asset.name). The download was not installed."
            }
            Write-Host 'SHA-256 verified.' -ForegroundColor Gray
        } elseif ($AllowUnverifiedDownloads) {
            Write-Warning "No published SHA-256 for $($asset.name); continuing (-AllowUnverifiedDownloads)."
        } else {
            throw "No published SHA-256 for $($asset.name). Pass -AllowUnverifiedDownloads to install it anyway."
        }

        if (Test-Path -LiteralPath $staging) {
            Remove-Item -LiteralPath $staging -Recurse -Force
        }
        if ($asset.name -like '*.gz') {
            Expand-GzipFile -Path $zip -Destination (Join-Path $staging $tool.Exe)
        } else {
            Expand-ZipSafely -ZipPath $zip -Destination $staging
        }

        # Archives often wrap everything in one folder; unwrap it.
        $top = @(Get-ChildItem -LiteralPath $staging)
        $source = if ($top.Count -eq 1 -and $top[0].PSIsContainer) { $top[0].FullName } else { $staging }

        if (Test-Path -LiteralPath $installDir) {
            try {
                Remove-Item -LiteralPath $installDir -Recurse -Force
            } catch {
                throw "Could not replace $installDir (is $Name running?): $($_.Exception.Message)"
            }
        }
        $null = New-Item -ItemType Directory -Path $installDir -Force
        Copy-Item -Path (Join-Path $source '*') -Destination $installDir -Recurse -Force
    } finally {
        Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue
    }

    $found = Get-ChildItem -LiteralPath $installDir -Filter $tool.Exe -Recurse -File | Select-Object -First 1
    if (-not $found) {
        throw "Installed $Name but $($tool.Exe) was not found under $installDir."
    }
    Add-UserPath -Directory $found.DirectoryName
    $version = Invoke-Native -File $found.FullName -Arguments @('--version')
    if ($version.ExitCode -eq 0 -and $version.Output) {
        Write-Host "$Name version: $(($version.Output -split "`r?`n")[0])" -ForegroundColor Green
    } else {
        Write-Host "$Name installed to $($found.DirectoryName)." -ForegroundColor Green
    }
}

# Git for Windows: the official Inno Setup installer (the one git-scm.com links to), installed for the current user.
# RunAsInvoker keeps it from asking for elevation. It also ships usr\bin\file.exe, which Yazi needs (YAZI_FILE_ONE).
function Install-Git {
    $installDir = Join-Path $script:ToolsRoot 'Git'
    $gitExe = Join-Path $installDir 'cmd\git.exe'
    $fileExe = Join-Path $installDir 'usr\bin\file.exe'
    if ((Test-Path -LiteralPath $gitExe) -and -not $Force) {
        Write-Host "Git is already installed ($installDir). Use -Force to reinstall." -ForegroundColor Yellow
    } else {
        $release = Get-LatestRelease -Repo 'git-for-windows/git'
        $pattern = '\AGit-[0-9.]+-64-bit\.exe\z'
        if ((Get-ArchKey) -eq 'arm64') {
            $pattern = '\AGit-[0-9.]+-arm64\.exe\z'
        }
        $asset = $release.assets | Where-Object { $_.name -match $pattern } | Select-Object -First 1
        if (-not $asset) {
            throw "No Git installer matching '$pattern' in release $($release.tag_name)."
        }
        $safeName = $asset.name -match '\A[A-Za-z0-9._+-]+\z'
        $safeUrl = $asset.browser_download_url -match '\Ahttps://github\.com/'
        if (-not ($safeName -and $safeUrl)) {
            throw "Refusing unexpected release asset '$($asset.name)'."
        }

        Write-Step "Installing Git $($release.tag_name)"
        $installer = Get-Download -Url $asset.browser_download_url -Name $asset.name -MinBytes 10MB
        try {
            # The installer is not Microsoft-signed, so the published SHA-256 is the check.
            $expected = Get-ExpectedSha256 -Release $release -Asset $asset
            if ($expected) {
                $actual = (Get-FileHash -LiteralPath $installer -Algorithm SHA256).Hash.ToLowerInvariant()
                if ($actual -ne $expected) {
                    throw "SHA-256 mismatch for $($asset.name). The download was not run."
                }
                Write-Host 'SHA-256 verified.' -ForegroundColor Gray
            } elseif ($AllowUnverifiedDownloads) {
                Write-Warning "No published SHA-256 for $($asset.name); continuing (-AllowUnverifiedDownloads)."
            } else {
                throw "No published SHA-256 for $($asset.name). Pass -AllowUnverifiedDownloads to run it anyway."
            }

            Write-Step 'Installing Git (silent, current user)'
            $log = Join-Path $script:WorkDir 'git-install.log'
            $previousLayer = $env:__COMPAT_LAYER
            $env:__COMPAT_LAYER = 'RunAsInvoker'
            try {
                $process = Start-Process -FilePath $installer -Wait -PassThru -ArgumentList @(
                    '/VERYSILENT', '/NORESTART', '/NOCANCEL', '/SP-', '/SUPPRESSMSGBOXES', '/CURRENTUSER',
                    "/DIR=`"$installDir`"", "/LOG=`"$log`"")
            } finally {
                $env:__COMPAT_LAYER = $previousLayer
            }
            if ($process.ExitCode -ne 0) {
                throw "The Git installer exited with code $($process.ExitCode). See $log"
            }
            Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
        } finally {
            Remove-Item -LiteralPath $installer -Force -ErrorAction SilentlyContinue
        }
    }

    if (-not (Test-Path -LiteralPath $gitExe)) {
        throw "The installer finished but $gitExe is missing."
    }
    Add-UserPath -Directory (Split-Path -Parent $gitExe)
    if (Test-Path -LiteralPath $fileExe) {
        Set-UserEnvironmentVariable -Name 'YAZI_FILE_ONE' -Value $fileExe
    } else {
        Write-Warning "file.exe not found at $fileExe; YAZI_FILE_ONE was not set."
        $script:SomethingFailed = $true
    }
    $version = Invoke-Native -File $gitExe -Arguments @('--version')
    if ($version.ExitCode -eq 0 -and $version.Output) {
        Write-Host "Git version: $(($version.Output -split "`r?`n")[0])" -ForegroundColor Green
    } else {
        Write-Warning "git.exe did not run: $($version.Output)"
        $script:SomethingFailed = $true
    }
}

# Per-user font install: copy to the user's fonts folder and register under HKCU (no elevation, Windows 10 1809+).
function Install-NerdFont {
    $assetName = "$NerdFontName.zip"
    $fontDir = [IO.Path]::Combine($env:LOCALAPPDATA, 'Microsoft', 'Windows', 'Fonts')
    $regPath = 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\Fonts'
    $tag = if ($NerdFontVersion -eq 'latest') { '' } else { $NerdFontVersion }
    $release = Get-LatestRelease -Repo 'ryanoasis/nerd-fonts' -Tag $tag
    $asset = $release.assets | Where-Object { $_.name -ieq $assetName } | Select-Object -First 1
    if (-not $asset) {
        throw "No $assetName in release $($release.tag_name) of ryanoasis/nerd-fonts. Check -NerdFontName."
    }
    if ($asset.browser_download_url -notmatch '\Ahttps://github\.com/') {
        throw "Refusing unexpected release asset URL '$($asset.browser_download_url)'."
    }

    Write-Step "Installing Nerd Font $NerdFontName $($release.tag_name)"
    $zip = Get-Download -Url $asset.browser_download_url -Name $asset.name -MinBytes 1MB
    $staging = Join-Path $script:WorkDir "extract-$NerdFontName"
    try {
        $expected = Get-ExpectedSha256 -Release $release -Asset $asset
        if ($expected) {
            if ((Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash.ToLowerInvariant() -ne $expected) {
                throw "SHA-256 mismatch for $($asset.name). The download was not installed."
            }
            Write-Host 'SHA-256 verified.' -ForegroundColor Gray
        } elseif ($AllowUnverifiedDownloads) {
            Write-Warning "No published SHA-256 for $($asset.name); continuing (-AllowUnverifiedDownloads)."
        } else {
            throw "No published SHA-256 for $($asset.name). Pass -AllowUnverifiedDownloads to install it anyway."
        }
        if (Test-Path -LiteralPath $staging) {
            Remove-Item -LiteralPath $staging -Recurse -Force
        }
        Expand-ZipSafely -ZipPath $zip -Destination $staging

        # Every weight of the "NerdFont" and "NerdFontMono" families (the terminal uses Mono). Propo is left out.
        $fonts = @(Get-ChildItem -LiteralPath $staging -Recurse -File |
            Where-Object { $_.Name -match '(?i)NerdFont(Mono)?-[A-Za-z]+\.(ttf|otf)\z' })
        if ($fonts.Count -eq 0) {
            throw "No '*NerdFont[Mono]-<style>' font files in $($asset.name)."
        }
        $null = New-Item -ItemType Directory -Path $fontDir -Force
        if (-not (Test-Path -LiteralPath $regPath)) {
            $null = New-Item -Path $regPath -Force
        }
        if (-not ('PanelSetup.NativeMethods' -as [type])) {
            Add-Type -Namespace PanelSetup -Name NativeMethods -MemberDefinition $script:NativeMethods
        }
        foreach ($font in $fonts) {
            $target = Join-Path $fontDir $font.Name
            # A font that already exists is skipped: it may be locked by the terminal using it.
            if ([IO.File]::Exists($target)) {
                Write-Host "Skipped $($font.Name) (already installed)." -ForegroundColor Gray
            } else {
                try {
                    Copy-Item -LiteralPath $font.FullName -Destination $target
                    Write-Host "Installed font $($font.Name)" -ForegroundColor Gray
                } catch {
                    Write-Warning "Could not write $target : $_"
                    $script:SomethingFailed = $true
                    continue
                }
            }
            $valueName = "$([IO.Path]::GetFileNameWithoutExtension($font.Name)) (TrueType)"
            $null = New-ItemProperty -Path $regPath -Name $valueName -Value $target -PropertyType String -Force
            $null = [PanelSetup.NativeMethods]::AddFontResourceW($target)
        }
        # Tell running programs a font was added (WM_FONTCHANGE).
        $result = [UIntPtr]::Zero
        $null = [PanelSetup.NativeMethods]::SendMessageTimeout(
            [IntPtr]0xffff, 0x1d, [UIntPtr]::Zero, $null, 2, 5000, [ref]$result)
    } finally {
        Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue
    }
    Write-Host "Nerd Font $NerdFontName installed. Restart your terminal, then pick the font in its settings." `
        -ForegroundColor Green
}

# Anaconda's Windows installers are Authenticode-signed by Anaconda, Inc.
function Assert-AnacondaSigned {
    param([string]$Path)
    $signature = Get-AuthenticodeSignature -LiteralPath $Path
    $subject = if ($signature.SignerCertificate) { $signature.SignerCertificate.Subject } else { '' }
    if ($signature.Status -ne 'Valid' -or $subject -notlike '*Anaconda, Inc.*') {
        throw "$Path is not validly signed by Anaconda, Inc. (status: $($signature.Status), signer: $subject)."
    }
}

function Install-Miniconda {
    $dir = [IO.Path]::Combine($env:USERPROFILE, 'miniconda3')
    $condaExe = Join-Path $dir 'Scripts\conda.exe'
    if ((Test-Path -LiteralPath $condaExe) -and -not $Force) {
        Write-Host "Miniconda is already installed ($dir). Use -Force to run the installer again." `
            -ForegroundColor Yellow
    } else {
        $arch = if ((Get-ArchKey) -eq 'arm64') { 'arm64' } else { 'x86_64' }
        $name = "Miniconda3-latest-Windows-$arch.exe"
        $installer = Get-Download -Url "https://repo.anaconda.com/miniconda/$name" -Name $name -MinBytes 20MB
        try {
            Assert-AnacondaSigned -Path $installer
            # repo.anaconda.com lists a SHA-256 per file. Checked when found; the signature is the main check.
            $page = (Invoke-WebRequest -Uri 'https://repo.anaconda.com/miniconda/' -UseBasicParsing).Content
            $pattern = [regex]::Escape($name) + '[\s\S]{0,600}?\b([0-9a-fA-F]{64})\b'
            if ([string]$page -match $pattern) {
                $actual = (Get-FileHash -LiteralPath $installer -Algorithm SHA256).Hash.ToLowerInvariant()
                if ($actual -ne $Matches[1].ToLowerInvariant()) {
                    throw "SHA-256 mismatch for $name. The installer was not run."
                }
                Write-Host 'SHA-256 verified.' -ForegroundColor Gray
            } else {
                Write-Warning "No SHA-256 for $name found on repo.anaconda.com; relying on the signature."
            }

            Write-Step 'Installing Miniconda (silent, current user; this takes a few minutes)'
            # /D must be the last argument and must not be quoted.
            $arguments = "/InstallationType=JustMe /RegisterPython=0 /AddToPath=0 /S /D=$dir"
            $previousLayer = $env:__COMPAT_LAYER
            $env:__COMPAT_LAYER = 'RunAsInvoker'
            try {
                $process = Start-Process -FilePath $installer -ArgumentList $arguments -Wait -PassThru
            } finally {
                $env:__COMPAT_LAYER = $previousLayer
            }
            if ($process.ExitCode -ne 0) {
                throw "The Miniconda installer exited with code $($process.ExitCode)."
            }
        } finally {
            Remove-Item -LiteralPath $installer -Force -ErrorAction SilentlyContinue
        }
    }

    if (-not (Test-Path -LiteralPath $condaExe)) {
        throw "The installer finished but $condaExe is missing."
    }
    Set-UserEnvironmentVariable -Name 'PYTHONUTF8' -Value '1'
    $version = Invoke-Native -File $condaExe -Arguments @('--version')
    if ($version.ExitCode -eq 0) {
        Write-Host "Miniconda ready: $($version.Output) at $dir (not on PATH)." -ForegroundColor Green
    } else {
        Write-Warning "conda.exe did not run: $($version.Output)"
        $script:SomethingFailed = $true
    }
}

# constructor, conda-build and nodejs into the base environment of the Miniconda above.
function Install-CondaTools {
    $condaExe = [IO.Path]::Combine($env:USERPROFILE, 'miniconda3', 'Scripts', 'conda.exe')
    if (-not (Test-Path -LiteralPath $condaExe)) {
        throw "Miniconda is not installed at $condaExe. Run -Install Miniconda first."
    }
    Write-Step 'Installing constructor, conda-build and nodejs into the base environment'
    $previousTos = $env:CONDA_PLUGINS_AUTO_ACCEPT_TOS
    if ($AcceptCondaTos) {
        $env:CONDA_PLUGINS_AUTO_ACCEPT_TOS = 'yes'
    }
    try {
        $result = Invoke-Native -File $condaExe -Arguments @(
            'install', '--name', 'base', '--yes', 'constructor', 'conda-build', 'nodejs')
    } finally {
        $env:CONDA_PLUGINS_AUTO_ACCEPT_TOS = $previousTos
    }
    if ($result.ExitCode -ne 0) {
        if ($result.Output -match 'Terms of Service|TOS') {
            throw ('Anaconda needs its Terms of Service accepted first. Run `conda tos accept`, or re-run with ' +
                '-AcceptCondaTos to accept them. conda said: ' + $result.Output)
        }
        throw "conda install failed (exit code $($result.ExitCode)): $($result.Output)"
    }
    foreach ($package in 'constructor', 'conda-build', 'nodejs') {
        $check = Invoke-Native -File $condaExe -Arguments @('list', '--name', 'base', "^$package`$")
        $found = $check.Output -match "(?m)^$([regex]::Escape($package))\s"
        if ($found) {
            Write-Host "$package is installed." -ForegroundColor Green
        } else {
            Write-Warning "$package was not found in base after the install."
            $script:SomethingFailed = $true
        }
    }
}

# Returns the SDK versions `dotnet --list-sdks` reports for the dotnet.exe at $DotNetExe, or an empty list.
function Get-DotNetSdkVersions {
    param([string]$DotNetExe)
    if (-not [IO.File]::Exists($DotNetExe)) {
        return @()
    }
    $listing = Invoke-Native -File $DotNetExe -Arguments @('--list-sdks')
    if ($listing.ExitCode -ne 0) {
        return @()
    }
    @(($listing.Output -split "`r?`n") | ForEach-Object { ($_ -split '\s+')[0] } | Where-Object { $_ })
}

# The .NET SDK zip (what dotnet-install.ps1 downloads), unpacked per user: no installer, so no elevation.
function Install-DotNet {
    $dir = [IO.Path]::Combine($env:LOCALAPPDATA, 'Microsoft', 'dotnet')
    $dotnetExe = Join-Path $dir 'dotnet.exe'
    $metadataUrl = "https://builds.dotnet.microsoft.com/dotnet/release-metadata/$DotNetChannel/releases.json"
    Write-Step "Reading .NET $DotNetChannel release metadata"
    $metadata = Invoke-RestMethod -Uri $metadataUrl -UseBasicParsing -TimeoutSec 120
    $version = [string]$metadata.'latest-sdk'
    if ($version -notmatch '\A[0-9]+\.[0-9]+\.[0-9]+(-[A-Za-z0-9.]+)?\z') {
        throw "Unexpected latest-sdk value '$version' in $metadataUrl."
    }

    if ((Get-DotNetSdkVersions -DotNetExe $dotnetExe) -contains $version -and -not $Force) {
        Write-Host ".NET SDK $version is already installed ($dir). Use -Force to unpack it again." `
            -ForegroundColor Yellow
    } else {
        $sdk = $metadata.releases | ForEach-Object { $_.sdks } | Where-Object { $_.version -eq $version } |
            Select-Object -First 1
        $fileName = "dotnet-sdk-win-$(Get-ArchKey).zip"
        $file = $sdk.files | Where-Object { $_.name -eq $fileName } | Select-Object -First 1
        if (-not $file) {
            throw "No $fileName for .NET SDK $version in $metadataUrl."
        }
        # Metadata values are untrusted input: accept only Microsoft's download hosts and a SHA-512 hex digest.
        if ($file.url -notmatch '\Ahttps://(builds\.dotnet\.microsoft\.com|dotnetcli\.blob\.core\.windows\.net)/') {
            throw "Refusing unexpected .NET download URL '$($file.url)'."
        }
        $expected = ([string]$file.hash).ToLowerInvariant()
        if ($expected -notmatch '\A[0-9a-f]{128}\z') {
            throw "The release metadata has no SHA-512 for $fileName; it was not downloaded."
        }

        Write-Step "Installing .NET SDK $version (current user, no installer)"
        $zip = Get-Download -Url $file.url -Name $fileName -MinBytes 50MB
        $staging = Join-Path $script:WorkDir 'extract-dotnet'
        try {
            if ((Get-FileHash -LiteralPath $zip -Algorithm SHA512).Hash.ToLowerInvariant() -ne $expected) {
                throw "SHA-512 mismatch for $fileName. The SDK was not installed."
            }
            Write-Host 'SHA-512 verified.' -ForegroundColor Gray
            if (Test-Path -LiteralPath $staging) {
                Remove-Item -LiteralPath $staging -Recurse -Force
            }
            Expand-ZipSafely -ZipPath $zip -Destination $staging
            Assert-MicrosoftSigned -Path (Join-Path $staging 'dotnet.exe')
            # Merged, not replaced: SDKs and runtimes already in $dir live in their own versioned folders.
            $null = New-Item -ItemType Directory -Path $dir -Force
            try {
                Copy-Item -Path (Join-Path $staging '*') -Destination $dir -Recurse -Force
            } catch {
                throw ("Could not write to $dir (is dotnet running? Close IDEs and build servers): " +
                    $_.Exception.Message)
            }
        } finally {
            Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue
            Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    Set-UserEnvironmentVariable -Name 'DOTNET_ROOT' -Value $dir
    Add-UserPath -Directory $dir
    # Windows puts the machine PATH before the user PATH, so a Program Files dotnet would win. The profile block
    # puts this SDK first in every PowerShell session and in whatever it starts; this run does the same.
    $env:Path = (@($dir) + @($env:Path -split ';' | Where-Object { $_ -and $_.TrimEnd('\') -ine $dir })) -join ';'
    $problems = @(Set-ProfileBlock -Tag 'dotnet' -Expect 'Microsoft\dotnet' -Lines $script:DotNetProfileLines)
    if ($problems.Count -gt 0) {
        Write-Warning "dotnet profile block not applied: $($problems -join '; ')"
        $script:SomethingFailed = $true
    }
    $machinePath = [Environment]::GetEnvironmentVariable('Path', 'Machine')
    $shadowing = @($machinePath -split ';' | Where-Object { $_ } | ForEach-Object {
            [Environment]::ExpandEnvironmentVariables($_).TrimEnd('\') } | Where-Object {
            [IO.File]::Exists((Join-Path $_ 'dotnet.exe')) })
    if ($shadowing.Count -gt 0) {
        Write-Host ("  note: the machine-wide dotnet in $($shadowing[0]) still wins in cmd.exe and in programs " +
            'not started from PowerShell. PowerShell terminals use yours.') -ForegroundColor Yellow
    }
    Write-ExecutionPolicyCheck

    if ((Get-DotNetSdkVersions -DotNetExe $dotnetExe) -notcontains $version) {
        Write-Warning "$dotnetExe --list-sdks does not report $version after the install."
        $script:SomethingFailed = $true
        return
    }
    Test-DotNetBuild -ExpectedExe $dotnetExe -Version $version
}

# Proves `dotnet build` works outside the install folder: resolves dotnet through PATH (as a terminal would) and
# builds a throwaway console project in a temp folder.
function Test-DotNetBuild {
    param([string]$ExpectedExe, [string]$Version)
    $resolved = (Get-Command dotnet -CommandType Application -ErrorAction SilentlyContinue |
        Select-Object -First 1).Source
    if ($resolved -ine $ExpectedExe) {
        Write-Warning "``dotnet`` resolves to '$resolved', not $ExpectedExe."
        $script:SomethingFailed = $true
        return
    }
    $project = Join-Path $script:WorkDir 'dotnet-build-check'
    if (Test-Path -LiteralPath $project) {
        Remove-Item -LiteralPath $project -Recurse -Force
    }
    $null = New-Item -ItemType Directory -Path $project -Force
    Write-Step 'Checking `dotnet build` on a throwaway console project'
    $previousNoLogo = $env:DOTNET_NOLOGO
    $env:DOTNET_NOLOGO = '1'
    Push-Location -LiteralPath $project
    try {
        $created = Invoke-Native -File 'dotnet' -Arguments @('new', 'console', '--name', 'BuildCheck', '--output', '.')
        $built = if ($created.ExitCode -eq 0) { Invoke-Native -File 'dotnet' -Arguments @('build', '--nologo') }
    } finally {
        Pop-Location
        $env:DOTNET_NOLOGO = $previousNoLogo
        Remove-Item -LiteralPath $project -Recurse -Force -ErrorAction SilentlyContinue
    }
    if ($created.ExitCode -ne 0) {
        Write-Warning "dotnet new console failed (exit code $($created.ExitCode)): $($created.Output)"
        $script:SomethingFailed = $true
    } elseif ($built.ExitCode -ne 0) {
        Write-Warning "dotnet build failed (exit code $($built.ExitCode)): $($built.Output)"
        $script:SomethingFailed = $true
    } else {
        Write-Host ".NET SDK $Version ready: ``dotnet build`` works from any folder (open a new terminal)." `
            -ForegroundColor Green
    }
}

# The SHA-512 (hex) nuget.org's catalog records for a package's .nupkg.
function Get-NuGetPackageSha512 {
    param([string]$LowerId, [string]$Version)
    $leafUrl = "https://api.nuget.org/v3/registration5-gz-semver2/$LowerId/$Version.json"
    $leaf = Invoke-RestMethod -Uri $leafUrl -UseBasicParsing -TimeoutSec 120
    $catalogUrl = [string]$leaf.catalogEntry
    if ($catalogUrl -notmatch '\Ahttps://api\.nuget\.org/v3/catalog0/') {
        throw "Unexpected catalog URL '$catalogUrl' for $LowerId $Version."
    }
    $entry = Invoke-RestMethod -Uri $catalogUrl -UseBasicParsing -TimeoutSec 120
    if ($entry.packageHashAlgorithm -ne 'SHA512' -or -not $entry.packageHash) {
        throw "nuget.org has no SHA-512 for $LowerId $Version; it was not downloaded."
    }
    ([Convert]::FromBase64String([string]$entry.packageHash) | ForEach-Object { $_.ToString('x2') }) -join ''
}

# .NET Framework reference assemblies from Microsoft's NuGet packages: the build half of the Developer Pack, which
# itself needs elevation because it installs into Program Files.
function Install-NetFxRefs {
    $packageVersion = $script:NetFxRefsPackageVersion
    foreach ($netFxVersion in $NetFxVersion) {
        $folder = $script:NetFxFolders[$netFxVersion]
        $target = [IO.Path]::Combine($script:NetFxRefsRoot, '.NETFramework', $folder)
        if ([IO.File]::Exists((Join-Path $target 'mscorlib.dll')) -and -not $Force) {
            Write-Host ".NET Framework $folder reference assemblies already installed ($target). Use -Force to " `
                'reinstall.' -ForegroundColor Yellow
            continue
        }
        $lowerId = "microsoft.netframework.referenceassemblies.net$netFxVersion"
        $expected = Get-NuGetPackageSha512 -LowerId $lowerId -Version $packageVersion
        Write-Step "Installing .NET Framework $folder reference assemblies (NuGet $lowerId $packageVersion)"
        $url = "https://api.nuget.org/v3-flatcontainer/$lowerId/$packageVersion/$lowerId.$packageVersion.nupkg"
        $nupkg = Get-Download -Url $url -Name "$lowerId.$packageVersion.zip" -MinBytes 500KB
        $staging = Join-Path $script:WorkDir "extract-netfx$netFxVersion"
        try {
            if ((Get-FileHash -LiteralPath $nupkg -Algorithm SHA512).Hash.ToLowerInvariant() -ne $expected) {
                throw "SHA-512 mismatch for $lowerId. Nothing was installed."
            }
            Write-Host 'SHA-512 verified.' -ForegroundColor Gray
            if (Test-Path -LiteralPath $staging) {
                Remove-Item -LiteralPath $staging -Recurse -Force
            }
            Expand-ZipSafely -ZipPath $nupkg -Destination $staging
            $source = [IO.Path]::Combine($staging, 'build', '.NETFramework', $folder)
            if (-not [IO.File]::Exists((Join-Path $source 'mscorlib.dll'))) {
                throw "The $lowerId package has no build\.NETFramework\$folder\mscorlib.dll."
            }
            Assert-MicrosoftSigned -Path (Join-Path $source 'mscorlib.dll')
            if (Test-Path -LiteralPath $target) {
                Remove-Item -LiteralPath $target -Recurse -Force
            }
            $null = New-Item -ItemType Directory -Path (Split-Path -Parent $target) -Force
            Copy-Item -LiteralPath $source -Destination $target -Recurse
        } finally {
            Remove-Item -LiteralPath $nupkg -Force -ErrorAction SilentlyContinue
            Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue
        }
        if (-not [IO.File]::Exists((Join-Path $target 'mscorlib.dll'))) {
            throw "Installed $folder but $target\mscorlib.dll is missing."
        }
    }

    if ($SetNetFxRootPath) {
        Set-UserEnvironmentVariable -Name 'TargetFrameworkRootPath' -Value $script:NetFxRefsRoot
    } else {
        Write-Host "  Build .NET Framework projects with -p:TargetFrameworkRootPath=$($script:NetFxRefsRoot)" `
            -ForegroundColor Yellow
    }
    foreach ($netFxVersion in $NetFxVersion) {
        Test-NetFxBuild -NetFxVersion $netFxVersion
    }
}

# Builds a throwaway net4.x console project against the per-user reference assemblies only: the SDK's own
# fallback (downloading the same NuGet package during restore) is turned off, so a pass proves this install.
function Test-NetFxBuild {
    param([string]$NetFxVersion)
    $dotnetExe = [IO.Path]::Combine($env:LOCALAPPDATA, 'Microsoft', 'dotnet', 'dotnet.exe')
    if (-not [IO.File]::Exists($dotnetExe)) {
        Write-Host "  net$NetFxVersion build check skipped: no per-user dotnet (run -Install DotNet)." `
            -ForegroundColor Yellow
        return
    }
    $project = Join-Path $script:WorkDir "netfx$NetFxVersion-build-check"
    if (Test-Path -LiteralPath $project) {
        Remove-Item -LiteralPath $project -Recurse -Force
    }
    $null = New-Item -ItemType Directory -Path $project -Force
    $projectXml = '<Project Sdk="Microsoft.NET.Sdk"><PropertyGroup><OutputType>Exe</OutputType>' +
        "<TargetFramework>net$NetFxVersion</TargetFramework></PropertyGroup></Project>"
    [IO.File]::WriteAllText((Join-Path $project 'BuildCheck.csproj'), $projectXml, $script:Utf8)
    [IO.File]::WriteAllText((Join-Path $project 'Program.cs'),
        'class Program { static void Main() { System.Console.WriteLine("ok"); } }', $script:Utf8)
    Write-Step "Checking a net$NetFxVersion build against $($script:NetFxRefsRoot)"
    $previousNoLogo = $env:DOTNET_NOLOGO
    $env:DOTNET_NOLOGO = '1'
    Push-Location -LiteralPath $project
    try {
        $built = Invoke-Native -File $dotnetExe -Arguments @('build', '--nologo',
            "-p:TargetFrameworkRootPath=$($script:NetFxRefsRoot)", '-p:AutomaticallyUseReferenceAssemblyPackages=false')
    } finally {
        Pop-Location
        $env:DOTNET_NOLOGO = $previousNoLogo
        Remove-Item -LiteralPath $project -Recurse -Force -ErrorAction SilentlyContinue
    }
    if ($built.ExitCode -eq 0) {
        Write-Host "net$NetFxVersion builds against the per-user reference assemblies." -ForegroundColor Green
    } else {
        Write-Warning "net$NetFxVersion build check failed (exit code $($built.ExitCode)): $($built.Output)"
        $script:SomethingFailed = $true
    }
}

function Test-Configured {
    param([string]$Name)
    $Name -in $Configure
}

# Returns the child object $Name of $Parent, creating (or replacing a non-object value with) an empty object.
function Get-OrAddJsonObject {
    param($Parent, [string]$Name)
    $existing = $Parent.PSObject.Properties[$Name]
    if ($existing -and $existing.Value -is [pscustomobject]) {
        return $existing.Value
    }
    $child = New-Object pscustomobject
    $Parent | Add-Member -NotePropertyName $Name -NotePropertyValue $child -Force
    $child
}

# Sets profiles.defaults.font.face in each installed Windows Terminal (stable and preview), then reads it back.
function Set-WindowsTerminalFont {
    $packages = Join-Path $env:LOCALAPPDATA 'Packages'
    $localState = @(
        (Join-Path $packages 'Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState'),
        (Join-Path $packages 'Microsoft.WindowsTerminalPreview_8wekyb3d8bbwe\LocalState')
    ) | Where-Object { [IO.Directory]::Exists($_) }
    if (-not $localState) {
        Write-Warning 'Windows Terminal is not installed for this user (no LocalState folder); font not configured.'
        $script:SomethingFailed = $true
        return
    }

    $fontDir = [IO.Path]::Combine($env:LOCALAPPDATA, 'Microsoft', 'Windows', 'Fonts')
    $fontFiles = @(Get-ChildItem -LiteralPath $fontDir -Filter '*NerdFontMono-*' -File -ErrorAction SilentlyContinue)
    if ($fontFiles.Count -eq 0) {
        Write-Warning "No Nerd Font Mono files in $fontDir. Run -Install NerdFont first, or the font will not show."
    }

    foreach ($dir in $localState) {
        $path = Join-Path $dir 'settings.json'
        Write-Step "Configuring Windows Terminal font in $path"
        $settings = $null
        if ([IO.File]::Exists($path) -and -not [string]::IsNullOrWhiteSpace([IO.File]::ReadAllText($path))) {
            try {
                $settings = (Remove-JsoncExtras -Text ([IO.File]::ReadAllText($path))) | ConvertFrom-Json
            } catch {
                # Never overwrite a file we could not read: it holds the user's own settings.
                Write-Warning "Could not parse $path, so it was left untouched: $($_.Exception.Message)"
                $script:SomethingFailed = $true
                continue
            }
            if (-not [IO.File]::Exists("$path.bak")) {
                Copy-Item -LiteralPath $path -Destination "$path.bak"
                Write-Host "Backed up the original to $path.bak (comments are not kept in the rewritten file)."
            }
        } else {
            # Windows Terminal never ran yet: write a minimal file; it fills in its default profiles on first start.
            $settings = '{"$schema":"https://aka.ms/terminal-profiles-schema","profiles":{"defaults":{},"list":[]}}' |
                ConvertFrom-Json
        }

        if ($settings.PSObject.Properties['profiles'] -and $settings.profiles -isnot [pscustomobject]) {
            Write-Warning "$path uses the old list-style 'profiles'; left untouched."
            $script:SomethingFailed = $true
            continue
        }
        $profiles = Get-OrAddJsonObject -Parent $settings -Name 'profiles'
        $defaults = Get-OrAddJsonObject -Parent $profiles -Name 'defaults'
        $font = Get-OrAddJsonObject -Parent $defaults -Name 'font'
        $font | Add-Member -NotePropertyName 'face' -NotePropertyValue $TerminalFontFace -Force
        [IO.File]::WriteAllText($path, ($settings | ConvertTo-Json -Depth 20), $script:Utf8)

        $check = ([IO.File]::ReadAllText($path)) | ConvertFrom-Json
        if ($check.profiles.defaults.font.face -eq $TerminalFontFace) {
            Write-Host "Verify: Windows Terminal default font is '$TerminalFontFace'." -ForegroundColor Green
        } else {
            Write-Warning "Verify: the font was not applied in $path."
            $script:SomethingFailed = $true
        }
    }
}

# Copies every file under $Source into $Destination (keeping sub-folders). A differing file that is replaced is saved
# once as .bak. Returns the list of destination files that do not match their source afterwards.
function Copy-ConfigTree {
    param([string]$Source, [string]$Destination)
    $root = (Resolve-Path -LiteralPath $Source).Path.TrimEnd('\')
    $mismatched = @()
    $files = Get-ChildItem -LiteralPath $root -Recurse -File |
        Where-Object { $_.FullName -notmatch '\\\.git\\' }
    foreach ($file in $files) {
        $target = Join-Path $Destination $file.FullName.Substring($root.Length).TrimStart('\')
        $null = New-Item -ItemType Directory -Path (Split-Path -Parent $target) -Force
        $sourceHash = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash
        if ([IO.File]::Exists($target)) {
            if ((Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash -eq $sourceHash) {
                continue
            }
            if (-not [IO.File]::Exists("$target.bak")) {
                Copy-Item -LiteralPath $target -Destination "$target.bak"
            }
        }
        Copy-Item -LiteralPath $file.FullName -Destination $target -Force
        Write-Host "  wrote $target" -ForegroundColor Gray
        if ((Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash -ne $sourceHash) {
            $mismatched += $target
        }
    }
    $mismatched
}

function Set-YaziConfig {
    $configDir = [IO.Path]::Combine($env:APPDATA, 'yazi', 'config')
    $null = New-Item -ItemType Directory -Path $configDir -Force
    $own = $null
    if ($ConfigSource) {
        $own = Join-Path $ConfigSource 'yazi'
        if (-not [IO.Directory]::Exists($own)) {
            throw "-ConfigSource has no 'yazi' folder: $own"
        }
    }

    Write-Step "Configuring Yazi in $configDir"
    $problems = @()
    if ($own) {
        $problems += @(Copy-ConfigTree -Source $own -Destination $configDir)
    } else {
        # Yazi 25.5.28 renamed [manager] to [mgr]; the [flavor] table takes dark/light names.
        $defaults = [ordered]@{
            'yazi.toml' = "[mgr]`nshow_hidden = true`nsort_by = `"natural`"`nsort_sensitive = false`n" +
                "sort_dir_first = true`n`n[preview]`nmax_width = 1000`nmax_height = 1000`n"
            'theme.toml' = "[flavor]`ndark = `"gruvbox-dark`"`nlight = `"gruvbox-dark`"`n"
        }
        foreach ($name in $defaults.Keys) {
            $target = Join-Path $configDir $name
            if ([IO.File]::Exists($target)) {
                Write-Host "  kept your existing $name" -ForegroundColor Yellow
            } else {
                [IO.File]::WriteAllText($target, $defaults[$name], $script:Utf8)
                Write-Host "  wrote $target" -ForegroundColor Gray
            }
        }
    }

    # Fetch the flavors and plugins that package.toml lists, or the default flavor. ya runs git for this.
    $ya = Get-ChildItem -LiteralPath (Join-Path $script:ToolsRoot 'Yazi') -Filter 'ya.exe' -Recurse -File `
        -ErrorAction SilentlyContinue | Select-Object -First 1
    $packageToml = Join-Path $configDir 'package.toml'
    $flavor = Join-Path $configDir 'flavors\gruvbox-dark.yazi\flavor.toml'
    $needFlavor = -not $own -and -not [IO.File]::Exists($flavor)
    $hasPackages = [IO.File]::Exists($packageToml) -and
        ([IO.File]::ReadAllText($packageToml) -match '(?m)^\s*use\s*=')
    if ($needFlavor -or $hasPackages) {
        $gitCmd = [IO.Path]::Combine($script:ToolsRoot, 'Git', 'cmd')
        if ([IO.Directory]::Exists($gitCmd) -and ($env:Path -split ';') -notcontains $gitCmd) {
            $env:Path = "$gitCmd;$env:Path"
        }
        if (-not $ya) {
            Write-Warning 'ya.exe not found (run -Install Yazi); flavors and plugins were not fetched.'
            $problems += 'ya.exe missing'
        } else {
            $arguments = @('pkg', 'install')
            if ($needFlavor) {
                $arguments = @('pkg', 'add', 'yazi-rs/flavors:gruvbox-dark')
            }
            $result = Invoke-Native -File $ya.FullName -Arguments $arguments
            if ($result.ExitCode -ne 0) {
                Write-Warning "ya $($arguments -join ' ') failed (exit code $($result.ExitCode)): $($result.Output)"
                $problems += 'ya pkg failed'
            }
        }
    }

    foreach ($name in 'yazi.toml', 'theme.toml') {
        if (-not [IO.File]::Exists((Join-Path $configDir $name))) {
            Write-Host "Verify: $name is not in $configDir." -ForegroundColor Yellow
        }
    }
    if (-not $own -and -not [IO.File]::Exists($flavor)) {
        $problems += 'gruvbox-dark flavor missing'
    }
    # Whatever flavor theme.toml names must exist (your own copy under flavors\ or one that ya installed).
    $themeToml = Join-Path $configDir 'theme.toml'
    if ([IO.File]::Exists($themeToml)) {
        $pattern = '(?m)^\s*(?:dark|light|use)\s*=\s*"([^"]+)"'
        foreach ($match in [regex]::Matches([IO.File]::ReadAllText($themeToml), $pattern)) {
            $named = Join-Path $configDir "flavors\$($match.Groups[1].Value).yazi\flavor.toml"
            if (-not [IO.File]::Exists($named)) {
                $problems += "flavor '$($match.Groups[1].Value)' named in theme.toml is not installed"
            }
        }
    }
    if ($problems.Count -gt 0) {
        Write-Warning "Yazi config not fully applied: $($problems -join '; ')"
        $script:SomethingFailed = $true
    } else {
        Write-Host "Verify: Yazi config applied from $(if ($own) { $own } else { 'the built-in default' })." `
            -ForegroundColor Green
    }
}

function Set-EzaConfig {
    if (-not $ConfigSource) {
        throw 'Configuring Eza needs -ConfigSource <folder that contains an eza folder with theme.yml>.'
    }
    $own = Join-Path $ConfigSource 'eza'
    if (-not [IO.Directory]::Exists($own)) {
        throw "-ConfigSource has no 'eza' folder: $own"
    }
    $configDir = [IO.Path]::Combine($env:APPDATA, 'eza')
    Write-Step "Configuring eza in $configDir"
    $problems = @(Copy-ConfigTree -Source $own -Destination $configDir)
    # eza reads EZA_CONFIG_DIR first, so this is the one place it is certain to look on Windows.
    Set-UserEnvironmentVariable -Name 'EZA_CONFIG_DIR' -Value $configDir
    if (-not [IO.File]::Exists((Join-Path $configDir 'theme.yml'))) {
        $problems += 'theme.yml missing'
    }
    if ([Environment]::GetEnvironmentVariable('EZA_CONFIG_DIR', 'User') -ne $configDir) {
        $problems += 'EZA_CONFIG_DIR not set'
    }
    if ($problems.Count -gt 0) {
        Write-Warning "eza config not fully applied: $($problems -join '; ')"
        $script:SomethingFailed = $true
    } else {
        Write-Host "Verify: eza config applied from $own (EZA_CONFIG_DIR=$configDir)." -ForegroundColor Green
    }
}

# Execution policy decides whether a profile loads at all. Checked, never changed.
function Write-ExecutionPolicyCheck {
    foreach ($scope in 'CurrentUser', 'LocalMachine') {
        Write-Host "  execution policy ($scope): $(Get-ExecutionPolicy -Scope $scope)" -ForegroundColor Gray
    }
    $effective = Get-ExecutionPolicy
    if ($effective -in 'Restricted', 'AllSigned') {
        Write-Warning ("The effective execution policy is $effective, so your profile will not load. As your own " +
            'user (no admin needed) you can run: Set-ExecutionPolicy -Scope CurrentUser RemoteSigned. A ' +
            'machine or group policy may still override it.')
    }
}

function Get-ProfilePaths {
    $documents = [Environment]::GetFolderPath('MyDocuments')
    [ordered]@{
        'PowerShell 7' = Join-Path $documents 'PowerShell\Microsoft.PowerShell_profile.ps1'
        'Windows PowerShell' = Join-Path $documents 'WindowsPowerShell\Microsoft.PowerShell_profile.ps1'
    }
}

# Writes a marked block into both PowerShell profiles: replaced in place on re-runs, appended otherwise. Each
# profile is backed up once as .bak. Returns a problem string per profile that does not contain $Expect afterwards.
function Set-ProfileBlock {
    param([string]$Tag, [string[]]$Lines, [string]$Expect)
    $begin = "# >>> windows-dev-setup: $Tag >>>"
    $end = "# <<< windows-dev-setup: $Tag <<<"
    $block = @(@($begin) + $Lines + @($end)) -join "`r`n"
    $pattern = '(?s)' + [regex]::Escape($begin) + '.*?' + [regex]::Escape($end)
    $profiles = Get-ProfilePaths
    foreach ($name in $profiles.Keys) {
        $path = $profiles[$name]
        Write-Step "Adding the $Tag block to the $name profile ($path)"
        $null = New-Item -ItemType Directory -Path (Split-Path -Parent $path) -Force
        $text = ''
        if ([IO.File]::Exists($path)) {
            $text = [IO.File]::ReadAllText($path)
            if (-not [IO.File]::Exists("$path.bak")) {
                Copy-Item -LiteralPath $path -Destination "$path.bak"
            }
        }
        if ($text -match $pattern) {
            $text = [regex]::Replace($text, $pattern, { param($m) $block })
        } else {
            $separator = if ($text -and -not $text.EndsWith("`n")) { "`r`n" } else { '' }
            $text = $text + $separator + $block + "`r`n"
        }
        [IO.File]::WriteAllText($path, $text, $script:Utf8)
        if (([IO.File]::ReadAllText($path)).Contains($Expect)) {
            Write-Host "Verify: $name profile has the $Tag block." -ForegroundColor Green
        } else {
            "$name profile not updated"
        }
    }
}

function Set-StarshipConfig {
    $problems = @()
    if (Test-Configured 'PowerShell') {
        Write-Host '  -Configure PowerShell is also selected: your profile starts Starship, so no block is added.' `
            -ForegroundColor Yellow
    } else {
        $problems += @(Set-ProfileBlock -Tag 'starship' -Expect 'starship init powershell' -Lines @(
                'if (Get-Command starship -ErrorAction SilentlyContinue) {',
                '    Invoke-Expression (&starship init powershell)',
                '}'))
    }

    if ($ConfigSource) {
        $own = Join-Path $ConfigSource 'starship'
        if ([IO.File]::Exists((Join-Path $own 'starship.toml'))) {
            $configDir = Join-Path $env:USERPROFILE '.config'
            $problems += @(Copy-ConfigTree -Source $own -Destination $configDir)
            if (-not [IO.File]::Exists((Join-Path $configDir 'starship.toml'))) {
                $problems += 'starship.toml missing'
            }
        } else {
            Write-Host "  no starship.toml in $own; Starship keeps its defaults." -ForegroundColor Yellow
        }
    }

    Write-ExecutionPolicyCheck

    if (-not (Get-Command starship -ErrorAction SilentlyContinue)) {
        Write-Warning 'starship is not on PATH in this session (run -Install Starship, then open a new terminal).'
    }
    if ($problems.Count -gt 0) {
        Write-Warning "Starship config not fully applied: $($problems -join '; ')"
        $script:SomethingFailed = $true
    }
}

function Set-CondaConfig {
    if (-not $ConfigSource) {
        throw 'Configuring conda needs -ConfigSource <folder that contains a conda folder with condarc>.'
    }
    $own = Join-Path $ConfigSource 'conda'
    $source = @('condarc', '.condarc') | ForEach-Object { Join-Path $own $_ } |
        Where-Object { [IO.File]::Exists($_) } | Select-Object -First 1
    if (-not $source) {
        throw "No condarc or .condarc in $own."
    }
    $condaExe = [IO.Path]::Combine($env:USERPROFILE, 'miniconda3', 'Scripts', 'conda.exe')
    $target = Join-Path $env:USERPROFILE '.condarc'
    Write-Step "Configuring conda: $source -> $target"
    $sourceHash = (Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash
    if ([IO.File]::Exists($target) -and (Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash -ne $sourceHash) {
        if (-not [IO.File]::Exists("$target.bak")) {
            Copy-Item -LiteralPath $target -Destination "$target.bak"
        }
    }
    Copy-Item -LiteralPath $source -Destination $target -Force
    $problems = @()
    if ((Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash -ne $sourceHash) {
        $problems += '.condarc does not match the source'
    }

    # Ask conda itself, so a setting it cannot load shows up now and not at the next `conda install`.
    if (-not (Test-Path -LiteralPath $condaExe)) {
        Write-Warning "Miniconda is not installed at $condaExe, so the file was copied but not tested."
    } else {
        $previous = $env:PYTHONUTF8
        $env:PYTHONUTF8 = '1'
        try {
            $sources = Invoke-Native -File $condaExe -Arguments @('config', '--show-sources')
            $solver = Invoke-Native -File $condaExe -Arguments @('config', '--show', 'solver')
        } finally {
            $env:PYTHONUTF8 = $previous
        }
        if ($sources.ExitCode -ne 0 -or $solver.ExitCode -ne 0) {
            Write-Warning "conda could not read the config: $($sources.Output) $($solver.Output)"
            $problems += 'conda rejected the config'
        } else {
            Write-Host "  $($solver.Output)" -ForegroundColor Gray
            if ($sources.Output -notmatch [regex]::Escape('.condarc')) {
                $problems += 'conda does not list .condarc as a source'
            }
            $needed = @()
            if ($solver.Output -match 'rattler') {
                $needed += 'conda-rattler-solver'
            }
            if ([IO.File]::ReadAllText($source) -match 'anaconda-auth') {
                $needed += 'anaconda-auth'
            }
            foreach ($package in $needed) {
                $listed = Invoke-Native -File $condaExe -Arguments @('list', '--name', 'base', "^$package`$")
                if ($listed.Output -notmatch "(?m)^$([regex]::Escape($package))\s") {
                    Write-Warning ("Your condarc needs $package but it is not installed in base. Install it " +
                        "first: conda install --name base $package")
                    $problems += "$package missing"
                }
            }
        }
    }
    if ($problems.Count -gt 0) {
        Write-Warning "conda config not fully applied: $($problems -join '; ')"
        $script:SomethingFailed = $true
    } else {
        Write-Host "Verify: conda reads $target." -ForegroundColor Green
    }
}

# Copies one file to one place, keeping a one-time .bak of what it replaces. Returns problems (empty = verified).
function Copy-ConfigFile {
    param([string]$Source, [string]$Target)
    $null = New-Item -ItemType Directory -Path (Split-Path -Parent $Target) -Force
    $sourceHash = (Get-FileHash -LiteralPath $Source -Algorithm SHA256).Hash
    if ([IO.File]::Exists($Target)) {
        if ((Get-FileHash -LiteralPath $Target -Algorithm SHA256).Hash -eq $sourceHash) {
            Write-Host "  $Target is already up to date." -ForegroundColor Gray
            return @()
        }
        if (-not [IO.File]::Exists("$Target.bak")) {
            Copy-Item -LiteralPath $Target -Destination "$Target.bak"
        }
    }
    Copy-Item -LiteralPath $Source -Destination $Target -Force
    Write-Host "  wrote $Target" -ForegroundColor Gray
    if ((Get-FileHash -LiteralPath $Target -Algorithm SHA256).Hash -ne $sourceHash) {
        return @("$Target does not match the source")
    }
    @()
}

function Get-ConfigSourceFile {
    param([string]$Folder, [string[]]$Names, [string]$Tool)
    if (-not $ConfigSource) {
        throw "Configuring $Tool needs -ConfigSource <folder that contains a $Folder folder>."
    }
    $own = Join-Path $ConfigSource $Folder
    $found = $Names | ForEach-Object { Join-Path $own $_ } | Where-Object { [IO.File]::Exists($_) } |
        Select-Object -First 1
    if (-not $found) {
        throw "No $($Names -join ' or ') in $own."
    }
    $found
}

function Complete-ConfigStep {
    param([string]$Label, [string[]]$Problems, [string]$Ok)
    if ($Problems.Count -gt 0) {
        Write-Warning "$Label config not fully applied: $($Problems -join '; ')"
        $script:SomethingFailed = $true
    } else {
        Write-Host "Verify: $Ok" -ForegroundColor Green
    }
}

function Find-GitExe {
    $command = Get-Command git.exe -ErrorAction SilentlyContinue
    if ($command) {
        return $command.Source
    }
    $own = [IO.Path]::Combine($env:LOCALAPPDATA, 'Programs', 'Git', 'cmd', 'git.exe')
    if ([IO.File]::Exists($own)) {
        return $own
    }
}

function Set-GitConfig {
    $source = Get-ConfigSourceFile -Folder 'git' -Names @('config', '.gitconfig') -Tool 'git'
    $gitExe = Find-GitExe
    if (-not $gitExe) {
        throw 'git.exe was not found. Run -Install Git first (and open a new terminal if it was just installed).'
    }
    $target = Join-Path $env:USERPROFILE '.gitconfig'
    Write-Step "Configuring git: keys from $source -> $target"
    if ([IO.File]::Exists($target) -and -not [IO.File]::Exists("$target.bak")) {
        Copy-Item -LiteralPath $target -Destination "$target.bak"
    }
    $listing = Invoke-Native -File $gitExe -Arguments @('config', '--file', $source, '--list')
    if ($listing.ExitCode -ne 0) {
        throw "git could not read $source : $($listing.Output)"
    }
    $wanted = [ordered]@{}
    foreach ($line in ($listing.Output -split "`r?`n")) {
        if ($line -match '\A([^=]+)=(.*)\z') {
            $wanted[$Matches[1]] = $Matches[2]
        }
    }
    # Identity is personal: it comes from the parameters, not the (public) repo.
    if ($GitUserName) {
        $wanted['user.name'] = $GitUserName
    }
    if ($GitUserEmail) {
        $wanted['user.email'] = $GitUserEmail
    }
    $problems = @()
    $missing = @()
    foreach ($key in $wanted.Keys) {
        $value = $wanted[$key]
        if ([string]::IsNullOrWhiteSpace($value)) {
            $current = Invoke-Native -File $gitExe -Arguments @('config', '--global', '--get', $key)
            if ($current.ExitCode -ne 0 -or -not $current.Output.Trim()) {
                $missing += $key
            } else {
                Write-Host "  $key is empty in the source; keeping your existing value." -ForegroundColor Gray
            }
            continue
        }
        $set = Invoke-Native -File $gitExe -Arguments @('config', '--global', $key, $value)
        if ($set.ExitCode -ne 0) {
            $problems += "could not set $key"
            continue
        }
        $back = Invoke-Native -File $gitExe -Arguments @('config', '--global', '--get', $key)
        if ($back.ExitCode -ne 0 -or $back.Output.Trim() -ne $value) {
            $problems += "$key did not read back as set"
        } else {
            Write-Host "  $key = $value" -ForegroundColor Gray
        }
    }
    if ($missing.Count -gt 0) {
        Write-Warning ("git has no value for: $($missing -join ', '). Commits will fail until they are set. Re-run " +
            "with -GitUserName and -GitUserEmail, or run: git config --global user.name 'Your Name'")
        $problems += "missing $($missing -join ', ')"
    }
    Complete-ConfigStep -Label 'git' -Problems $problems -Ok "git global config applied ($target)."
}

function Set-PowerShellProfile {
    $source = Get-ConfigSourceFile -Folder 'powershell' -Names @('Microsoft.PowerShell_profile.ps1') `
        -Tool 'PowerShell'
    $problems = @()
    $profiles = Get-ProfilePaths
    foreach ($name in $profiles.Keys) {
        Write-Step "Applying the $name profile ($($profiles[$name]))"
        $problems += @(Copy-ConfigFile -Source $source -Target $profiles[$name])
    }

    # The profile runs `conda.exe shell.powershell hook`, and Miniconda was installed without touching PATH.
    $scripts = [IO.Path]::Combine($env:USERPROFILE, 'miniconda3', 'Scripts')
    if ([IO.File]::Exists((Join-Path $scripts 'conda.exe'))) {
        Add-UserPath -Directory $scripts
        $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
        if (($userPath -split ';' | ForEach-Object { [Environment]::ExpandEnvironmentVariables($_).TrimEnd('\') }) `
                -notcontains $scripts) {
            $problems += 'Miniconda Scripts folder not on the user PATH'
        }
    } else {
        Write-Host '  Miniconda is not installed, so the profile will skip its conda hook.' -ForegroundColor Yellow
    }
    foreach ($tool in 'starship', 'eza', 'nvim') {
        if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) {
            Write-Host "  note: $tool is not on PATH in this session; the profile skips or lacks it until it is." `
                -ForegroundColor Yellow
        }
    }
    Write-ExecutionPolicyCheck
    Complete-ConfigStep -Label 'PowerShell profile' -Problems $problems `
        -Ok 'both PowerShell profiles match the source. Open a new terminal to load them.'
}

function Set-PsmuxConfig {
    $source = Get-ConfigSourceFile -Folder 'psmux' -Names @('psmux.conf', '.psmux.conf') -Tool 'psmux'
    $target = Join-Path $env:USERPROFILE '.psmux.conf'
    Write-Step "Configuring psmux: $source -> $target"
    $problems = @(Copy-ConfigFile -Source $source -Target $target)
    if (-not (Get-Command pwsh -ErrorAction SilentlyContinue)) {
        $own = [IO.Path]::Combine($env:LOCALAPPDATA, 'Programs', 'PowerShell7', 'pwsh.exe')
        if (-not [IO.File]::Exists($own)) {
            Write-Warning 'The psmux config sets default-shell pwsh, but pwsh was not found. Run -Install PowerShell7.'
            $problems += 'pwsh not found'
        }
    }
    if (-not (Get-Command psmux -ErrorAction SilentlyContinue)) {
        Write-Host '  note: psmux is not on PATH in this session (run -Install Psmux, then open a new terminal).' `
            -ForegroundColor Yellow
    }
    Complete-ConfigStep -Label 'psmux' -Problems $problems -Ok "psmux reads $target (first file it looks for)."
}

function Set-RuffConfig {
    $source = Get-ConfigSourceFile -Folder 'ruff' -Names @('ruff.toml', '.ruff.toml') -Tool 'ruff'
    $target = [IO.Path]::Combine($env:APPDATA, 'ruff', 'ruff.toml')
    Write-Step "Configuring ruff: $source -> $target"
    $problems = @(Copy-ConfigFile -Source $source -Target $target)
    if (-not (Get-Command ruff -ErrorAction SilentlyContinue)) {
        Write-Host ('  note: no ruff.exe on PATH. The VS Code Ruff extension bundles its own and reads this ' +
            'file too; for the command line, conda install ruff.') -ForegroundColor Yellow
    }
    Complete-ConfigStep -Label 'ruff' -Problems $problems `
        -Ok "ruff user config at $target (used where a project has no ruff config)."
}

function Set-NeovimConfig {
    if (-not $ConfigSource) {
        throw 'Configuring Neovim needs -ConfigSource <folder that contains an nvim folder with init.lua>.'
    }
    $own = Join-Path $ConfigSource 'nvim'
    if (-not [IO.File]::Exists((Join-Path $own 'init.lua'))) {
        throw "No init.lua in $own."
    }
    $target = [IO.Path]::Combine($env:LOCALAPPDATA, 'nvim')
    Write-Step "Configuring Neovim in $target"
    $problems = @(Copy-ConfigTree -Source $own -Destination $target)
    foreach ($relative in 'init.lua', 'lua\config\lazy.lua') {
        if ([IO.File]::Exists((Join-Path $own $relative)) -and
                -not [IO.File]::Exists((Join-Path $target $relative))) {
            $problems += "$relative missing"
        }
    }
    $count = @(Get-ChildItem -LiteralPath $own -Recurse -File).Count
    $present = @(Get-ChildItem -LiteralPath $target -Recurse -File |
        Where-Object { $_.FullName -notmatch '\.bak\z' }).Count
    if ($present -lt $count) {
        $problems += "only $present of $count files are in $target"
    }
    if (-not (Find-GitExe)) {
        Write-Warning 'git was not found: lazy.nvim cannot install plugins on first start. Run -Install Git.'
    }
    foreach ($tool in 'nvim', 'node', 'python') {
        if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) {
            Write-Host "  note: $tool is not on PATH in this session." -ForegroundColor Yellow
        }
    }
    Complete-ConfigStep -Label 'Neovim' -Problems $problems `
        -Ok "$count config files are in $target. Start nvim once to install plugins."
}

function Invoke-Main {
    if (Test-Selected 'VSCode') {
        Install-VSCode
    }
    if (Test-Selected 'Settings') {
        Set-VSCodeSettings
        Test-VSCodeSettings
    }
    if (Test-Selected 'BuildTools') {
        Install-BuildTools
    }
    foreach ($name in $script:GitHubTools.Keys) {
        if (Test-Selected $name) {
            Install-GitHubTool -Name $name
        }
    }
    if (Test-Selected 'Git') {
        Install-Git
    }
    if (Test-Selected 'NerdFont') {
        Install-NerdFont
    }
    if (Test-Selected 'Miniconda') {
        Install-Miniconda
    }
    if (Test-Selected 'CondaTools') {
        Install-CondaTools
    }
    if (Test-Selected 'DotNet') {
        Install-DotNet
    }
    if (Test-Selected 'NetFxRefs') {
        Install-NetFxRefs
    }
    if (Test-Configured 'WindowsTerminal') {
        Set-WindowsTerminalFont
    }
    if (Test-Configured 'Yazi') {
        Set-YaziConfig
    }
    if (Test-Configured 'Eza') {
        Set-EzaConfig
    }
    if (Test-Configured 'Starship') {
        Set-StarshipConfig
    }
    if (Test-Configured 'Conda') {
        Set-CondaConfig
    }
    if (Test-Configured 'Git') {
        Set-GitConfig
    }
    if (Test-Configured 'Psmux') {
        Set-PsmuxConfig
    }
    if (Test-Configured 'Ruff') {
        Set-RuffConfig
    }
    if (Test-Configured 'PowerShell') {
        Set-PowerShellProfile
    }
    if (Test-Configured 'Neovim') {
        Set-NeovimConfig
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
