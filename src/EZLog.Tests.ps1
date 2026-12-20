BeforeAll {
    $ModulePath = Join-Path $PSScriptRoot 'EZLog.psd1'
    Import-Module $ModulePath -Force

    $PowerShellExecutable = if ($env:OS -eq 'Windows_NT') {
        Join-Path $PSHOME 'powershell.exe'
    }
    else {
        Join-Path $PSHOME 'pwsh'
    }

    function Assert-NestingLog {
        param(
            [Parameter(Mandatory)][string]$Path,
            [Parameter(Mandatory)][string[]]$Messages,
            [Parameter(Mandatory)][string[]]$Categories,
            [Parameter(Mandatory)][string]$ExpectedScript
        )

        $result = ConvertFrom-EZLog -FilePath $Path
        @($result.Events).Count | Should -Be $Messages.Count
        @($result.Events.Message) -join '|' | Should -Be ($Messages -join '|')
        @($result.Events.Category) -join '|' | Should -Be ($Categories -join '|')
        $result.Header.ScriptFullname | Should -Be $ExpectedScript
        $result.Header.WhenGenerated | Should -BeOfType [datetime]
        $result.Footer.EndTime | Should -BeOfType [datetime]
        $result.Footer.Duration | Should -BeOfType [timespan]
        @(Get-Content -LiteralPath $Path | Where-Object { $_ -match '^\+-+\+$' }).Count |
            Should -Be 4
    }
}

