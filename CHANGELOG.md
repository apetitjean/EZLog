# Changelog

## [2.3.0] — 2026-12-20

Next minor release after PowerShell Gallery 2.2.12. This version adds `Weekly` retention and includes the execution-reviewed fixes below.

Nested-call integration coverage is included directly in EZLog.Tests.ps1: parent/child scripts, external functions with independent logs, and multiple functions sharing one log. Running the main test file or discovering the test directory executes all 37 tests exactly once.

### Fixed

- Weekly retention now uses modular day arithmetic. A culture whose week starts on Saturday can no longer produce a future cutoff and delete recent files.
- Rotation normalizes the removal collection to an array. Removing exactly one file no longer fails under `Set-StrictMode -Version 2`.
- User messages are concatenated literally. Braces such as `{0}`, `{1}` or `{broken` are no longer interpreted as format placeholders.
- `ConvertFrom-EZLog` emits one independent hashtable per input file instead of merging pipeline inputs.
- Event parsing is anchored to the beginning of the line and detects the delimiter on each event line.
- Delimiter characters inside messages are preserved by capturing the complete remainder of the event line.
- Multiline messages retain the source file's `LF`, `CRLF` or legacy `CR` newline sequence.
- Header values containing colons are parsed without truncation.
- Legacy logs with different separator lengths and old Unix `CR` line endings remain readable.
- Module import no longer changes the caller's `$ErrorActionPreference`.
- Logging errors honor `-ErrorAction Stop`, `Continue` and `SilentlyContinue`; an invalid footer no longer terminates a caller using `Continue`.
- Public category and interval parameters accept names, legacy enum objects and legacy numeric values without depending on an old process-wide CLR enum.
- Existing global `MsgCategory` and `Interval` aliases are not removed or replaced during an in-process upgrade.
- Missing input files and malformed logs produce catchable, non-terminating errors by default.
- Comment-based help now provides 35 practical examples: 10 for Write-EZLog, 12 for ConvertFrom-EZLog, and 13 for Invoke-EZLogRotation.
- README and command documentation were modernized with current dates, an example-library index, runnable workflows, parsing, rotation, archiving, and nested-call guidance.
- README includes the maintainer-supplied authentic macOS terminal screenshot of Write-EZLog -ToScreen, including the complete header, the three example messages, and footer. No color legend or other content was added to the image.
- Help regression coverage requires at least ten examples per command and validates every example block with the PowerShell parser.

### Rotation safety

- `-WhatIf` and `-Confirm` are supported.
- The destination archive is excluded from rotation candidates.
- The archive's parent directory must already exist. EZLog no longer creates it implicitly and then deletes sources after a previously failing destination becomes valid.
- Every selected source file must be present in the archive before any source is deleted.
- Appending a second distinct file to an existing ZIP is supported.
- A duplicate source name in an existing archive fails closed unless `-OverwriteArchive` is explicitly supplied; the source is not deleted.
- `-OverwriteArchive` retains its historical meaning: replace the archive with the current rotation's files.

### Compatibility notes

- Public parameter types are strings with transformation and validation. Existing calls using `MsgCategory`, `Interval`, their names, or numeric values continue to work.
- In a session where EZLog 2.2.x has already loaded the global `Interval` type, that old type cannot gain `Weekly` in-process. Commands nevertheless accept `-Interval Weekly`; direct expressions such as `[Interval]::Weekly` require a fresh session.
- `-Header` intentionally replaces an existing file, matching the historical behavior.
- `ConvertFrom-EZLog` now emits one object per file. Code that accidentally relied on merged pipeline results must be updated.
- Archive parent directories are no longer created implicitly. Create the destination directory before rotation.

### Validation

- Pester 6.3.0: 37 tests passed, 0 failed, including relative archive paths, legacy enum renumbering, three nested-call integration scenarios and ToScreen header/footer regressions.
- Additional execution checks covered all four retention intervals, in-process upgrade from 2.2.12, typed and numeric parameters, archive append, corrupt archives, duplicate-name protection, overwrite behavior and comment help.
- Automated tests ran on PowerShell 7.4.6/Linux. The maintainer separately validated the ToScreen demo on macOS; Windows PowerShell 5.1 and Windows/WMI remain unexecuted.

### ToScreen fix

- `Write-EZLog -ToScreen` now writes each physical line separately so terminal hosts cannot overwrite header/footer metadata through embedded carriage returns.
- Added regression coverage for CR, LF, and CRLF input and for every header/footer metadata line.
- Added `Show-EZLogDemo.ps1`, which imports an explicit manifest, verifies that EZLog 2.3.0 is loaded, and uses the .NET temporary directory with `-LogDirectory` override instead of relying on `$env:TEMP`.
- EZLog 2.2.12 emits CR-only separators on Unix, which can overwrite terminal lines; importing `EZLog` by name can select that PSGallery version instead of the intended local package. The corrected demo was subsequently validated on macOS by the maintainer.
- README now uses the maintainer-supplied macOS capture rather than the earlier Linux xterm/X11 illustration.

## [2.2.12] — 2025-07-11

Previous PowerShell Gallery release.
