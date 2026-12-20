#Requires -Version 5.1
# Keep module preferences local to this module. Do not change the caller's ErrorActionPreference.
Set-StrictMode -Version 2

# Public parameters use ValidateSet strings, so an enum already loaded by EZLog 2.2.x
# cannot block an in-process upgrade. The namespaced types are provided for new callers
# that want strongly typed values; legacy global aliases are never removed or replaced.
$namespaceName = 'EZLog.v2_3_0'
$intervalType = "$namespaceName.Interval" -as [type]
if ($null -eq $intervalType) {
    Add-Type -TypeDefinition @'
namespace EZLog.v2_3_0
{
    public enum MsgCategory { INF = 0, WAR = 1, ERR = 2 }
    public enum Interval { Daily = 0, Weekly = 1, Monthly = 2, Yearly = 3 }
}
'@ -ErrorAction Stop
}

# Provide global aliases only when the names do not already belong to another type.
# In an upgrade session the old aliases remain valid; public parameters accept strings.
$accelerators = [psobject].Assembly.GetType('System.Management.Automation.TypeAccelerators')
foreach ($name in @('MsgCategory', 'Interval')) {
    if (-not ($name -as [type])) {
        $enumType = "$namespaceName.$name" -as [type]
        if (-not $accelerators::Get.ContainsKey($name)) {
            $accelerators::Add($name, $enumType)
        }
    }
}

Add-Type -TypeDefinition @'
using System;
using System.Globalization;
using System.Management.Automation;

public sealed class EZLogCategoryTransformation : ArgumentTransformationAttribute
{
    private static readonly string[] Names = { "INF", "WAR", "ERR" };
    public override object Transform(EngineIntrinsics engineIntrinsics, object inputData)
    {
        if (inputData == null) return null;
        string text = inputData.ToString();
        int numeric;
        if (int.TryParse(text, NumberStyles.Integer, CultureInfo.InvariantCulture, out numeric)
            && numeric >= 0 && numeric < Names.Length) return Names[numeric];
        if (inputData is Enum)
        {
            text = Enum.GetName(inputData.GetType(), inputData) ?? text;
            return text.ToUpperInvariant();
        }
        return text.ToUpperInvariant();
    }
}

public sealed class EZLogIntervalTransformation : ArgumentTransformationAttribute
{
    private static readonly string[] Names = { "Daily", "Weekly", "Monthly", "Yearly" };
    public override object Transform(EngineIntrinsics engineIntrinsics, object inputData)
    {
        if (inputData == null) return null;
        string text = inputData.ToString();
        int numeric;
        if (int.TryParse(text, NumberStyles.Integer, CultureInfo.InvariantCulture, out numeric))
        {
            // Legacy values: Daily=0, Monthly=2, Yearly=3; Weekly=1 was added in 2.3.0.
            if (numeric >= 0 && numeric < Names.Length) return Names[numeric];
        }
        if (inputData is Enum)
        {
            // Prefer the member name: legacy Monthly=2 and Yearly=3 must not be
            // reinterpreted using the new Weekly=1 numbering.
            text = Enum.GetName(inputData.GetType(), inputData) ?? text;
            return CultureInfo.InvariantCulture.TextInfo.ToTitleCase(text.ToLowerInvariant());
        }
        return CultureInfo.InvariantCulture.TextInfo.ToTitleCase(text.ToLowerInvariant());
    }
}
'@ -ErrorAction Stop

$script:EZLogCategories = @('INF', 'WAR', 'ERR')
$script:EZLogIntervals = @('Daily', 'Weekly', 'Monthly', 'Yearly')
$script:EZLogSeparator = '+' + ('-' * 88) + '+'
$script:EZLogIsWindows = -not (
    (Get-Variable -Name IsLinux -ValueOnly -ErrorAction SilentlyContinue) -or
    (Get-Variable -Name IsMacOS -ValueOnly -ErrorAction SilentlyContinue)
)

function Test-EZLogSeparator {
    param([AllowNull()][string]$Line)

    return $Line -match '^\+-+\+$'
}

function Write-EZLogError {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Message,

        [Parameter(Mandatory)]
        [System.Management.Automation.ErrorCategory]$Category,

        [Parameter(Mandatory)]
        [System.Management.Automation.PSCmdlet]$Cmdlet,

        [string]$TargetObject,

        [System.Exception]$Exception
    )

    # ThrowTerminatingError is intentionally avoided: logging failures must not terminate
    # the caller unexpectedly. Write-Error honours the caller's ErrorAction preference.
    if ($null -ne $Exception) {
        $errorRecord = [System.Management.Automation.ErrorRecord]::new(
            $Exception,
            'EZLog.Error',
            $Category,
            $TargetObject
        )
        $Cmdlet.WriteError($errorRecord)
    }
    else {
        $Cmdlet.WriteError([System.Management.Automation.ErrorRecord]::new(
            [System.InvalidOperationException]::new($Message),
            'EZLog.Error',
            $Category,
            $TargetObject
        ))
    }
}