Describe 'Write-EZLog' {
    BeforeEach {
        $script:LogFile = Join-Path $TestDrive 'test.log'
    }

    AfterEach {
        $PSDefaultParameterValues.Clear()
    }

    It 'writes and reads INF, WAR and ERR events with <Delimiter>' -ForEach @(
        @{ Delimiter = ',' }
        @{ Delimiter = ';' }
        @{ Delimiter = "`t" }
        @{ Delimiter = '#' }
        @{ Delimiter = '|' }
        @{ Delimiter = '.' }
    ) {
        Write-EZLog -Header -LogFile $LogFile -Delimiter $Delimiter
        Write-EZLog -Category INF -Message 'info' -LogFile $LogFile -Delimiter $Delimiter
        Write-EZLog -Category WAR -Message 'warning' -LogFile $LogFile -Delimiter $Delimiter
        Write-EZLog -Category ERR -Message 'error' -LogFile $LogFile -Delimiter $Delimiter
        Write-EZLog -Footer -LogFile $LogFile -Delimiter $Delimiter

        $result = ConvertFrom-EZLog -FilePath $LogFile
        @($result.Events).Count | Should -Be 3
        @($result.Events.Category) | Should -Be @('INF', 'WAR', 'ERR')
        @($result.Events.Message) | Should -Be @('info', 'warning', 'error')
        $result.Header.WhenGenerated | Should -BeOfType [datetime]
        $result.Footer.EndTime | Should -BeOfType [datetime]
        $result.Footer.Duration | Should -BeOfType [timespan]
    }

    It 'preserves format braces literally' {
        Write-EZLog -Header -LogFile $LogFile
        Write-EZLog -Category INF -Message 'value {0} and {1} and {broken' -LogFile $LogFile
        Write-EZLog -Footer -LogFile $LogFile

        $result = ConvertFrom-EZLog -FilePath $LogFile
        $result.Events[0].Message | Should -Be 'value {0} and {1} and {broken'
    }

    It 'preserves delimiter characters inside the message' {
        Write-EZLog -Header -LogFile $LogFile -Delimiter ';'
        Write-EZLog -Category INF -Message 'left;right;last' -LogFile $LogFile -Delimiter ';'
        Write-EZLog -Footer -LogFile $LogFile -Delimiter ';'

        $result = ConvertFrom-EZLog -FilePath $LogFile
        $result.Events[0].Message | Should -Be 'left;right;last'
    }

    It 'preserves multiline messages and does not parse indented lookalikes as events' {
        Write-EZLog -Header -LogFile $LogFile
        Write-EZLog -Category INF -Message "line1`n`n  2026-12-20 15:00:00, ERR, not-an-event`nline3" -LogFile $LogFile
        Add-Content -LiteralPath $LogFile -Value 'prefix 2026-12-20 15:00:00, ERR, not-at-start' -NoNewline
        Write-EZLog -Footer -LogFile $LogFile

        $result = ConvertFrom-EZLog -FilePath $LogFile
        @($result.Events).Count | Should -Be 1
        $result.Events[0].Category | Should -Be 'INF'
        $result.Events[0].Message | Should -Be "line1`n`n  2026-12-20 15:00:00, ERR, not-an-event`nline3`nprefix 2026-12-20 15:00:00, ERR, not-at-start"
    }

    It 'detects delimiters independently on each event line' {
        Write-EZLog -Header -LogFile $LogFile
        Write-EZLog -Category INF -Message 'comma' -LogFile $LogFile -Delimiter ','
        Write-EZLog -Category WAR -Message 'semi;colon' -LogFile $LogFile -Delimiter ';'
        Write-EZLog -Footer -LogFile $LogFile

        $result = ConvertFrom-EZLog -FilePath $LogFile
        @($result.Events).Count | Should -Be 2
        $result.Events[0].Message | Should -Be 'comma'
        $result.Events[1].Message | Should -Be 'semi;colon'
    }

    It 'replaces an existing file when writing a header' {
        Set-Content -LiteralPath $LogFile -Value 'OLD CONTENT'
        Write-EZLog -Header -LogFile $LogFile
        Get-Content -LiteralPath $LogFile -Raw | Should -Not -Match 'OLD CONTENT'
    }

    It 'reports an invalid footer without terminating the caller' {
        Set-Content -LiteralPath $LogFile -Value 'not an EZLog header'
        $ErrorActionPreference = 'Continue'
        { Write-EZLog -Footer -LogFile $LogFile -ErrorAction Continue } | Should -Not -Throw
        'caller still running' | Should -Be 'caller still running'
    }

    It 'does not change the caller ErrorActionPreference' {
        $ErrorActionPreference = 'Continue'
        Write-EZLog -Header -LogFile $LogFile
        $ErrorActionPreference | Should -Be 'Continue'
    }

    It 'provides at least ten nonempty and syntactically valid examples per public command' {
        $expectedExamples = @{
            'Write-EZLog' = 10
            'ConvertFrom-EZLog' = 12
            'Invoke-EZLogRotation' = 13
        }

        $tokens = $null
        $parseErrors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseFile(
            (Join-Path $PSScriptRoot 'EZLog.psm1'), [ref]$tokens, [ref]$parseErrors
        )
        $parseErrors.Count | Should -Be 0

        foreach ($command in $expectedExamples.Keys) {
            $help = Get-Help $command -Full
            $help.Synopsis | Should -Not -BeNullOrEmpty
            $help.Description.Text | Should -Not -BeNullOrEmpty
            @($help.Examples.Example).Count | Should -Be $expectedExamples[$command]
            @($help.Examples.Example).Count | Should -BeGreaterOrEqual 10
            @($help.Examples.Example | Where-Object {
                [string]::IsNullOrWhiteSpace(($_.Code + $_.Remarks))
            }).Count | Should -Be 0

            $function = $ast.FindAll({
                param($node)
                $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and
                    $node.Name -eq $command
            }, $true) | Select-Object -First 1
            $function | Should -Not -BeNullOrEmpty

            $exampleBlocks = @($function.Body.Extent.Text -split '(?m)^\s*\.EXAMPLE\s*$' |
                Select-Object -Skip 1)
            $exampleBlocks.Count | Should -Be $expectedExamples[$command]
            foreach ($block in $exampleBlocks) {
                $codeLines = @()
                foreach ($line in @($block -split '\r?\n')) {
                    if ([string]::IsNullOrWhiteSpace($line) -and $codeLines.Count -gt 0) { break }
                    if ($line -match '^\s{8}(.*)$') { $codeLines += $Matches[1] }
                }
                $code = $codeLines -join "`n"
                $code | Should -Not -BeNullOrEmpty
                $exampleErrors = $null
                $null = [System.Management.Automation.Language.Parser]::ParseInput(
                    $code, [ref]$tokens, [ref]$exampleErrors
                )
                $exampleErrors.Count | Should -Be 0 -Because $code
            }
        }
    }
    It 'writes every header and footer line separately to the host' {
        InModuleScope EZLog {
            $message = "first`rsecond`r`nthird`n`nlast`r`n"
            $script:capturedHostObjects = @()
            Mock Write-Host { $script:capturedHostObjects += ,$Object }

            Write-EZLogToScreen -Message $message -ForegroundColor Cyan

            Should -Invoke Write-Host -Times 5 -Exactly -Scope It
            Should -Invoke Write-Host -ParameterFilter { $Object -eq 'first' } -Times 1 -Exactly -Scope It
            Should -Invoke Write-Host -ParameterFilter { $Object -eq 'second' } -Times 1 -Exactly -Scope It
            Should -Invoke Write-Host -ParameterFilter { $Object -eq 'third' } -Times 1 -Exactly -Scope It
            Should -Invoke Write-Host -ParameterFilter { $Object -eq 'last' } -Times 1 -Exactly -Scope It
            Should -Invoke Write-Host -ParameterFilter { $Object -match '[\r\n]' } -Times 0 -Exactly -Scope It
            $script:capturedHostObjects.Count | Should -Be 5
            $script:capturedHostObjects[3] | Should -BeNullOrEmpty
        }
    }

    It 'displays complete header and footer metadata with ToScreen' {
        InModuleScope EZLog {
            param($Path)
            Mock Write-Host { }
            Write-EZLog -Header -LogFile $Path -ToScreen
            Write-EZLog -Footer -LogFile $Path -ToScreen

            Should -Invoke Write-Host -ParameterFilter { $Object -like 'Script fullname*' } -Times 1 -Exactly -Scope It
            Should -Invoke Write-Host -ParameterFilter { $Object -like 'When generated*' } -Times 1 -Exactly -Scope It
            Should -Invoke Write-Host -ParameterFilter { $Object -like 'Current user*' } -Times 1 -Exactly -Scope It
            Should -Invoke Write-Host -ParameterFilter { $Object -like 'Current computer*' } -Times 1 -Exactly -Scope It
            Should -Invoke Write-Host -ParameterFilter { $Object -like 'Operating System*' } -Times 1 -Exactly -Scope It
            Should -Invoke Write-Host -ParameterFilter { $Object -like 'OS Architecture*' } -Times 1 -Exactly -Scope It
            Should -Invoke Write-Host -ParameterFilter { $Object -like 'End time*' } -Times 1 -Exactly -Scope It
            Should -Invoke Write-Host -ParameterFilter { $Object -like 'Total duration (seconds)*' } -Times 1 -Exactly -Scope It
            Should -Invoke Write-Host -ParameterFilter { $Object -like 'Total duration (minutes)*' } -Times 1 -Exactly -Scope It
        } -Parameters @{ Path = $LogFile }
    }

    It 'includes the referenced ToScreen color screenshot as a valid PNG' {
        $testDirectory = [IO.Path]::GetDirectoryName([IO.Path]::GetFullPath($PSCommandPath))
        $parentDirectory = [IO.Path]::GetDirectoryName($testDirectory)
        $readmeCandidates = @(
            (Join-Path $parentDirectory 'README.md'),
            (Join-Path $testDirectory 'README.md'),
            (Join-Path $testDirectory 'EZLog/README.md')
        )
        $readmePath = $readmeCandidates | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } |
            Select-Object -First 1
        $readmePath | Should -Not -BeNullOrEmpty
        $readme = Get-Content -LiteralPath $readmePath -Raw
        $imageMatch = [regex]::Match($readme, '!\[[^]]*ToScreen[^]]*\]\((?<path>[^)]+\.png)\)')
        $imageMatch.Success | Should -BeTrue

        $readmeDirectory = [IO.Path]::GetDirectoryName([IO.Path]::GetFullPath($readmePath))
        $imagePath = [IO.Path]::GetFullPath((Join-Path $readmeDirectory $imageMatch.Groups['path'].Value))
        Test-Path -LiteralPath $imagePath -PathType Leaf | Should -BeTrue
        $bytes = [IO.File]::ReadAllBytes($imagePath)
        $bytes.Length | Should -BeGreaterThan 1000
        ([BitConverter]::ToString($bytes[0..7]).Replace('-', '')) | Should -Be '89504E470D0A1A0A'
    }
}

