---
Module Name: EZLog
online version: https://github.com/apetitjean/EZLog
schema: 2.0.0
---

# Write-EZLog

## SYNOPSIS
Writes an EZLog header, timestamped event, or footer.

## DESCRIPTION
Write-EZLog creates readable log files with contextual header information,
timestamped INF/WAR/ERR events, and a footer containing the elapsed duration.
Message contents are literal: braces, delimiter characters, and embedded
newlines are preserved.

-Header creates or replaces the target file. Events and the footer are appended.
The footer requires a valid header timestamp. Logging errors honor -ErrorAction.

## EXAMPLES

### Example 1

```powershell
Write-EZLog -Header -LogFile 'C:\Logs\application.log'
Write-EZLog -Category INF -Message 'Application started' -LogFile 'C:\Logs\application.log' -ToScreen
Write-EZLog -Category WAR -Message 'Disk space is running low' -LogFile 'C:\Logs\application.log' -ToScreen
Write-EZLog -Footer -LogFile 'C:\Logs\application.log'
```

Writes events to disk and displays them on the host. INF is cyan and WAR is yellow.

### Example 2

```powershell
$PSDefaultParameterValues['Write-EZLog:LogFile'] = 'C:\Logs\application.log'
$PSDefaultParameterValues['Write-EZLog:Delimiter'] = ';'
Write-EZLog -Header
Write-EZLog -Category INF -Message 'Processing started'
Write-EZLog -Footer
$PSDefaultParameterValues.Remove('Write-EZLog:LogFile')
$PSDefaultParameterValues.Remove('Write-EZLog:Delimiter')
```

Reuses the same path and delimiter without repeating them on every call.
Defaults apply in the current scope; remove them when no longer needed.

### Example 3

```powershell
Write-EZLog -Header -LogFile 'C:\Logs\application.log' -Delimiter ','
Write-EZLog 'INF' 'Application started' -LogFile 'C:\Logs\application.log' -Delimiter ','
Write-EZLog -Category WAR -Msg 'Disk space is running low' -LogFile 'C:\Logs\application.log' -Delimiter ','
Write-EZLog -Footer -LogFile 'C:\Logs\application.log' -Delimiter ','
```

Shows positional Category/Message values and the Msg alias. A comma delimiter
produces a log suitable for comma-oriented processing.

### Example 4

```powershell
Write-EZLog -Header -LogFile 'C:\Logs\application.log' -Delimiter "`t"
Write-EZLog -Category INF -Message 'Column-oriented event' -LogFile 'C:\Logs\application.log' -Delimiter "`t"
Write-EZLog -Footer -LogFile 'C:\Logs\application.log' -Delimiter "`t"
```

Uses a tab delimiter for logs consumed by tools that expect tab-separated fields.
Use the same delimiter for the header, every event, and the footer.

### Example 5

```powershell
Write-EZLog -Category INF -Message 'Literal values: {0}, {1}, and {name}' -LogFile 'C:\Logs\application.log' -Delimiter ';'
Write-EZLog -Category WAR -Message ' left; middle; right ' -LogFile 'C:\Logs\application.log' -Delimiter ';'
```

Preserves format braces, delimiter characters, and leading/trailing spaces
literally instead of interpreting them as PowerShell format expressions.

### Example 6

```powershell
$details = "First line`nSecond line`nThird line"
Write-EZLog -Category INF -Message $details -LogFile 'C:\Logs\application.log'
```

Writes a multiline message. ConvertFrom-EZLog keeps its physical lines together
as one event instead of treating each continuation line as a new event.

### Example 7

```powershell
$LogFile = Join-Path $PWD 'backup.log'
Write-EZLog -Header -LogFile $LogFile
try {
    Write-EZLog -Category INF -Message 'Backup started' -LogFile $LogFile
    # Invoke the real backup operation here.
    $backupSucceeded = $true
    if (-not $backupSucceeded) { throw 'Backup failed.' }
}
catch {
    Write-EZLog -Category ERR -Message $_.Exception.Message -LogFile $LogFile
    throw
}
finally {
    Write-EZLog -Footer -LogFile $LogFile
}
```

Ensures that a footer is written when the operation succeeds or fails.

### Example 8

```powershell
Set-Content -LiteralPath 'C:\Logs\invalid.log' -Value 'not an EZLog header'
Write-EZLog -Footer -LogFile 'C:\Logs\invalid.log' -ErrorAction Continue
Write-EZLog -Category INF -Message 'Caller continues after logging error' -LogFile 'C:\Logs\application.log'
```

Demonstrates non-terminating logging errors. With -ErrorAction Stop, the footer
failure becomes terminating and can be handled by the caller's try/catch.

### Example 9

```powershell
function Write-TaskEvent {
    param(
        [string]$LogFile,
        [ValidateSet('INF', 'WAR', 'ERR')]
        [string]$Category = 'INF',
        [Parameter(Mandatory)][string]$Message
    )
    Write-EZLog -Category $Category -Message $Message -LogFile $LogFile -Delimiter ';'
}
Write-TaskEvent -LogFile 'C:\Logs\tasks.log' -Message 'Task completed'
```

Wraps EZLog in a reusable function with a constrained category and mandatory
message. This centralizes delimiter and error-handling policy for a script.

### Example 10

```powershell
$LogFile = 'C:\Logs\shared-task.log'
Write-EZLog -Header -LogFile $LogFile -Delimiter ';'
try {
    Write-TaskEvent -LogFile $LogFile -Message 'First step completed'
    Write-TaskEvent -LogFile $LogFile -Category WAR -Message 'Second step needs attention'
}
finally {
    Write-EZLog -Footer -LogFile $LogFile -Delimiter ';'
}
```

Lets several functions append to one log while the main script owns exactly one
header and footer. For independent logs, give each component a different LogFile.

## PARAMETERS

### -Category

Event category: INF (information), WAR (warning), or ERR (error).
Legacy enum objects and numeric values 0, 1, and 2 are also accepted.

### -Message

Literal message to write. Embedded newlines are preserved. Alias: Msg.

### -Header

Writes a header and replaces the target file, matching earlier EZLog versions.

### -Footer

Appends a footer and calculates duration from the header start date.

### -LogFile

Path of the target log file. The parent directory must already exist.

### -Delimiter

Single-character delimiter between date, category, and message.
The default is based on the current culture's list separator.

### -ToScreen

Also displays the formatted output on the host. INF is cyan, WAR yellow,
and ERR red.

## INPUTS

None.

## OUTPUTS

None.

## RELATED LINKS

- https://github.com/apetitjean/EZLog