function Get-EZLogPlatformInfo {
    [CmdletBinding()]
    [OutputType([hashtable])]
    param()

    if (-not $script:EZLogIsWindows) {
        return @{
            CurrentUser     = $env:USER
            CurrentComputer = (& uname -n 2>$null).Trim()
            OSName          = (& uname -s 2>$null).Trim()
            OSArchitecture  = (& uname -m 2>$null).Trim()
            Terminator      = "`n"
        }
    }

    $osName = $env:OS
    $osArchitecture = $env:PROCESSOR_ARCHITECTURE
    try {
        $wmiInfo = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
        if ($wmiInfo.Caption) { $osName = $wmiInfo.Caption }
        if ($wmiInfo.OSArchitecture) { $osArchitecture = $wmiInfo.OSArchitecture }
    }
    catch {
        # Get-CimInstance does not normally require elevation, but constrained WinRM
        # endpoints can deny it. Environment variables provide a safe fallback.
    }

    $domain = $env:USERDOMAIN
    $user = $env:USERNAME
    $currentUser = if ($domain) { "$domain\$user" } else { $user }

    return @{
        CurrentUser     = $currentUser
        CurrentComputer = $env:COMPUTERNAME
        OSName          = $osName
        OSArchitecture  = $osArchitecture
        Terminator      = "`r`n"
    }
}

function Write-EZLogToScreen {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]$Message,

        [Parameter(Mandatory)]
        [ConsoleColor]$ForegroundColor
    )

    # Write each physical line separately. Some PowerShell hosts/terminals treat
    # embedded CR or LF differently and can overwrite header/footer metadata.
    $screenLines = [regex]::Split($Message, '\r\n|\n|\r')
    for ($index = 0; $index -lt $screenLines.Count; $index++) {
        $isFinalEmptyLine = $index -eq $screenLines.Count - 1 -and $screenLines[$index].Length -eq 0
        if ($isFinalEmptyLine) { continue }
        Write-Host $screenLines[$index] -ForegroundColor $ForegroundColor
    }
}

