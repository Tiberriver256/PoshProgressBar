# PoshProgressBar

PoshProgressBar displays a native WPF progress bar window from PowerShell with zero external dependencies. It provides both a standard WPF progress bar and a pure WPF Material Design style in horizontal, vertical, and circular layouts.

## Install

```powershell
Install-Module -Name PoshProgressBar -Scope CurrentUser
Import-Module -Name PoshProgressBar
```

## Compatibility

PoshProgressBar runs on Windows only because it renders UI through WPF (`PresentationFramework`) and system tray notifications through Windows Forms (`System.Windows.Forms`).

- Supported editions: Windows PowerShell 5.1 (`Desktop`) and PowerShell 7+ on Windows (`Core`).
- External dependencies: none. The module ships pure PowerShell and XAML with no vendored DLLs.
- Unsupported platforms: Linux and macOS. Calling `New-ProgressBar` on a non-Windows host throws a clear error message.

## Sample usage

Create an indeterminate circular Material Design progress bar, update it as work progresses, and close it when done:

```powershell
$progressBar = New-ProgressBar -IsIndeterminate $true -MaterialDesign -Type Circle
Write-ProgressBar -ProgressBar $progressBar -Activity 'Doing things' -Status 'Preparing' -CurrentOperation 'Connecting'

for ($i = 0; $i -le 100; $i += 10) {
    Write-ProgressBar -ProgressBar $progressBar -Activity 'Doing things' -PercentComplete $i -Status "Step $i of 100" -SecondsRemaining ((100 - $i) * 2) -CurrentOperation "Processing item $i"
    Start-Sleep -Milliseconds 250
}

Close-ProgressBar -ProgressBar $progressBar
```

Result:

![Sample Progress Bar](./sample-progress-bar.gif)

Configure window options, branding, and multi-monitor placement:

```powershell
$progressBar = New-ProgressBar -MaterialDesign -Type Horizontal `
    -PrimaryColor DeepPurple -AccentColor Amber -Theme Dark -Size Large `
    -Topmost $true -ResizeMode NoResize -ShowInTaskbar $true `
    -PicturePath 'C:\Images\logo.png' -IconPath 'C:\Icons\app.ico' `
    -ShowOnPrimaryMonitor

Write-ProgressBar -ProgressBar $progressBar -Activity 'Deploying release' -PercentComplete 25 -Status 'Copying files'
Write-ProgressBar -ProgressBar $progressBar -Activity 'Deploying release' -IsIndeterminate $true -Status 'Finalizing'
$progressBar | Close-ProgressBar
```

`Write-ProgressBar` preserves omitted optional parameters across updates, so you can change `-Activity` or `-PercentComplete` without clearing `-Status`, `-SecondsRemaining`, or `-CurrentOperation`. `Close-ProgressBar` accepts a single progress bar, an array of progress bars, or pipeline input, and closes only the specified progress bar thread.

## Documentation

- Full command help with parameter details and examples: [PoshProgressBar.psm1-help.xml](./PoshProgressBar/PoshProgressBar.psm1-help.xml)
- Release history: [CHANGELOG.md](./CHANGELOG.md)
- Companion option picker: <https://tiberriver256.github.io/PoshProgressBar/>

## CI and testing

GitHub Actions runs on `windows-latest` across a matrix of Windows PowerShell 5.1 (`powershell`) and PowerShell 7+ (`pwsh`). Every run enforces three gates:

1. `Invoke-ScriptAnalyzer` across `./PoshProgressBar` and `./tests` using [PSScriptAnalyzerSettings.psd1](./PSScriptAnalyzerSettings.psd1), failing on any `Error` or `Warning`.
2. `Test-ModuleManifest` on `./PoshProgressBar/PoshProgressBar.psd1`.
3. Pester 5 behavioral, property-based, model-based, and Windows WPF end-to-end tests with a 100% code coverage gate on `./PoshProgressBar/PoshProgressBar.psm1`.

Run the same checks locally on Windows:

```powershell
Invoke-ScriptAnalyzer -Path ./PoshProgressBar -Recurse -Settings ./PSScriptAnalyzerSettings.psd1
Invoke-ScriptAnalyzer -Path ./tests -Recurse -Settings ./PSScriptAnalyzerSettings.psd1

$config = New-PesterConfiguration
$config.Run.Path = './tests'
$config.CodeCoverage.Enabled = $true
$config.CodeCoverage.Path = './PoshProgressBar/PoshProgressBar.psm1'
$config.CodeCoverage.CoveragePercentTarget = 100
Invoke-Pester -Configuration $config
```

## Roadmap

Open items are tracked in [GitHub issues](https://github.com/Tiberriver256/PoshProgressBar/issues):

1. Automated screenshots for documentation.
2. Backwards compatibility and Windows Server verification.
3. Extended branding options for icons, banners, and backgrounds.
4. Additional styling themes.

## Contributing

1. Find or open an [issue](https://github.com/Tiberriver256/PoshProgressBar/issues) and assign it to yourself.
2. Fork the repository, branch from `Development`, and add Pester tests that keep code coverage at 100%.
3. Verify that `Invoke-ScriptAnalyzer` reports zero errors and zero warnings across `./PoshProgressBar` and `./tests`.
4. Open a pull request against the `Development` branch.

## License

MIT. See [LICENSE.md](./LICENSE.md).
