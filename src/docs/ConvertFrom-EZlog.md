---
Module Name: EZLog
online version: https://github.com/apetitjean/EZLog
schema: 2.0.0
---

# ConvertFrom-EZLog

## SYNOPSIS
Converts an EZLog file into header, event, and footer objects.

## DESCRIPTION
ConvertFrom-EZLog returns one hashtable per input file with Header, Events,
and Footer entries. It is useful for filtering errors, summarizing directories,
calculating durations, and exporting logs to JSON or CSV.

Message delimiters and embedded newlines are preserved. Only timestamped
entries at the beginning of a physical line start new events. Malformed files
produce an error instead of a partial result.

## EXAMPLES

### Example 1

```powershell
$log = ConvertFrom-EZLog -FilePath 'C:\Logs\application.log'
$log.Header
$log.Events | Format-Table Date, Category, Message -AutoSize
$log.Footer.Duration
```

Displays the header, all events, and the total duration of one log.

### Example 2

```powershell
$log = ConvertFrom-EZLog -FilePath 'C:\Logs\application.log'
$log.Events | Where-Object Category -eq 'ERR' |
    Select-Object Date, Message | Format-Table -AutoSize
```

Lists only error events. Use WAR instead of ERR for warnings.

### Example 3

```powershell
$log = ConvertFrom-EZLog -FilePath 'C:\Logs\application.log'
$log.Events | Where-Object Category -in 'WAR', 'ERR' |
    Sort-Object Date | Format-Table Date, Category, Message -AutoSize
```

Combines warnings and errors in chronological order for incident review.

### Example 4

```powershell
$log = ConvertFrom-EZLog -FilePath 'C:\Logs\application.log'
$log.Events | Where-Object Message -Like '*timeout*' |
    Select-Object Date, Category, Message
```

Searches message text without parsing the raw file with Select-String.
Use -Match for a regular expression instead of -Like.

### Example 5

```powershell
$since = (Get-Date).AddHours(-24)
$log = ConvertFrom-EZLog -FilePath 'C:\Logs\application.log'
$log.Events | Where-Object { $_.Date -ge $since -and $_.Category -eq 'ERR' }
```

Filters errors from the last 24 hours using the typed Event Date values.

### Example 6

```powershell
$log = ConvertFrom-EZLog -FilePath 'C:\Logs\application.log'
$log.Events | Sort-Object Date -Descending | Select-Object -First 10
```

Displays the ten most recent events. This is useful for a quick health check
without reading the entire raw log.

### Example 7

```powershell
$log = ConvertFrom-EZLog -FilePath 'C:\Logs\application.log'
$log.Events | Group-Object Category |
    Select-Object Name, Count | Format-Table -AutoSize
```

Counts events by category. The same objects can be grouped by hour, script,
or message after adding calculated properties.

### Example 8

```powershell
$summary = foreach ($file in Get-ChildItem 'C:\Logs' -Filter '*.log' -File) {
    $log = ConvertFrom-EZLog -FilePath $file.FullName
    [pscustomobject]@{
        File     = $file.Name
        Errors   = @($log.Events | Where-Object Category -eq 'ERR').Count
        Warnings = @($log.Events | Where-Object Category -eq 'WAR').Count
        Duration = $log.Footer.Duration
    }
}
$summary | Format-Table -AutoSize
```

Produces one summary row per log. Each input file produces an independent result.

### Example 9

```powershell
Get-ChildItem 'C:\Logs' -Filter '*.log' -File |
    ForEach-Object FullName |
    ConvertFrom-EZLog |
    ForEach-Object { $_.Events } |
    Where-Object Category -eq 'ERR'
```

Collects error events from every log in a directory through the pipeline.

### Example 10

```powershell
$log = ConvertFrom-EZLog -FilePath 'C:\Logs\application.log'
$log | ConvertTo-Json -Depth 5 | Set-Content 'C:\Logs\application.json'
```

Exports the complete log as JSON. Date serialization differs between
Windows PowerShell 5.1 and PowerShell 7.

### Example 11

```powershell
$log = ConvertFrom-EZLog -FilePath 'C:\Logs\application.log'
$log.Events | Export-Csv 'C:\Logs\application-events.csv' -NoTypeInformation
```

Exports events for analysis in Excel or another reporting tool.

### Example 12

```powershell
$log = ConvertFrom-EZLog -FilePath 'C:\Logs\application.log'
$report = [pscustomobject]@{
    Script     = $log.Header.ScriptFullname
    Computer   = $log.Header.CurrentComputer
    Started    = $log.Header.WhenGenerated
    Ended      = $log.Footer.EndTime
    Duration   = $log.Footer.Duration
    Errors     = @($log.Events | Where-Object Category -eq 'ERR').Count
}
$report | Format-List
```

Builds a compact operational report from header, footer, and event data.

## PARAMETERS

### -FilePath

Path to one EZLog file. Accepts string paths through the pipeline.
Alias: Path. When processing FileInfo objects, pass their FullName property.

## INPUTS

None.

## OUTPUTS

None.

## RELATED LINKS

- https://github.com/apetitjean/EZLog