function Write-EZLog {
    <#
    .SYNOPSIS
        Writes an EZLog header, timestamped event, or footer.
    .DESCRIPTION
        Write-EZLog creates readable log files with contextual header information,
        timestamped INF/WAR/ERR events, and a footer containing the elapsed duration.
        Message contents are literal: braces, delimiter characters, and embedded
        newlines are preserved.

        -Header creates or replaces the target file. Events and the footer are appended.
        The footer requires a valid header timestamp. Logging errors honor -ErrorAction.
    .PARAMETER Category
        Event category: INF (information), WAR (warning), or ERR (error).
        Legacy enum objects and numeric values 0, 1, and 2 are also accepted.
    .PARAMETER Message
        Literal message to write. Embedded newlines are preserved. Alias: Msg.
    .PARAMETER Header
        Writes a header and replaces the target file, matching earlier EZLog versions.
    .PARAMETER Footer
        Appends a footer and calculates duration from the header start date.
    .PARAMETER LogFile
        Path of the target log file. The parent directory must already exist.
    .PARAMETER Delimiter
        Single-character delimiter between date, category, and message.
        The default is based on the current culture's list separator.
    .PARAMETER ToScreen
        Also displays the formatted output on the host. INF is cyan, WAR yellow,
        and ERR red.
    .EXAMPLE
        Write-EZLog -Header -LogFile 'C:\Logs\application.log'
        Write-EZLog -Category INF -Message 'Application started' -LogFile 'C:\Logs\application.log' -ToScreen
        Write-EZLog -Category WAR -Message 'Disk space is running low' -LogFile 'C:\Logs\application.log' -ToScreen
        Write-EZLog -Footer -LogFile 'C:\Logs\application.log'

        Writes events to disk and displays them on the host. INF is cyan and WAR is yellow.
    .EXAMPLE
        $PSDefaultParameterValues['Write-EZLog:LogFile'] = 'C:\Logs\application.log'
        $PSDefaultParameterValues['Write-EZLog:Delimiter'] = ';'
        Write-EZLog -Header
        Write-EZLog -Category INF -Message 'Processing started'
        Write-EZLog -Footer
        $PSDefaultParameterValues.Remove('Write-EZLog:LogFile')
        $PSDefaultParameterValues.Remove('Write-EZLog:Delimiter')

        Reuses the same path and delimiter without repeating them on every call.
        Defaults apply in the current scope; remove them when no longer needed.
    .EXAMPLE
        Write-EZLog -Header -LogFile 'C:\Logs\application.log' -Delimiter ','
        Write-EZLog 'INF' 'Application started' -LogFile 'C:\Logs\application.log' -Delimiter ','
        Write-EZLog -Category WAR -Msg 'Disk space is running low' -LogFile 'C:\Logs\application.log' -Delimiter ','
        Write-EZLog -Footer -LogFile 'C:\Logs\application.log' -Delimiter ','

        Shows positional Category/Message values and the Msg alias. A comma delimiter
        produces a log suitable for comma-oriented processing.
    .EXAMPLE
        Write-EZLog -Header -LogFile 'C:\Logs\application.log' -Delimiter "`t"
        Write-EZLog -Category INF -Message 'Column-oriented event' -LogFile 'C:\Logs\application.log' -Delimiter "`t"
        Write-EZLog -Footer -LogFile 'C:\Logs\application.log' -Delimiter "`t"

        Uses a tab delimiter for logs consumed by tools that expect tab-separated fields.
        Use the same delimiter for the header, every event, and the footer.
    .EXAMPLE
        Write-EZLog -Category INF -Message 'Literal values: {0}, {1}, and {name}' -LogFile 'C:\Logs\application.log' -Delimiter ';'
        Write-EZLog -Category WAR -Message ' left; middle; right ' -LogFile 'C:\Logs\application.log' -Delimiter ';'

        Preserves format braces, delimiter characters, and leading/trailing spaces
        literally instead of interpreting them as PowerShell format expressions.
    .EXAMPLE
        $details = "First line`nSecond line`nThird line"
        Write-EZLog -Category INF -Message $details -LogFile 'C:\Logs\application.log'

        Writes a multiline message. ConvertFrom-EZLog keeps its physical lines together
        as one event instead of treating each continuation line as a new event.
    .EXAMPLE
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

        Ensures that a footer is written when the operation succeeds or fails.
    .EXAMPLE
        Set-Content -LiteralPath 'C:\Logs\invalid.log' -Value 'not an EZLog header'
        Write-EZLog -Footer -LogFile 'C:\Logs\invalid.log' -ErrorAction Continue
        Write-EZLog -Category INF -Message 'Caller continues after logging error' -LogFile 'C:\Logs\application.log'

        Demonstrates non-terminating logging errors. With -ErrorAction Stop, the footer
        failure becomes terminating and can be handled by the caller's try/catch.
    .EXAMPLE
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

        Wraps EZLog in a reusable function with a constrained category and mandatory
        message. This centralizes delimiter and error-handling policy for a script.
    .EXAMPLE
        $LogFile = 'C:\Logs\shared-task.log'
        Write-EZLog -Header -LogFile $LogFile -Delimiter ';'
        try {
            Write-TaskEvent -LogFile $LogFile -Message 'First step completed'
            Write-TaskEvent -LogFile $LogFile -Category WAR -Message 'Second step needs attention'
        }
        finally {
            Write-EZLog -Footer -LogFile $LogFile -Delimiter ';'
        }

        Lets several functions append to one log while the main script owns exactly one
        header and footer. For independent logs, give each component a different LogFile.
    .INPUTS
        None.
    .OUTPUTS
        None.
    .NOTES
        Create the parent directory before writing. Write operations are sequential;
        concurrent writers to the same file require external synchronization.
    .LINK
        https://github.com/apetitjean/EZLog
    #>
    [CmdletBinding(DefaultParameterSetName = 'set2', SupportsShouldProcess = $false)]
    param(
        [Parameter(Mandatory, ParameterSetName = 'set2', Position = 0)]
        [EZLogCategoryTransformation()]
        [ValidateSet('INF', 'WAR', 'ERR')]
        [string]$Category,

        [Parameter(Mandatory, ParameterSetName = 'set2', Position = 1)]
        [Alias('Msg')]
        [AllowEmptyString()]
        [string]$Message,

        [Parameter(Mandatory, ParameterSetName = 'set1')]
        [switch]$Header,

        [Parameter(Mandatory, ParameterSetName = 'set3')]
        [switch]$Footer,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$LogFile,

        [Parameter()]
        [char]$Delimiter = $(if ((Get-Culture).TextInfo.ListSeparator -eq ' ') { ',' } else { (Get-Culture).TextInfo.ListSeparator }),

        [Parameter()]
        [switch]$ToScreen
    )

    $color = 'Cyan'
    $terminator = if ($script:EZLogIsWindows) { "`r`n" } else { "`n" }
    $platform = Get-EZLogPlatformInfo
    $startDateText = Get-Date -UFormat '%Y-%m-%d %H:%M:%S'
    $outputMessage = $null

    switch ($PSCmdlet.ParameterSetName) {
        'set1' {
            $lines = @(
                $script:EZLogSeparator
                "Script fullname          : $($MyInvocation.ScriptName)"
                "When generated           : $startDateText"
                "Current user             : $($platform.CurrentUser)"
                "Current computer         : $($platform.CurrentComputer)"
                "Operating System         : $($platform.OSName)"
                "OS Architecture          : $($platform.OSArchitecture)"
                $script:EZLogSeparator
                ''
            )
            $outputMessage = ($lines -join $terminator) + $terminator

            try {
                # Set-Content replaces an existing file, matching the historical -Header contract.
                Set-Content -LiteralPath $LogFile -Value $outputMessage -NoNewline -ErrorAction Stop
            }
            catch {
                Write-EZLogError -Cmdlet $PSCmdlet -Category WriteError -TargetObject $LogFile `
                    -Message "Failed to write log header to '$LogFile'." -Exception $_.Exception
                return
            }
        }

        'set2' {
            $date = Get-Date -UFormat '%Y-%m-%d %H:%M:%S'
            $color = switch ($Category) {
                'INF' { 'Cyan'; break }
                'WAR' { 'Yellow'; break }
                'ERR' { 'Red'; break }
            }

            # Concatenation is deliberate: -f would interpret braces in user messages.
            $outputMessage = $date + $Delimiter + ' ' + $Category + $Delimiter + ' ' + $Message + $terminator
            try {
                Add-Content -LiteralPath $LogFile -Value $outputMessage -NoNewline -ErrorAction Stop
            }
            catch {
                Write-EZLogError -Cmdlet $PSCmdlet -Category WriteError -TargetObject $LogFile `
                    -Message "Failed to write log entry to '$LogFile'." -Exception $_.Exception
                return
            }
        }

        'set3' {
            try {
                $headerLines = @(Get-Content -LiteralPath $LogFile -TotalCount 3 -ErrorAction Stop)
            }
            catch {
                Write-EZLogError -Cmdlet $PSCmdlet -Category ReadError -TargetObject $LogFile `
                    -Message "Cannot read log file '$LogFile' to generate footer." -Exception $_.Exception
                return
            }

            if ($headerLines.Count -lt 3 -or $headerLines[2] -notmatch '^When generated\s*:\s*(?<date>\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2})$') {
                Write-EZLogError -Cmdlet $PSCmdlet -Category InvalidData -TargetObject $LogFile `
                    -Message "Cannot find a valid start date in the header of '$LogFile'. The footer cannot be generated."
                return
            }

            try {
                $startDate = [datetime]::ParseExact(
                    $Matches['date'],
                    'yyyy-MM-dd HH:mm:ss',
                    [Globalization.CultureInfo]::InvariantCulture
                )
            }
            catch {
                Write-EZLogError -Cmdlet $PSCmdlet -Category InvalidData -TargetObject $LogFile `
                    -Message "Invalid start date in the header of '$LogFile'." -Exception $_.Exception
                return
            }

            $endDate = Get-Date
            $timeSpan = New-TimeSpan -Start $startDate -End $endDate
            $lines = @(
                ''
                $script:EZLogSeparator
                "End time                 : $(Get-Date $endDate -UFormat '%Y-%m-%d %H:%M:%S')"
                "Total duration (seconds) : $([int]$timeSpan.TotalSeconds)"
                "Total duration (minutes) : $([math]::Round($timeSpan.TotalMinutes, 2))"
                $script:EZLogSeparator
            )
            $outputMessage = ($lines -join $terminator) + $terminator

            try {
                Add-Content -LiteralPath $LogFile -Value $outputMessage -NoNewline -ErrorAction Stop
            }
            catch {
                Write-EZLogError -Cmdlet $PSCmdlet -Category WriteError -TargetObject $LogFile `
                    -Message "Failed to write footer to '$LogFile'." -Exception $_.Exception
                return
            }
        }
    }

    if ($ToScreen) {
        Write-EZLogToScreen -Message $outputMessage -ForegroundColor $color
    }
}

