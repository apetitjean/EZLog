# Requires -Version 5.1
<#
.SYNOPSIS
    Demonstrates EZLog colors with a complete header and footer.
.DESCRIPTION
    Run this file with PowerShell, passing the full path to the EZLog 2.3.0 manifest.
    The script intentionally does not use "Import-Module EZLog", which could load an
    older PSGallery version instead of the package you want to demonstrate.
.EXAMPLE
    pwsh -NoProfile -File ./Show-EZLogDemo.ps1 -ModulePath ~/Downloads/EZLog-2.3.0/src/EZLog.psd1
.EXAMPLE
    ./Show-EZLogDemo.ps1 -ModulePath ./src/EZLog.psd1
.EXAMPLE
    ./Show-EZLogDemo.ps1 -ModulePath ./src/EZLog.psd1 -LogDirectory /tmp/ezlog-demo
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [string]$ModulePath,

    [ValidateNotNullOrEmpty()]
    [string]$LogDirectory
)

$ErrorActionPreference = 'Stop'

# PSScriptRoot is available in a script file but empty in an interactive console.
# Resolve the manifest before changing location so relative paths remain predictable.
$manifestPath = $PSCmdlet.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ModulePath)
if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) {
    throw "EZLog manifest not found: $manifestPath"
}

# Remove any previously loaded version to avoid mixing 2.2.x and 2.3.0 types/commands.
Get-Module EZLog | Remove-Module -Force
Import-Module $manifestPath -Force

$loadedModule = Get-Module EZLog |
    Sort-Object Version -Descending |
    Select-Object -First 1
if ($null -eq $loadedModule -or $loadedModule.Version -ne [version]'2.3.0') {
    $actualVersion = if ($null -eq $loadedModule) { '<none>' } else { $loadedModule.Version }
    throw "Expected EZLog 2.3.0, but loaded version $actualVersion from $($loadedModule.Path)"
}

# Use the .NET temporary directory, which works without $env:TEMP on macOS/Linux.
# Callers can select another directory explicitly. If the platform temporary path is
# unavailable, use the script directory, then the current directory as a final fallback.
if (-not $LogDirectory) {
    $temporaryDirectory = [IO.Path]::GetTempPath()
    $fallbackDirectory = if ($PSScriptRoot) { $PSScriptRoot } else { $PWD.Path }
    $LogDirectory = Join-Path $(
        if ($temporaryDirectory) { $temporaryDirectory } else { $fallbackDirectory }
    ) 'EZLog-Demo'
}
$null = New-Item -ItemType Directory -Path $LogDirectory -Force
$logFile = Join-Path $LogDirectory 'demo.log'

Clear-Host
Write-Host "Loaded EZLog $($loadedModule.Version) from $($loadedModule.Path)"
Write-Host "Log file: $logFile"
Write-Host ''

Write-EZLog -Header -LogFile $logFile -Delimiter ';' -ToScreen

Write-EZLog -Category INF `
    -Message 'This is an info to be written in the log file' `
    -LogFile $logFile -Delimiter ';' -ToScreen
Start-Sleep -Milliseconds 500

Write-EZLog -Category WAR `
    -Message 'This is a warning to be written in the log file' `
    -LogFile $logFile -Delimiter ';' -ToScreen
Start-Sleep -Milliseconds 500

Write-EZLog -Category ERR `
    -Message 'This is an error to be written in the log file' `
    -LogFile $logFile -Delimiter ';' -ToScreen
Start-Sleep -Seconds 1

Write-EZLog -Footer -LogFile $logFile -Delimiter ';' -ToScreen
