# Changelog

## 1.0.0

### Changed
- Removed vendored third-party DLLs (`MaterialDesignColors.dll` and `MaterialDesignThemes.Wpf.dll`), `tools/Get-DllProvenance.ps1`, and `THIRD-PARTY-NOTICES.md`. The module now renders both Standard and Material Design styles (Horizontal, Vertical, and Circle) in pure WPF XAML with zero external dependencies.
- Added PowerShell 7+ on Windows (`Core` edition) support alongside Windows PowerShell 5.1 (`Desktop` edition) in `PoshProgressBar.psd1`.
- Replaced mutable field polling with immutable snapshot swaps (`Version` tracking), dirty-version skip in UI ticks, an immediate `NotifyUpdate` wake hook, and guarded `Write-Verbose` calls.
- Skipped redundant `NotifyIcon.Text` assignments when the formatted tray text has not changed.
- Initialized STA UI runspaces with `InitialSessionState.CreateDefault2()` to reduce startup overhead and memory footprint.
- Tightened `PSScriptAnalyzerSettings.psd1` by removing unused rule exclusions (`PSAvoidUsingWMICmdlet` and global `PSReviewUnusedParameter`) and failing CI on both `Error` and `Warning` findings across `./PoshProgressBar` and `./tests`.
- Expanded GitHub Actions CI to a `windows-latest` matrix covering Windows PowerShell 5.1 and PowerShell 7+, pinned `PSScriptAnalyzer 1.23.0` and `Pester 5.7.1`, and a 100% code coverage gate on `./PoshProgressBar/PoshProgressBar.psm1`.

### Added
- Support for all 19 Material Design primary colors, all 16 accent colors, and Light and Dark themes in pure WPF XAML.
- `-IsIndeterminate` parameter on `Write-ProgressBar` so callers can switch a determinate bar back to indeterminate mode.
- Pipeline, array, `$null`, and idempotent double-close support on `Close-ProgressBar`, plus strict input validation for non-dictionary values.
- Behavioral, property-based, model-based state machine, and real Windows WPF end-to-end tests in `tests/PoshProgressBar.Tests.ps1`.

### Fixed
- Fixed manifest export casing from `New-Progressbar` to exact PascalCase `New-ProgressBar`.
- Escaped XML special characters (`&`, `<`, `>`, `"`, `'`) and leading XAML markup-extension braces (`{`) in `IconPath` and `PicturePath` attributes to prevent malformed XAML and injection.
- Fixed `-PicturePath` layout overlap by placing the progress control in `Grid.Column="1"` and sizing the window width to fit the image, margins, and progress bar.
- Replaced mouse-cursor warping in `-ShowOnPrimaryMonitor` with primary monitor working-area centering via `WindowStartupLocation="Manual"`.
- Fixed 24-hour wrap in time remaining formatting so durations at or above 24 hours (such as `90000` seconds) display total hours (`25:00:00`) and negative values clamp to `00:00:00`.
- Fixed `NotifyIcon.Text` overflow exceptions by truncating long activity strings with `...` so tray text never exceeds 63 characters.
- Fixed one-tick visibility lag on `PercentCompleteTextBlock` by updating `IsIndeterminate` before computing percentage text visibility.
- Fixed `Write-ProgressBar` overwriting omitted optional parameters (`-Status`, `-SecondsRemaining`, `-CurrentOperation`, `-PercentComplete`) with null or empty values.
- Replaced `[System.Windows.Forms.Application]::Exit()` with thread-local `ExitThread()` so closing one progress bar leaves sibling progress bars running cleanly.
- Removed the unenclosed `break` statement in the UI tick handler, removed legacy `LoadWithPartialName` fallback, and removed `Register-ObjectEvent` runspace cleanup in favor of direct STA runspace disposal.
- Updated `PoshProgressBar.psm1-help.xml` to remove the erroneous `Blue` default on `IconPath`, document all new parameters, and include `-Activity` in `Write-ProgressBar` examples.

## 0.134 (unreleased — pending review)

### Fixed
- `Write-ProgressBar` on a closed bar no longer calls `exit` (which terminated the
  entire host session). It now writes a warning and returns. ([#16](https://github.com/Tiberriver256/PoshProgressBar/issues/16) context; reported via triage)
- Timer-failure branch referenced undefined `$clock` (`$clock.Close()`); now stops the
  `$timer` (`DispatcherTimer`) and writes an error.
- Window icon assignment used undefined `$Icon`; now assigns the constructed `$icon`.
- `Write-ProgressBar -PercentComplete 0` was silently dropped (`if ($PercentComplete)`);
  now uses `$PSBoundParameters.ContainsKey('PercentComplete')` with `[ValidateRange(0,100)]`.

### Added (issue #17 triage — contributed by VDL / Paul Vergouwe)
- `New-ProgressBar` window options: `-Topmost`, `-ResizeMode`
  (`NoResize|CanMinimize|CanResize|CanResizeWithGrip`), `-ShowInTaskbar`,
  `-PicturePath` (optional logo beside the bar), `-ShowOnPrimaryMonitor`
  (multi-monitor workaround: opens on the primary monitor).
- Early `Test-Path` validation for `-IconPath` / `-PicturePath` with warnings instead
  of broken XAML.
- Friendly error on non-Windows hosts (module requires WPF).

### Changed
- Assembly loading: `Add-Type -AssemblyName` first, legacy `LoadWithPartialName`
  fallback (was `LoadWithPartialName` only).
- UI refresh timer: 10 ms → 250 ms, matching the documented "4 times every second"
  (major CPU-spin reduction).
- Manifest: version `0.133` → `0.134`, `PowerShellVersion 5.1`,
  `CompatiblePSEditions = @('Desktop')`, Gallery metadata filled
  (Tags, LicenseUri, ProjectUri, ReleaseNotes).
- Known issue (from contributor): with `-PicturePath` + `-Size Large`, the bar can
  start too far left and overlap the picture; percent-fill calibration is approximate.