Describe 'ConvertFrom-EZLog pipeline' {
    It 'emits one independent result per file' {
        $files = @(
            Join-Path $TestDrive 'one.log'
            Join-Path $TestDrive 'two.log'
        )
        foreach ($file in $files) {
            Write-EZLog -Header -LogFile $file
            Write-EZLog -Category INF -Message (Split-Path -Leaf $file) -LogFile $file
            Write-EZLog -Footer -LogFile $file
        }

        $results = @($files | ConvertFrom-EZLog)
        $results.Count | Should -Be 2
        $results[0].Events[0].Message | Should -Be 'one.log'
        $results[1].Events[0].Message | Should -Be 'two.log'
        $results[0].Events.Count | Should -Be 1
        $results[1].Events.Count | Should -Be 1
    }

    It 'rejects a malformed file with a non-terminating error' {
        $file = Join-Path $TestDrive 'bad.log'
        Set-Content -LiteralPath $file -Value 'bad'
        { ConvertFrom-EZLog -FilePath $file -ErrorAction Continue } | Should -Not -Throw
    }
}

Describe 'Get-FirstDayOfWeekDate' {
    It 'returns the previous or same first day for every culture/day combination' {
        InModuleScope EZLog {
            foreach ($firstDay in [enum]::GetValues([DayOfWeek])) {
                Mock Get-FirstDayOfWeek { $firstDay }
                foreach ($dayOffset in 0..6) {
                    $date = ([datetime]'2026-12-13').AddDays($dayOffset) # Sunday
                    $result = Get-FirstDayOfWeekDate -Date $date
                    $result.DayOfWeek | Should -Be $firstDay
                    $result | Should -BeLessOrEqual $date.Date
                    ($date.Date - $result).TotalDays | Should -BeIn @(0..6)
                }
            }
        }
    }

    It 'regression: Saturday culture on Friday returns previous Saturday' {
        InModuleScope EZLog {
            Mock Get-FirstDayOfWeek { [DayOfWeek]::Saturday }
            $result = Get-FirstDayOfWeekDate -Date ([datetime]'2026-12-18')
            $result | Should -Be ([datetime]'2026-12-12')
        }
    }
}

