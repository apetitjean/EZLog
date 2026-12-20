---
Module Name: EZLog
online version: https://github.com/apetitjean/EZLog
schema: 2.0.0
---

# Invoke-EZLogRotation

## SYNOPSIS
Deletes or archives old files according to count or time retention.

## DESCRIPTION
Invoke-EZLogRotation keeps either the newest N files or files from the current
Daily, Weekly, Monthly, or Yearly period. Older candidates are deleted, or
archived to ZIP before deletion.

Always preview a new rotation with -WhatIf. The Path parameter is a directory;
use Filter for the file pattern. Newest retention sorts by LastWriteTime and name.
Time retention uses the current culture to determine the start of the week.

When ArchiveTo is used, the parent directory must already exist and every
selected source must be verified in the ZIP before any source is deleted.
Existing duplicate names stop the operation unless OverwriteArchive is used.

## EXAMPLES

### Example 1

```powershell
Invoke-EZLogRotation -Path 'C:\Logs' -Filter '*.log' -Newest 15 -WhatIf
```

Previews which files would be removed while keeping the 15 newest logs.
Inspect the output, then rerun without -WhatIf to perform the rotation.

### Example 2

```powershell
Invoke-EZLogRotation -Path 'C:\Logs' -Filter '*.log' -Newest 15
```

Performs count-based rotation after a separate -WhatIf review. Only files beyond
the 15 newest are removed.

### Example 3

```powershell
Invoke-EZLogRotation -Path 'C:\Logs' -Filter '*.log' -Newest 15 -Confirm
```

Asks for confirmation before applying the rotation. Use -Confirm:$false in an
unattended script only after the retention rule has been reviewed and tested.

### Example 4

```powershell
Invoke-EZLogRotation -Path 'C:\Logs' -Filter '*.log' -Interval Daily -WhatIf
```

Previews removal of files older than the start of the current day.

### Example 5

```powershell
Invoke-EZLogRotation -Path 'C:\Logs' -Filter '*.log' -Interval Monthly -WhatIf
```

Previews removal of files older than the first day of the current month.

### Example 6

```powershell
Invoke-EZLogRotation -Path 'C:\Logs' -Filter '*.log' -Interval Yearly -WhatIf
```

Previews removal of files older than January 1 of the current year.

### Example 7

```powershell
Invoke-EZLogRotation -Path 'C:\Logs' -Filter '*.log' -Interval Weekly -WhatIf
```

Previews removal of log files older than the beginning of the current week.
The first day of the week follows the current PowerShell culture.

### Example 8

```powershell
$null = New-Item -ItemType Directory -Path 'C:\Archives' -Force
Invoke-EZLogRotation -Path 'C:\Logs' -Filter '*.log' -Newest 15 `
    -ArchiveTo 'C:\Archives\application-logs.zip' -WhatIf
```

Previews archiving and deletion. Source files are deleted only after all
selected files have been written to the ZIP and verified.

### Example 9

```powershell
Invoke-EZLogRotation -Path 'C:\Logs' -Filter '*.log' -Interval Monthly `
    -ArchiveTo 'C:\Archives\application-logs.zip' -OverwriteArchive
```

Archives files older than the current month and replaces the destination ZIP
with this rotation's files. Use this switch carefully: previous archive content
is not retained.

### Example 10

```powershell
$candidates = Get-ChildItem 'C:\Logs' -Filter '*.log' -File |
    Sort-Object LastWriteTime, Name -Descending |
    Select-Object -Skip 15
$candidates | Select-Object FullName, LastWriteTime
```

Independently lists the files selected by count-based retention before calling
Invoke-EZLogRotation. This is useful when building an approval workflow.

### Example 11

```powershell
Push-Location 'C:\Logs'
try {
    Invoke-EZLogRotation -Path . -Filter '*.log' -Newest 15 `
        -ArchiveTo 'application-logs.zip' -WhatIf
}
finally {
    Pop-Location
}
```

Uses a relative archive path. It is resolved against the current PowerShell
location, and the ZIP in that directory is excluded from rotation candidates.

### Example 12

```powershell
Invoke-EZLogRotation -Path 'C:\Logs' -Filter 'application-*.log' -Newest 5 -WhatIf
```

Restricts rotation to one application's files. Other .log files in the same
directory are not candidates because they do not match the filter.

### Example 13

```powershell
Invoke-EZLogRotation -Path 'C:\Logs' -Filter '*.log' -Newest 15 `
    -ArchiveTo 'C:\Archives\application-logs.zip' -ErrorAction Stop
```

Makes archive failures terminating so an automated job can catch them, alert,
and avoid continuing as though rotation succeeded.

## PARAMETERS

### -Path

Existing directory containing files to rotate.

### -Filter

File filter applied inside Path, for example *.log.

### -Newest

Number of newest files to keep. Must be at least 1.

### -Interval

Retention period: Daily, Weekly, Monthly, or Yearly. Files older than the
beginning of the current period are candidates. Legacy enum objects and numeric
values are accepted.

### -ArchiveTo

ZIP file to create or update. Its parent directory must already exist.
The destination archive is excluded from rotation candidates.

### -OverwriteArchive

Replaces the destination archive with files from the current rotation instead
of appending. Without this switch, an existing duplicate file name stops rotation.

### -WhatIf



### -Confirm



## INPUTS

None.

## OUTPUTS

None.

## RELATED LINKS

- https://github.com/apetitjean/EZLog
