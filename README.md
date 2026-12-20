[![Build status](https://ci.appveyor.com/api/projects/status/uk66ctiqlf8ntpb2?svg=true)](https://ci.appveyor.com/project/apetitjean/ezlog)

# EZLog

EZLog is a lightweight PowerShell module for writing readable, timestamped log files. It provides a simple logging command, a parser for exploiting existing logs, and safe file rotation with optional ZIP archiving.

- Repository: https://github.com/apetitjean/EZLog
- PowerShell Gallery: https://www.powershellgallery.com/packages/EZLog
- Requires PowerShell 5.1 or later.

## Commands

| Command | Purpose |
| --- | --- |
| `Write-EZLog` | Write a header, timestamped events, and a footer. |
| `ConvertFrom-EZLog` | Convert a log into `Header`, `Events`, and `Footer` objects. |
| `Invoke-EZLogRotation` | Delete or archive old files by count or retention period. |

## Installation

Install the latest release published on PowerShell Gallery:

```powershell
Install-Module -Name EZLog -Scope CurrentUser
Import-Module EZLog
```

To test this source tree instead (use the full manifest path so an older PSGallery version is not loaded):

```powershell
Import-Module ./src/EZLog.psd1 -Force
```

For the colored header/event/footer demonstration, run the included portable script:

```powershell
./Show-EZLogDemo.ps1 -ModulePath ./src/EZLog.psd1
```

The script verifies that EZLog 2.3.0 is loaded. It uses the .NET temporary directory and accepts `-LogDirectory` to override it; it does not depend on `$env:TEMP`, which is often unset on macOS and Linux.

## Quick start

```powershell
$LogDirectory = Join-Path $PWD 'logs'
$null = New-Item -ItemType Directory -Path $LogDirectory -Force
$LogFile = Join-Path $LogDirectory 'application.log'

Write-EZLog -Header -LogFile $LogFile -Delimiter ';'
Write-EZLog -Category INF -Message 'Application started' -LogFile $LogFile -Delimiter ';'
Write-EZLog -Category WAR -Message 'Disk space is running low' -LogFile $LogFile -Delimiter ';'
Write-EZLog -Category ERR -Message 'The backup job failed' -LogFile $LogFile -Delimiter ';'
Write-EZLog -Footer -LogFile $LogFile -Delimiter ';'
```

`-Header` creates or **replaces** the target file. Events are appended, and `-Footer` calculates the duration from the header timestamp. Pass `-LogFile` on every call, or configure default parameters as shown below.

### Example output

```text
+----------------------------------------------------------------------------------------+
Script fullname          : C:\Scripts\Backup-Mailboxes.ps1
When generated           : 2026-12-20 14:30:00
Current user             : CONTOSO\svc-backup
Current computer         : SRV-BACKUP01
Operating System         : Microsoft Windows 11 Enterprise
OS Architecture          : 64-bit
+----------------------------------------------------------------------------------------+

2026-12-20 14:30:03; INF; Application started
2026-12-20 14:30:05; WAR; Disk space is running low
2026-12-20 14:30:09; ERR; The backup job failed

+----------------------------------------------------------------------------------------+
End time                 : 2026-12-20 14:30:09
Total duration (seconds) : 9
Total duration (minutes) : 0.15
+----------------------------------------------------------------------------------------+
```

The examples below reuse `$LogDirectory` and `$LogFile` from the quick start.

## Practical examples

### Use default parameters and display events in the console

Default parameters avoid repeating the same path and delimiter. They apply in the current PowerShell scope.

```powershell
$PSDefaultParameterValues['Write-EZLog:LogFile'] = $LogFile
$PSDefaultParameterValues['Write-EZLog:Delimiter'] = ';'
$PSDefaultParameterValues['Write-EZLog:ToScreen'] = $true

Write-EZLog -Header
Write-EZLog -Category INF -Message 'Processing mailboxes'
Write-EZLog -Category WAR -Message 'Mailbox quota exceeded'
Write-EZLog -Footer
```

Information is cyan, warnings are yellow, and errors are red when `-ToScreen` is used.

### Color output with `-ToScreen`

```powershell
./Show-EZLogDemo.ps1 -ModulePath ./src/EZLog.psd1
```

The script imports the manifest explicitly, verifies that EZLog 2.3.0 is loaded, and displays the header, three events, and footer. It uses the .NET temporary directory and accepts `-LogDirectory` to override it; it does not depend on `$env:TEMP`, which is often unset on macOS and Linux.

![EZLog -ToScreen showing INF in cyan, WAR in yellow, and ERR in red](docs/images/ezlog-toscreen-colors.png)

*Authentic macOS terminal screenshot supplied and validated by the maintainer. It shows the complete header, INF/WAR/ERR events, and footer from `Show-EZLogDemo.ps1`; no color legend or other content was added to the image. Colors can vary with the terminal and PowerShell host.*

Remove the default values when they are no longer needed:

```powershell
$PSDefaultParameterValues.Remove('Write-EZLog:LogFile')
$PSDefaultParameterValues.Remove('Write-EZLog:Delimiter')
$PSDefaultParameterValues.Remove('Write-EZLog:ToScreen')
```

### Guarantee a footer with `try/catch/finally`

```powershell
Write-EZLog -Header -LogFile $LogFile -Delimiter ';'
try {
    Write-EZLog -Category INF -Message 'Backup started' -LogFile $LogFile -Delimiter ';'

    # Replace this example condition with the real operation.
    $backupSucceeded = $true
    if (-not $backupSucceeded) {
        throw 'The backup operation failed.'
    }
}
catch {
    Write-EZLog -Category ERR -Message $_.Exception.Message -LogFile $LogFile -Delimiter ';'
    throw
}
finally {
    Write-EZLog -Footer -LogFile $LogFile -Delimiter ';'
}
```

### Preserve braces, delimiters, and multiline messages

Message content is written literally. PowerShell format placeholders and delimiter characters are not interpreted.

```powershell
Write-EZLog -Category INF -Message 'Literal values: {0}, {1}, and {name}' -LogFile $LogFile -Delimiter ';'
Write-EZLog -Category WAR -Message 'First line; still the same message`nSecond line' -LogFile $LogFile -Delimiter ';'
```

### Find errors and inspect the duration

```powershell
$result = ConvertFrom-EZLog -FilePath $LogFile

$result.Header
$result.Events | Where-Object { $_.Category -eq 'ERR' }
$result.Events | Select-Object Date, Category, Message | Format-Table -AutoSize
$result.Footer.Duration
```

Event `Date` values, header `WhenGenerated`, footer `EndTime`, and footer `Duration` are typed as `DateTime` or `TimeSpan` when the log contains valid timestamps.

### Summarize every log in a directory

`ConvertFrom-EZLog` accepts strings through the pipeline and returns one independent result per file. Pass `FullName`, not `FileInfo` objects.

```powershell
$summary = foreach ($file in Get-ChildItem -LiteralPath $LogDirectory -Filter '*.log' -File) {
    $log = ConvertFrom-EZLog -FilePath $file.FullName
    [pscustomobject]@{
        File     = $file.Name
        Errors   = @($log.Events | Where-Object { $_.Category -eq 'ERR' }).Count
        Warnings = @($log.Events | Where-Object { $_.Category -eq 'WAR' }).Count
        Duration = $log.Footer.Duration
    }
}

$summary | Format-Table -AutoSize
```

### Export a log as JSON

```powershell
$log = ConvertFrom-EZLog -FilePath $LogFile
$jsonFile = Join-Path $LogDirectory 'application.json'
$log | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $jsonFile
```

The JSON date representation can differ between Windows PowerShell 5.1 and PowerShell 7.

### Preview and run count-based rotation

Always inspect the candidates with `-WhatIf` before deleting files.

```powershell
Invoke-EZLogRotation -Path $LogDirectory -Filter '*.log' -Newest 15 -WhatIf

# After checking the output, run the same command without -WhatIf:
Invoke-EZLogRotation -Path $LogDirectory -Filter '*.log' -Newest 15
```

`-Path` is the directory and `-Filter` is the file pattern. The newest files are selected by `LastWriteTime`, then by name.

### Archive files before deleting them

```powershell
$ArchiveDirectory = Join-Path $PWD 'archives'
$null = New-Item -ItemType Directory -Path $ArchiveDirectory -Force
$ArchiveFile = Join-Path $ArchiveDirectory 'application-logs.zip'

Invoke-EZLogRotation -Path $LogDirectory -Filter '*.log' -Newest 15 `
    -ArchiveTo $ArchiveFile -WhatIf
```

The archive parent directory must already exist. Source files are deleted only after every selected file has been added to the ZIP and verified. If the archive already contains a selected file name, rotation stops unless `-OverwriteArchive` is explicitly supplied. `-OverwriteArchive` replaces the archive with the current rotation's files; it does not append.

### Use time-based retention

```powershell
Invoke-EZLogRotation -Path $LogDirectory -Filter '*.log' -Interval Weekly -WhatIf
Invoke-EZLogRotation -Path $LogDirectory -Filter '*.log' -Interval Monthly -WhatIf
```

Available intervals are `Daily`, `Weekly`, `Monthly`, and `Yearly`. Files older than the start of the current period are rotation candidates. The start of the week follows the current PowerShell culture. Use `-WhatIf` to verify the cutoff and candidates before running the rotation.

### Reuse EZLog in functions and nested scripts

For independent logs, pass a different `-LogFile` to each script or function. Each component can own its header and footer:

```powershell
$childLog = Join-Path $LogDirectory 'child-task.log'
& ./Invoke-ChildTask.ps1 -LogFile $childLog
```

For a shared log, let the main script own the header and footer. Functions should only append events:

```powershell
function Write-BackupEvent {
    param(
        [string]$LogFile,
        [string]$Message,
        [ValidateSet('INF', 'WAR', 'ERR')]
        [string]$Category = 'INF'
    )

    Write-EZLog -Category $Category -Message $Message -LogFile $LogFile -Delimiter ';'
}

Write-EZLog -Header -LogFile $LogFile -Delimiter ';'
try {
    Write-BackupEvent -LogFile $LogFile -Message 'First backup step completed'
    Write-BackupEvent -LogFile $LogFile -Message 'Second backup step completed'
}
finally {
    Write-EZLog -Footer -LogFile $LogFile -Delimiter ';'
}
```

These patterns are covered by sequential integration tests. Concurrent writes to the same file are not guaranteed to be thread-safe.

## Command example library

The comment-based help and `src/docs/` contain **35 practical examples**:

| Command | Examples | Main scenarios |
| --- | ---: | --- |
| `Write-EZLog` | 10 | Complete logging, console output, defaults, positional parameters and `Msg`, comma/tab delimiters, literal and multiline messages, guaranteed footers, error handling, reusable functions, shared logs. |
| `ConvertFrom-EZLog` | 12 | Inspection, category/text/date filters, recent events, grouping, multi-file pipelines and summaries, JSON/CSV exports, operational reports. |
| `Invoke-EZLogRotation` | 13 | Count/time retention, `-WhatIf`/`-Confirm`, all intervals, archiving and overwrite behavior, candidate review, relative paths, filters, error handling. |

Display the complete catalog directly in PowerShell:

```powershell
Get-Help Write-EZLog -Examples
Get-Help ConvertFrom-EZLog -Examples
Get-Help Invoke-EZLogRotation -Examples
```

## Version 2.3.0 compatibility and safety notes

- Braces, delimiter characters, and multiline messages are preserved literally.
- `ConvertFrom-EZLog` emits one independent object per input file.
- Multiline messages retain their original `LF`, `CRLF`, or legacy `CR` newlines.
- Logging errors honor `-ErrorAction`; importing the module does not change the caller's preference.
- Rotation supports `-WhatIf` and `-Confirm` and includes `Weekly` retention.
- Existing calls using category/interval names, enum objects, or legacy numeric values remain supported.
- If EZLog 2.2.x already loaded `[Interval]` in the session, use a fresh session for direct `[Interval]::Weekly` expressions. `-Interval Weekly` works without restarting.

See `CHANGELOG.md` for the complete list of changes.

## Tests

From the repository root:

```powershell
Invoke-Pester -Path ./src/EZLog.Tests.ps1 -Output Detailed
```

The suite covers formatting, parsing, rotation safety, backward compatibility, nested scripts, external functions, and functions sharing one log.

## Documentation

```powershell
Get-Help Write-EZLog -Full
Get-Help ConvertFrom-EZLog -Full
Get-Help Invoke-EZLogRotation -Full
```

Additional references are available in `src/docs/`.