Describe 'Invoke-EZLogRotation' {
    It 'keeps exactly the newest file when only one file must be removed' {
        $directory = Join-Path $TestDrive 'single-removal'
        $null = New-Item -ItemType Directory -Path $directory
        1..2 | ForEach-Object {
            $file = New-Item -ItemType File -Path (Join-Path $directory "file$_.log")
            $file.LastWriteTime = (Get-Date).AddMinutes($_)
        }

        Invoke-EZLogRotation -Path $directory -Filter '*.log' -Newest 1 -Confirm:$false
        $remaining = @(Get-ChildItem -LiteralPath $directory -File)
        $remaining.Count | Should -Be 1
        $remaining[0].Name | Should -Be 'file2.log'
    }

    It 'regression: Saturday weekly rotation never deletes recent files' {
        $directory = Join-Path $TestDrive 'weekly-safety'
        $null = New-Item -ItemType Directory -Path $directory
        1..3 | ForEach-Object {
            $file = New-Item -ItemType File -Path (Join-Path $directory "file$_.log")
            $file.LastWriteTime = Get-Date
        }

        InModuleScope EZLog {
            param($Path)
            Mock Get-FirstDayOfWeek { [DayOfWeek]::Saturday }
            Invoke-EZLogRotation -Path $Path -Filter '*.log' -Interval Weekly -Confirm:$false
        } -Parameters @{ Path = $directory }

        @(Get-ChildItem -LiteralPath $directory -File).Count | Should -Be 3
    }

    It 'WhatIf preserves every file' {
        $directory = Join-Path $TestDrive 'whatif'
        $null = New-Item -ItemType Directory -Path $directory
        1..3 | ForEach-Object { New-Item -ItemType File -Path (Join-Path $directory "file$_.log") }

        Invoke-EZLogRotation -Path $directory -Filter '*.log' -Newest 1 -WhatIf
        @(Get-ChildItem -LiteralPath $directory -File).Count | Should -Be 3
    }

    It 'rejects Newest zero' {
        { Invoke-EZLogRotation -Path $TestDrive -Filter '*.log' -Newest 0 -WhatIf } |
            Should -Throw -ExceptionType ([System.Management.Automation.ParameterBindingException])
    }

    It 'archives and removes old files' {
        $directory = Join-Path $TestDrive 'archive'
        $null = New-Item -ItemType Directory -Path $directory
        1..3 | ForEach-Object {
            $file = New-Item -ItemType File -Path (Join-Path $directory "file$_.log")
            $file.LastWriteTime = (Get-Date).AddMinutes($_)
            Set-Content -LiteralPath $file.FullName -Value "content$_"
        }
        $archivePath = Join-Path $TestDrive 'archive.zip'

        Invoke-EZLogRotation -Path $directory -Filter '*.log' -Newest 1 -ArchiveTo $archivePath -Confirm:$false
        @(Get-ChildItem -LiteralPath $directory -File).Count | Should -Be 1
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $archive = [IO.Compression.ZipFile]::OpenRead($archivePath)
        try { @($archive.Entries).Count | Should -Be 2 }
        finally { $archive.Dispose() }
    }

    It 'does not delete sources when the archive destination fails' {
        $directory = Join-Path $TestDrive 'archive-failure'
        $null = New-Item -ItemType Directory -Path $directory
        1..3 | ForEach-Object {
            $file = New-Item -ItemType File -Path (Join-Path $directory "file$_.log")
            $file.LastWriteTime = (Get-Date).AddMinutes($_)
        }

        Invoke-EZLogRotation -Path $directory -Filter '*.log' -Newest 1 `
            -ArchiveTo (Join-Path $directory 'missing/archive.zip') -Confirm:$false -ErrorAction Continue
        @(Get-ChildItem -LiteralPath $directory -Filter '*.log' -File).Count | Should -Be 3
    }

    It 'excludes the destination archive from rotation candidates' {
        $directory = Join-Path $TestDrive 'archive-exclusion'
        $null = New-Item -ItemType Directory -Path $directory
        1..2 | ForEach-Object { New-Item -ItemType File -Path (Join-Path $directory "file$_.log") }
        $archivePath = Join-Path $directory 'backup.zip'
        Set-Content -LiteralPath $archivePath -Value 'not yet a zip'

        { Invoke-EZLogRotation -Path $directory -Filter '*.*' -Newest 1 -ArchiveTo $archivePath -Confirm:$false -ErrorAction Continue } |
            Should -Not -Throw
        Test-Path -LiteralPath $archivePath | Should -BeTrue
    }
}

Describe 'Archive path handling' {
    It 'resolves a relative archive path against the PowerShell location' {
        $directory = Join-Path $TestDrive 'relative-archive'
        $null = New-Item -ItemType Directory -Path $directory
        1..2 | ForEach-Object {
            $file = New-Item -ItemType File -Path (Join-Path $directory "file$_.log")
            $file.LastWriteTime = (Get-Date).AddMinutes($_)
        }

        Push-Location $directory
        try {
            Invoke-EZLogRotation -Path $directory -Filter '*.log' -Newest 1 -ArchiveTo 'archive.zip' -Confirm:$false
            Test-Path -LiteralPath (Join-Path $directory 'archive.zip') | Should -BeTrue
            @(Get-ChildItem -LiteralPath $directory -Filter '*.log' -File).Count | Should -Be 1
        }
        finally { Pop-Location }
    }
}

Describe 'Backward compatibility' {
    It 'accepts legacy enum values and numeric category values' {
        $file = Join-Path $TestDrive 'typed.log'
        Write-EZLog -Header -LogFile $file
        Write-EZLog -Category ([MsgCategory]::WAR) -Message 'typed' -LogFile $file
        Write-EZLog -Category 0 -Message 'numeric zero' -LogFile $file
        Write-EZLog -Category 1 -Message 'numeric one' -LogFile $file
        Write-EZLog -Category 2 -Message 'numeric two' -LogFile $file
        Write-EZLog -Footer -LogFile $file

        $result = ConvertFrom-EZLog $file
        @($result.Events.Category) | Should -Be @('WAR', 'INF', 'WAR', 'ERR')
    }

    It 'accepts legacy typed and numeric interval values' {
        Invoke-EZLogRotation -Path $TestDrive -Filter '*.none' -Interval ([Interval]::Monthly) -WhatIf
        foreach ($value in 0..3) {
            { Invoke-EZLogRotation -Path $TestDrive -Filter '*.none' -Interval $value -WhatIf } |
                Should -Not -Throw
        }
    }

    It 'uses legacy enum member names instead of renumbering them' {
        $transformation = [EZLogIntervalTransformation]::new()
        $legacyType = [EZLog.v2_3_0.Interval]
        $monthly = [Enum]::Parse($legacyType, 'Monthly')
        $yearly = [Enum]::Parse($legacyType, 'Yearly')
        $transformation.Transform($null, $monthly) | Should -Be 'Monthly'
        $transformation.Transform($null, $yearly) | Should -Be 'Yearly'
        $transformation.Transform($null, 2) | Should -Be 'Monthly'
        $transformation.Transform($null, 3) | Should -Be 'Yearly'
    }

    It 'honours ErrorAction Stop and Continue for logging errors' {
        $file = Join-Path $TestDrive 'bad-footer.log'
        Set-Content -LiteralPath $file -Value 'bad'
        { Write-EZLog -Footer -LogFile $file -ErrorAction Stop } | Should -Throw
        { Write-EZLog -Footer -LogFile $file -ErrorAction Continue } | Should -Not -Throw
    }

    It 'reads legacy LF, CRLF and CR files without losing message content' {
        foreach ($newline in @("`n", "`r`n", "`r")) {
            $file = Join-Path $TestDrive ("legacy-" + [guid]::NewGuid().ToString('N') + '.log')
            $separator = '+' + ('-' * 88) + '+'
            $lines = @(
                $separator
                'Script fullname          : C:\Temp\script.ps1'
                'When generated           : 2026-12-20 15:00:00'
                'Current user             : DOMAIN\user'
                'Current computer         : HOST'
                'Operating System         : Microsoft Windows 10: Enterprise'
                'OS Architecture          : 64-bit'
                $separator
                ''
                '2026-12-20 15:00:01; INF; first'
                '2026-12-20 15:00:02; WAR; left;right'
                'continued'
                $separator
                'End time                 : 2026-12-20 15:01:00'
                'Total duration (seconds) : 59'
                'Total duration (minutes) : 0.98'
                $separator
            )
            [IO.File]::WriteAllText($file, ($lines -join $newline), [Text.UTF8Encoding]::new($false))

            $result = ConvertFrom-EZLog $file
            @($result.Events).Count | Should -Be 2
            $result.Events[1].Message | Should -Be ("left;right" + $newline + 'continued')
            $result.Header.OperatingSystem | Should -Be 'Microsoft Windows 10: Enterprise'
        }
    }
}

Describe 'Nested EZLog scenarios' {
    It 'keeps parent and child script logs independent' {
        $directory = Join-Path $TestDrive 'script-nesting'
        $null = New-Item -ItemType Directory -Path $directory
        $parent = Join-Path $directory 'parent.ps1'
        $child = Join-Path $directory 'child.ps1'
        $parentLog = Join-Path $directory 'parent.log'
        $childLog = Join-Path $directory 'child.log'

        @'
param([string]$ModulePath, [string]$ChildScript, [string]$LogDirectory)
$ErrorActionPreference = 'Stop'
Import-Module $ModulePath -Force
$parentLog = Join-Path $LogDirectory 'parent.log'
$childLog = Join-Path $LogDirectory 'child.log'
Write-EZLog -Header -LogFile $parentLog -Delimiter ';'
Write-EZLog -Category INF -Message 'parent-before' -LogFile $parentLog -Delimiter ';'
& $ChildScript -ModulePath $ModulePath -LogFile $childLog
Write-EZLog -Category INF -Message 'parent-after' -LogFile $parentLog -Delimiter ';'
Write-EZLog -Footer -LogFile $parentLog -Delimiter ';'
'@ | Set-Content -LiteralPath $parent

        @'
param([string]$ModulePath, [string]$LogFile)
$ErrorActionPreference = 'Stop'
Import-Module $ModulePath -Force
Write-EZLog -Header -LogFile $LogFile -Delimiter ';'
Write-EZLog -Category WAR -Message 'child-event' -LogFile $LogFile -Delimiter ';'
Write-EZLog -Footer -LogFile $LogFile -Delimiter ';'
'@ | Set-Content -LiteralPath $child

        $output = & $PowerShellExecutable -NoLogo -NoProfile -File $parent `
            -ModulePath $ModulePath -ChildScript $child -LogDirectory $directory 2>&1
        $LASTEXITCODE | Should -Be 0 -Because ($output | Out-String)

        Assert-NestingLog -Path $parentLog -Messages @('parent-before', 'parent-after') `
            -Categories @('INF', 'INF') -ExpectedScript $parent
        Assert-NestingLog -Path $childLog -Messages @('child-event') `
            -Categories @('WAR') -ExpectedScript $child
    }

    It 'keeps caller and external function logs independent' {
        $directory = Join-Path $TestDrive 'function-nesting'
        $null = New-Item -ItemType Directory -Path $directory
        $caller = Join-Path $directory 'caller.ps1'
        $functionFile = Join-Path $directory 'ExternalLogger.ps1'
        $callerLog = Join-Path $directory 'caller.log'
        $functionLog = Join-Path $directory 'function.log'

        @'
param([string]$ModulePath, [string]$FunctionPath, [string]$LogDirectory)
$ErrorActionPreference = 'Stop'
Import-Module $ModulePath -Force
. $FunctionPath
$callerLog = Join-Path $LogDirectory 'caller.log'
$functionLog = Join-Path $LogDirectory 'function.log'
Write-EZLog -Header -LogFile $callerLog -Delimiter ';'
Write-EZLog -Category INF -Message 'caller-before' -LogFile $callerLog -Delimiter ';'
Invoke-ExternalLogger -LogFile $functionLog
Write-EZLog -Category INF -Message 'caller-after' -LogFile $callerLog -Delimiter ';'
Write-EZLog -Footer -LogFile $callerLog -Delimiter ';'
'@ | Set-Content -LiteralPath $caller

        @'
function Invoke-ExternalLogger {
    param([string]$LogFile)
    $ErrorActionPreference = 'Stop'
    Write-EZLog -Header -LogFile $LogFile -Delimiter ';'
    Write-EZLog -Category WAR -Message 'function-event' -LogFile $LogFile -Delimiter ';'
    Write-EZLog -Footer -LogFile $LogFile -Delimiter ';'
}
'@ | Set-Content -LiteralPath $functionFile

        $output = & $PowerShellExecutable -NoLogo -NoProfile -File $caller `
            -ModulePath $ModulePath -FunctionPath $functionFile -LogDirectory $directory 2>&1
        $LASTEXITCODE | Should -Be 0 -Because ($output | Out-String)

        Assert-NestingLog -Path $callerLog -Messages @('caller-before', 'caller-after') `
            -Categories @('INF', 'INF') -ExpectedScript $caller
        Assert-NestingLog -Path $functionLog -Messages @('function-event') `
            -Categories @('WAR') -ExpectedScript $functionFile
    }

    It 'appends multiple functions to one shared log in call order' {
        $directory = Join-Path $TestDrive 'shared-log'
        $null = New-Item -ItemType Directory -Path $directory
        $main = Join-Path $directory 'shared.ps1'
        $functionA = Join-Path $directory 'FunctionA.ps1'
        $functionB = Join-Path $directory 'FunctionB.ps1'
        $sharedLog = Join-Path $directory 'shared.log'

        @'
param([string]$ModulePath, [string]$FunctionAPath, [string]$FunctionBPath, [string]$LogFile)
$ErrorActionPreference = 'Stop'
Import-Module $ModulePath -Force
. $FunctionAPath
. $FunctionBPath
Write-EZLog -Header -LogFile $LogFile -Delimiter ';'
Write-EZLog -Category INF -Message 'main-start' -LogFile $LogFile -Delimiter ';'
Invoke-SharedFunctionA -LogFile $LogFile
Invoke-SharedFunctionB -LogFile $LogFile
Write-EZLog -Category INF -Message 'main-end' -LogFile $LogFile -Delimiter ';'
Write-EZLog -Footer -LogFile $LogFile -Delimiter ';'
'@ | Set-Content -LiteralPath $main

        @'
function Invoke-SharedFunctionA {
    param([string]$LogFile)
    Write-EZLog -Category INF -Message 'function-a-1' -LogFile $LogFile -Delimiter ';'
    Write-EZLog -Category WAR -Message 'function-a-2' -LogFile $LogFile -Delimiter ';'
}
'@ | Set-Content -LiteralPath $functionA

        @'
function Invoke-SharedFunctionB {
    param([string]$LogFile)
    Write-EZLog -Category ERR -Message 'function-b-1' -LogFile $LogFile -Delimiter ';'
}
'@ | Set-Content -LiteralPath $functionB

        $output = & $PowerShellExecutable -NoLogo -NoProfile -File $main `
            -ModulePath $ModulePath -FunctionAPath $functionA -FunctionBPath $functionB `
            -LogFile $sharedLog 2>&1
        $LASTEXITCODE | Should -Be 0 -Because ($output | Out-String)

        Assert-NestingLog -Path $sharedLog `
            -Messages @('main-start', 'function-a-1', 'function-a-2', 'function-b-1', 'main-end') `
            -Categories @('INF', 'INF', 'WAR', 'ERR', 'INF') -ExpectedScript $main
    }
}