function Get-Log {
    <#
    .SYNOPSIS
        Returns the event lines between an EZLog header and footer.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter(Mandatory)]
        [Alias('File')]
        [string]$Path
    )

    try {
        $content = @(Get-Content -LiteralPath $Path -ErrorAction Stop)
    }
    catch {
        Write-EZLogError -Cmdlet $PSCmdlet -Category ReadError -TargetObject $Path `
            -Message "Cannot read log file '$Path'." -Exception $_.Exception
        return
    }
    $separatorPositions = @(
        for ($index = 0; $index -lt $content.Length; $index++) {
            if (Test-EZLogSeparator -Line $content[$index]) { $index }
        }
    )

    if ($separatorPositions.Count -lt 3) {
        Write-EZLogError -Cmdlet $PSCmdlet -Category InvalidData -TargetObject $Path `
            -Message "File '$Path' does not contain a valid EZLog format (expected at least 3 separators, found $($separatorPositions.Count))."
        return
    }

    $start = $separatorPositions[1] + 1
    $end = $separatorPositions[2] - 1
    if ($end -lt $start) {
        return ,@()
    }

    # Unary comma prevents PowerShell from unrolling the returned array.
    return ,@($content[$start..$end])
}

function ConvertFrom-EZLog {
    <#
    .SYNOPSIS
        Converts an EZLog file into header, event, and footer objects.
    .DESCRIPTION
        ConvertFrom-EZLog returns one hashtable per input file with Header, Events,
        and Footer entries. It is useful for filtering errors, summarizing directories,
        calculating durations, and exporting logs to JSON or CSV.

        Message delimiters and embedded newlines are preserved. Only timestamped
        entries at the beginning of a physical line start new events. Malformed files
        produce an error instead of a partial result.
    .PARAMETER FilePath
        Path to one EZLog file. Accepts string paths through the pipeline.
        Alias: Path. When processing FileInfo objects, pass their FullName property.
    .EXAMPLE
        $log = ConvertFrom-EZLog -FilePath 'C:\Logs\application.log'
        $log.Header
        $log.Events | Format-Table Date, Category, Message -AutoSize
        $log.Footer.Duration

        Displays the header, all events, and the total duration of one log.
    .EXAMPLE
        $log = ConvertFrom-EZLog -FilePath 'C:\Logs\application.log'
        $log.Events | Where-Object Category -eq 'ERR' |
            Select-Object Date, Message | Format-Table -AutoSize

        Lists only error events. Use WAR instead of ERR for warnings.
    .EXAMPLE
        $log = ConvertFrom-EZLog -FilePath 'C:\Logs\application.log'
        $log.Events | Where-Object Category -in 'WAR', 'ERR' |
            Sort-Object Date | Format-Table Date, Category, Message -AutoSize

        Combines warnings and errors in chronological order for incident review.
    .EXAMPLE
        $log = ConvertFrom-EZLog -FilePath 'C:\Logs\application.log'
        $log.Events | Where-Object Message -Like '*timeout*' |
            Select-Object Date, Category, Message

        Searches message text without parsing the raw file with Select-String.
        Use -Match for a regular expression instead of -Like.
    .EXAMPLE
        $since = (Get-Date).AddHours(-24)
        $log = ConvertFrom-EZLog -FilePath 'C:\Logs\application.log'
        $log.Events | Where-Object { $_.Date -ge $since -and $_.Category -eq 'ERR' }

        Filters errors from the last 24 hours using the typed Event Date values.
    .EXAMPLE
        $log = ConvertFrom-EZLog -FilePath 'C:\Logs\application.log'
        $log.Events | Sort-Object Date -Descending | Select-Object -First 10

        Displays the ten most recent events. This is useful for a quick health check
        without reading the entire raw log.
    .EXAMPLE
        $log = ConvertFrom-EZLog -FilePath 'C:\Logs\application.log'
        $log.Events | Group-Object Category |
            Select-Object Name, Count | Format-Table -AutoSize

        Counts events by category. The same objects can be grouped by hour, script,
        or message after adding calculated properties.
    .EXAMPLE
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

        Produces one summary row per log. Each input file produces an independent result.
    .EXAMPLE
        Get-ChildItem 'C:\Logs' -Filter '*.log' -File |
            ForEach-Object FullName |
            ConvertFrom-EZLog |
            ForEach-Object { $_.Events } |
            Where-Object Category -eq 'ERR'

        Collects error events from every log in a directory through the pipeline.
    .EXAMPLE
        $log = ConvertFrom-EZLog -FilePath 'C:\Logs\application.log'
        $log | ConvertTo-Json -Depth 5 | Set-Content 'C:\Logs\application.json'

        Exports the complete log as JSON. Date serialization differs between
        Windows PowerShell 5.1 and PowerShell 7.
    .EXAMPLE
        $log = ConvertFrom-EZLog -FilePath 'C:\Logs\application.log'
        $log.Events | Export-Csv 'C:\Logs\application-events.csv' -NoTypeInformation

        Exports events for analysis in Excel or another reporting tool.
    .EXAMPLE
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

        Builds a compact operational report from header, footer, and event data.
    .INPUTS
        System.String. One file path per pipeline object.
    .OUTPUTS
        System.Collections.Hashtable. One hashtable per input file, containing Header,
        Events, and Footer. Event dates and valid header/footer timestamps are DateTime;
        Duration is TimeSpan.
    .NOTES
        A valid EZLog header and footer are required. Errors are non-terminating by
        default and honor -ErrorAction.
    .LINK
        https://github.com/apetitjean/EZLog
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory, ValueFromPipeline, Position = 0)]
        [Alias('Path')]
        [ValidateNotNullOrEmpty()]
        [string]$FilePath
    )

    process {
        $rawText = [IO.File]::ReadAllText((Resolve-Path -LiteralPath $FilePath).ProviderPath)
        $newline = if ($rawText.Contains("`r`n")) { "`r`n" } elseif ($rawText.Contains("`n")) { "`n" } elseif ($rawText.Contains("`r")) { "`r" } else { [Environment]::NewLine }
        $result = @{
            Header = @{
                ScriptFullname  = ''
                WhenGenerated   = ''
                CurrentUser     = ''
                CurrentComputer = ''
                OperatingSystem = ''
                OSArchitecture  = ''
            }
            Events = @()
            Footer = @{
                EndTime  = ''
                Duration = ''
            }
        }

        try {
            $content = @(Get-Content -LiteralPath $FilePath -ErrorAction Stop)
        }
        catch {
            Write-EZLogError -Cmdlet $PSCmdlet -Category ReadError -TargetObject $FilePath `
                -Message "Cannot read log file '$FilePath'." -Exception $_.Exception
            return
        }

        if ($content.Length -lt 9) {
            Write-EZLogError -Cmdlet $PSCmdlet -Category InvalidData -TargetObject $FilePath `
                -Message "File '$FilePath' is too short to be a valid EZLog file."
            return
        }

        $headerKeys = @('ScriptFullname', 'WhenGenerated', 'CurrentUser', 'CurrentComputer', 'OperatingSystem', 'OSArchitecture')
        for ($index = 0; $index -lt $headerKeys.Count; $index++) {
            $line = $content[$index + 1]
            if ($line -match '^\s*[^:]+:\s?(?<value>.*)$') {
                $value = $Matches['value']
                if ($headerKeys[$index] -eq 'WhenGenerated') {
                    try {
                        $result.Header[$headerKeys[$index]] = [datetime]::ParseExact(
                            $value,
                            'yyyy-MM-dd HH:mm:ss',
                            [Globalization.CultureInfo]::InvariantCulture
                        )
                    }
                    catch {
                        $result.Header[$headerKeys[$index]] = ''
                    }
                }
                else {
                    $result.Header[$headerKeys[$index]] = $value
                }
            }
        }

        $separatorPositions = @(
            for ($index = 0; $index -lt $content.Length; $index++) {
                if (Test-EZLogSeparator -Line $content[$index]) { $index }
            }
        )
        if ($separatorPositions.Count -lt 4) {
            Write-EZLogError -Cmdlet $PSCmdlet -Category InvalidData -TargetObject $FilePath `
                -Message "File '$FilePath' does not contain a complete EZLog header and footer."
            return
        }

        $footerSeparator = $separatorPositions[-1]
        if ($footerSeparator -lt 2) {
            Write-EZLogError -Cmdlet $PSCmdlet -Category InvalidData -TargetObject $FilePath `
                -Message "File '$FilePath' does not contain a valid footer."
            return
        }

        $footerLines = @($content[([math]::Max(0, $footerSeparator - 3))..($footerSeparator - 1)])
        foreach ($line in $footerLines) {
            if ($line -match '^End time\s*:\s*(?<value>\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2})\s*$') {
                try {
                    $result.Footer.EndTime = [datetime]::ParseExact(
                        $Matches['value'],
                        'yyyy-MM-dd HH:mm:ss',
                        [Globalization.CultureInfo]::InvariantCulture
                    )
                }
                catch {
                    $result.Footer.EndTime = ''
                }
            }
        }

        if ($result.Header.WhenGenerated -is [datetime] -and $result.Footer.EndTime -is [datetime]) {
            $result.Footer.Duration = New-TimeSpan -Start $result.Header.WhenGenerated -End $result.Footer.EndTime
        }
        else {
            $result.Footer.Duration = $null
        }

        $bodyStart = $separatorPositions[1] + 1
        $bodyEnd = $separatorPositions[-2] - 1
        $currentEvent = $null

        for ($index = $bodyStart; $index -le $bodyEnd; $index++) {
            $line = $content[$index]
            if ($line.Length -eq 0) {
                # Preserve blank lines only when another physical line follows in the body.
                # The single blank separator before the footer is not message content.
                if ($null -ne $currentEvent -and $index -lt $bodyEnd) {
                    $currentEvent.Message += $newline
                }
                continue
            }

            # Detect the delimiter on each physical event line. This also supports
            # legacy files containing entries written with different delimiters.
            if ($line.Length -le 19) {
                if ($null -ne $currentEvent) { $currentEvent.Message += $newline + $line }
                continue
            }
            $separator = $line[19].ToString()
            $escapedSeparator = [regex]::Escape($separator)
            $eventPattern = '^(?<date>\d{4}-(?:0[1-9]|1[0-2])-\d{2} \d{2}:\d{2}:\d{2})' +
                $escapedSeparator + '\s*(?<category>INF|WAR|ERR)' +
                $escapedSeparator + ' ?(?<message>.*)$'

            if ($line -match $eventPattern) {
                $parsedDate = $null
                try {
                    $parsedDate = [datetime]::ParseExact(
                        $Matches['date'],
                        'yyyy-MM-dd HH:mm:ss',
                        [Globalization.CultureInfo]::InvariantCulture
                    )
                }
                catch {
                    # Keep a null date rather than losing the complete event.
                }

                $currentEvent = [pscustomobject]@{
                    Date     = $parsedDate
                    Category = $Matches['category']
                    Message  = $Matches['message']
                }
                $result.Events += $currentEvent
            }
            elseif ($null -ne $currentEvent) {
                # Get-Content removed the newline. Restore it between physical lines.
                $currentEvent.Message += $newline + $line
            }
        }

        # Unary comma keeps an empty event collection as an array for strict-mode callers.
        $result.Events = @($result.Events)
        Write-Output $result
    }
}

