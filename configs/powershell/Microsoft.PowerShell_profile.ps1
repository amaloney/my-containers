# ============================================================================
# PowerShell Profile
# ============================================================================

# PSReadLine - history search with arrow keys (like bash .inputrc)
Set-PSReadLineOption -EditMode Emacs
Set-PSReadLineOption -HistorySearchCursorMovesToEnd
Set-PSReadLineKeyHandler -Key UpArrow -Function HistorySearchBackward
Set-PSReadLineKeyHandler -Key DownArrow -Function HistorySearchForward

# History settings
Set-PSReadLineOption -HistoryNoDuplicates
Set-PSReadLineOption -MaximumHistoryCount 10000

# Editor
$env:EDITOR = "nvim"
$env:VISUAL = "nvim"

# >>> windows-dev-setup: dotnet >>>
# Per-user .NET SDK first on PATH, ahead of a machine-wide dotnet in Program Files.
$userDotNet = Join-Path $env:LOCALAPPDATA 'Microsoft\dotnet'
if (Test-Path -LiteralPath (Join-Path $userDotNet 'dotnet.exe')) {
    $env:DOTNET_ROOT = $userDotNet
    $env:Path = (@($userDotNet) + @($env:Path -split ';' |
            Where-Object { $_ -and $_.TrimEnd('\') -ine $userDotNet })) -join ';'
}
# <<< windows-dev-setup: dotnet <<<

# Prevent conda from modifying prompt (let starship handle it)
$env:CONDA_CHANGEPS1 = "false"

# Aliases
Set-Alias -Name vim -Value nvim
Set-Alias -Name vi -Value nvim

# eza (if installed)
if (Get-Command eza -ErrorAction SilentlyContinue) {
    $env:EZA_CONFIG_DIR = "$env:APPDATA\eza"
    Remove-Item Alias:ls -ErrorAction SilentlyContinue
    function ls { eza --icons=auto @args }
    function ll { eza -la --icons=auto @args }
    function la { eza -a --icons=auto @args }
    function lt { eza --tree --icons=auto @args }
}

# Initialize conda shell hook (required for activate/deactivate to work)
if (Get-Command conda.exe -ErrorAction SilentlyContinue) {
    (& conda.exe shell.powershell hook) | Out-String | Invoke-Expression
}

# Starship prompt
if (Get-Command starship -ErrorAction SilentlyContinue) {
    $env:STARSHIP_CONFIG = "$HOME\.config\starship.toml"
    Invoke-Expression (&starship init powershell)
}