function Get-FirstDayOfWeek {
    [CmdletBinding()]
    [OutputType([DayOfWeek])]
    param()

    (Get-Culture).DateTimeFormat.FirstDayOfWeek
}

function Get-FirstDayOfWeekDate {
    [CmdletBinding()]
    [OutputType([datetime])]
    param(
        [Parameter()]
        [datetime]$Date = (Get-Date)
    )

    $daysToSubtract = ([int]$Date.DayOfWeek - [int](Get-FirstDayOfWeek) + 7) % 7
    $firstDay = $Date.Date.AddDays(-$daysToSubtract)
    return [datetime]::new($firstDay.Year, $firstDay.Month, $firstDay.Day)
}

function Get-FirstDayOfMonthDate {
    [CmdletBinding()]
    [OutputType([datetime])]
    param(
        [Parameter()]
        [datetime]$Date = (Get-Date)
    )

    return [datetime]::new($Date.Year, $Date.Month, 1)
}

function Invoke-EZLogRotation {
    <#
    .SYNOPSIS
        Deletes or archives old files according to count or time retention.
    .DESCRIPTION
        Invoke-EZLogRotation keeps either the newest N files or files from the current
        Daily, Weekly, Monthly, or Yearly period. Older candidates are deleted, or
        archived to ZIP before deletion.

        Always preview a new rotation with -WhatIf. The Path parameter is a directory;
        use Filter for the file pattern. Newest retention sorts by LastWriteTime and name.
        Time retention uses the current culture to determine the start of the week.

        When ArchiveTo is used, the parent directory must already exist and every
        selected source must be verified in the ZIP before any source is deleted.
        Existing duplicate names stop the operation unless OverwriteArchive is used.
    .PARAMETER Path
        Existing directory containing files to rotate.
    .PARAMETER Filter
        File filter applied inside Path, for example *.log.
    .PARAMETER Newest
        Number of newest files to keep. Must be at least 1.
    .PARAMETER Interval
        Retention period: Daily, Weekly, Monthly, or Yearly. Files older than the
        beginning of the current period are candidates. Legacy enum objects and numeric
        values are accepted.
    .PARAMETER ArchiveTo
        ZIP file to create or update. Its parent directory must already exist.
        The destination archive is excluded from rotation candidates.
    .PARAMETER OverwriteArchive
        Replaces the destination archive with files from the current rotation instead
        of appending. Without this switch, an existing duplicate file name stops rotation.
    .EXAMPLE
        Invoke-EZLogRotation -Path 'C:\Logs' -Filter '*.log' -Newest 15 -WhatIf

        Previews which files would be removed while keeping the 15 newest logs.
        Inspect the output, then rerun without -WhatIf to perform the rotation.
    .EXAMPLE
        Invoke-EZLogRotation -Path 'C:\Logs' -Filter '*.log' -Newest 15

        Performs count-based rotation after a separate -WhatIf review. Only files beyond
        the 15 newest are removed.
    .EXAMPLE
        Invoke-EZLogRotation -Path 'C:\Logs' -Filter '*.log' -Newest 15 -Confirm

        Asks for confirmation before applying the rotation. Use -Confirm:$false in an
        unattended script only after the retention rule has been reviewed and tested.
    .EXAMPLE
        Invoke-EZLogRotation -Path 'C:\Logs' -Filter '*.log' -Interval Daily -WhatIf

        Previews removal of files older than the start of the current day.
    .EXAMPLE
        Invoke-EZLogRotation -Path 'C:\Logs' -Filter '*.log' -Interval Monthly -WhatIf

        Previews removal of files older than the first day of the current month.
    .EXAMPLE
        Invoke-EZLogRotation -Path 'C:\Logs' -Filter '*.log' -Interval Yearly -WhatIf

        Previews removal of files older than January 1 of the current year.
    .EXAMPLE
        Invoke-EZLogRotation -Path 'C:\Logs' -Filter '*.log' -Interval Weekly -WhatIf

        Previews removal of log files older than the beginning of the current week.
        The first day of the week follows the current PowerShell culture.
    .EXAMPLE
        $null = New-Item -ItemType Directory -Path 'C:\Archives' -Force
        Invoke-EZLogRotation -Path 'C:\Logs' -Filter '*.log' -Newest 15 `
            -ArchiveTo 'C:\Archives\application-logs.zip' -WhatIf

        Previews archiving and deletion. Source files are deleted only after all
        selected files have been written to the ZIP and verified.
    .EXAMPLE
        Invoke-EZLogRotation -Path 'C:\Logs' -Filter '*.log' -Interval Monthly `
            -ArchiveTo 'C:\Archives\application-logs.zip' -OverwriteArchive

        Archives files older than the current month and replaces the destination ZIP
        with this rotation's files. Use this switch carefully: previous archive content
        is not retained.
    .EXAMPLE
        $candidates = Get-ChildItem 'C:\Logs' -Filter '*.log' -File |
            Sort-Object LastWriteTime, Name -Descending |
            Select-Object -Skip 15
        $candidates | Select-Object FullName, LastWriteTime

        Independently lists the files selected by count-based retention before calling
        Invoke-EZLogRotation. This is useful when building an approval workflow.
    .EXAMPLE
        Push-Location 'C:\Logs'
        try {
            Invoke-EZLogRotation -Path . -Filter '*.log' -Newest 15 `
                -ArchiveTo 'application-logs.zip' -WhatIf
        }
        finally {
            Pop-Location
        }

        Uses a relative archive path. It is resolved against the current PowerShell
        location, and the ZIP in that directory is excluded from rotation candidates.
    .EXAMPLE
        Invoke-EZLogRotation -Path 'C:\Logs' -Filter 'application-*.log' -Newest 5 -WhatIf

        Restricts rotation to one application's files. Other .log files in the same
        directory are not candidates because they do not match the filter.
    .EXAMPLE
        Invoke-EZLogRotation -Path 'C:\Logs' -Filter '*.log' -Newest 15 `
            -ArchiveTo 'C:\Archives\application-logs.zip' -ErrorAction Stop

        Makes archive failures terminating so an automated job can catch them, alert,
        and avoid continuing as though rotation succeeded.
    .INPUTS
        None.
    .OUTPUTS
        None.
    .NOTES
        Supports -WhatIf and -Confirm. If archive creation or verification fails, that
        operation does not delete source files. A failure during the subsequent deletion
        phase can leave a partially rotated set; review errors before retrying.
    .LINK
        https://github.com/apetitjean/EZLog
    #>
    [CmdletBinding(DefaultParameterSetName = 'set1', SupportsShouldProcess, ConfirmImpact = 'Medium')]
    param(
        [Parameter(Mandatory, Position = 0)]
        [ValidateNotNullOrEmpty()]
        [string]$Path,

        [Parameter(Mandatory, Position = 1)]
        [ValidateNotNullOrEmpty()]
        [string]$Filter,

        [Parameter(Mandatory, ParameterSetName = 'set1')]
        [ValidateRange(1, [int]::MaxValue)]
        [int]$Newest,

        [Parameter(Mandatory, ParameterSetName = 'set2', Position = 1)]
        [EZLogIntervalTransformation()]
        [ValidateSet('Daily', 'Weekly', 'Monthly', 'Yearly')]
        [string]$Interval,

        [Parameter()]
        [ValidateScript({ $_ -like '*.zip' })]
        [string]$ArchiveTo,

        [Parameter()]
        [switch]$OverwriteArchive
    )

    $archiveFullPath = $null
    if ($ArchiveTo) {
        try {
            # Resolve PowerShell paths (including relative paths) before using .NET APIs.
            $archiveFullPath = $PSCmdlet.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ArchiveTo)
        }
        catch {
            Write-EZLogError -Cmdlet $PSCmdlet -Category InvalidArgument -TargetObject $ArchiveTo `
                -Message "Invalid archive path '$ArchiveTo'." -Exception $_.Exception
            return
        }
    }

    try {
        $resolvedPath = (Resolve-Path -LiteralPath $Path -ErrorAction Stop).ProviderPath
        $allFiles = @(
            Get-ChildItem -LiteralPath $resolvedPath -Filter $Filter -File -ErrorAction Stop |
                Where-Object {
                    if (-not $ArchiveTo) { return $true }
                    $_.FullName -ne $archiveFullPath
                }
        )
    }
    catch {
        Write-EZLogError -Cmdlet $PSCmdlet -Category ReadError -TargetObject $Path `
            -Message "Cannot enumerate files in '$Path'." -Exception $_.Exception
        return
    }

    $filesToRemove = @()
    $retentionDescription = ''

    if ($PSCmdlet.ParameterSetName -eq 'set1') {
        $filesToRemove = @(
            $allFiles |
                Sort-Object LastWriteTime, Name -Descending |
                Select-Object -Skip $Newest
        )
        $retentionDescription = "keep $Newest newest"
    }
    else {
        $now = Get-Date
        $cutoff = switch ($Interval) {
            'Daily' { $now.Date; break }
            'Weekly' { Get-FirstDayOfWeekDate -Date $now; break }
            'Monthly' { Get-FirstDayOfMonthDate -Date $now; break }
            'Yearly' { [datetime]::new($now.Year, 1, 1); break }
        }

        # Safety invariant: a retention cutoff must never be in the future.
        if ($cutoff -gt $now) {
            Write-EZLogError -Cmdlet $PSCmdlet -Category InvalidOperation -TargetObject $Path `
                -Message "Rotation aborted: calculated retention cutoff '$cutoff' is later than '$now'."
            return
        }

        $filesToRemove = @($allFiles | Where-Object { $_.LastWriteTime -lt $cutoff })
        $retentionDescription = "keep files since $cutoff ($Interval)"
    }

    if ($filesToRemove.Count -eq 0) {
        Write-Verbose 'No files to remove.'
        return
    }

    $operation = "Remove $($filesToRemove.Count) file(s); $retentionDescription"
    if (-not $PSCmdlet.ShouldProcess("$resolvedPath ($Filter)", $operation)) {
        return
    }

    if ($ArchiveTo) {
        try {
            $archiveDirectory = Split-Path -Parent $archiveFullPath
            if ($archiveDirectory -and -not (Test-Path -LiteralPath $archiveDirectory -PathType Container)) {
                throw "Archive directory '$archiveDirectory' does not exist. Create it before rotating; no source files were deleted."
            }

            # Compress-Archive -Update cannot reliably add a second distinct file with
            # the same name. Fail closed instead of deleting a file absent from the zip.
            if (Test-Path -LiteralPath $archiveFullPath -PathType Leaf) {
                Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction Stop
                $archive = [IO.Compression.ZipFile]::OpenRead($archiveFullPath)
                try {
                    $existingNames = @($archive.Entries | ForEach-Object { $_.FullName })
                }
                finally {
                    $archive.Dispose()
                }
                $duplicateNames = @(
                    $filesToRemove | Where-Object { $_.Name -in $existingNames } | ForEach-Object { $_.Name }
                )
                if ($duplicateNames.Count -gt 0 -and -not $OverwriteArchive) {
                    throw "Archive already contains: $($duplicateNames -join ', '). Use -OverwriteArchive or another archive path."
                }
            }

            if ($OverwriteArchive) {
                # Preserve the historical meaning: replace the archive with this rotation's files.
                $filesToRemove | Compress-Archive -DestinationPath $archiveFullPath -CompressionLevel Optimal -Force -ErrorAction Stop
            }
            elseif (Test-Path -LiteralPath $archiveFullPath -PathType Leaf) {
                Add-Type -AssemblyName System.IO.Compression -ErrorAction Stop
                Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction Stop
                $archive = [IO.Compression.ZipFile]::Open($archiveFullPath, [IO.Compression.ZipArchiveMode]::Update)
                try {
                    foreach ($file in $filesToRemove) {
                        $null = [IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
                            $archive,
                            $file.FullName,
                            $file.Name,
                            [IO.Compression.CompressionLevel]::Optimal
                        )
                    }
                }
                finally {
                    $archive.Dispose()
                }
            }
            else {
                $filesToRemove | Compress-Archive -DestinationPath $archiveFullPath -CompressionLevel Optimal -ErrorAction Stop
            }

            # Verify that every source name is present before any destructive operation.
            Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction Stop
            $archive = [IO.Compression.ZipFile]::OpenRead($archiveFullPath)
            try {
                $archivedNames = @($archive.Entries | ForEach-Object { $_.FullName })
            }
            finally {
                $archive.Dispose()
            }
            $missing = @($filesToRemove | Where-Object { $_.Name -notin $archivedNames } | ForEach-Object { $_.Name })
            if ($missing.Count -gt 0) {
                throw "Archive verification failed; missing: $($missing -join ', '). Source files were not deleted."
            }
        }
        catch {
            Write-EZLogError -Cmdlet $PSCmdlet -Category WriteError -TargetObject $ArchiveTo `
                -Message 'Archive failed. No source files were deleted.' -Exception $_.Exception
            return
        }
    }

    foreach ($file in $filesToRemove) {
        try {
            Remove-Item -LiteralPath $file.FullName -Force -ErrorAction Stop
        }
        catch {
            Write-EZLogError -Cmdlet $PSCmdlet -Category WriteError -TargetObject $file.FullName `
                -Message "Failed to remove '$($file.FullName)'." -Exception $_.Exception
            return
        }
    }
}
