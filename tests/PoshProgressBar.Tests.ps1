BeforeDiscovery {
    $script:IsWindowsHost = ($PSVersionTable.PSEdition -eq 'Desktop') -or [bool]$IsWindows
}

BeforeAll {
    $script:RepoRoot = Split-Path -Path $PSScriptRoot -Parent
    $script:ModuleRoot = Join-Path -Path $script:RepoRoot -ChildPath 'PoshProgressBar'
    $script:ManifestPath = Join-Path -Path $script:ModuleRoot -ChildPath 'PoshProgressBar.psd1'
    $script:ScriptPath = Join-Path -Path $script:ModuleRoot -ChildPath 'PoshProgressBar.psm1'
    $script:HelpPath = Join-Path -Path $script:ModuleRoot -ChildPath 'PoshProgressBar.psm1-help.xml'
    $script:IsWindowsHost = ($PSVersionTable.PSEdition -eq 'Desktop') -or [bool]$IsWindows

    $script:ParseErrors = $null
    $script:Ast = [System.Management.Automation.Language.Parser]::ParseFile(
        $script:ScriptPath,
        [ref]$null,
        [ref]$script:ParseErrors
    )

    Import-Module -Name $script:ManifestPath -Force

    if ($script:IsWindowsHost) {
        Add-Type -AssemblyName PresentationFramework -ErrorAction Stop
        Add-Type -AssemblyName System.Windows.Forms -ErrorAction Stop
    }

    function script:New-MockWindow {
        $window = [pscustomobject]@{
            Title      = 'Progress...'
            IsVisible  = $true
            ShowCount  = 0
            HideCount  = 0
            CloseCount = 0
        }
        $window | Add-Member -MemberType ScriptMethod -Name 'Show' -Value {
            $this.ShowCount++
            $this.IsVisible = $true
        }
        $window | Add-Member -MemberType ScriptMethod -Name 'Hide' -Value {
            $this.HideCount++
            $this.IsVisible = $false
        }
        $window | Add-Member -MemberType ScriptMethod -Name 'Close' -Value {
            $this.CloseCount++
            $this.IsVisible = $false
        }
        return $window
    }

    function script:New-MockTimer {
        $timer = [pscustomobject]@{
            IsEnabled = $true
            StopCount = 0
        }
        $timer | Add-Member -MemberType ScriptMethod -Name 'Stop' -Value {
            $this.IsEnabled = $false
            $this.StopCount++
        }
        return $timer
    }

    function script:New-MockNotifyIcon {
        $notifyIcon = [pscustomobject]@{
            _text           = ''
            TextSetCount    = 0
            Visible         = $true
            BalloonTipTitle = ''
            BalloonTipText  = ''
            BalloonTipCount = 0
            DisposeCount    = 0
            IsDisposed      = $false
        }
        $notifyIcon | Add-Member -MemberType ScriptProperty -Name 'Text' -Value {
            $this._text
        } -SecondValue {
            param($value)
            $this._text = $value
            $this.TextSetCount++
        }
        $notifyIcon | Add-Member -MemberType ScriptMethod -Name 'ShowBalloonTip' -Value {
            param($timeout)
            $null = $timeout
            $this.BalloonTipCount++
        }
        $notifyIcon | Add-Member -MemberType ScriptMethod -Name 'Dispose' -Value {
            $this.DisposeCount++
            $this.IsDisposed = $true
        }
        return $notifyIcon
    }

    function script:New-MockIcon {
        $icon = [pscustomobject]@{
            DisposeCount = 0
            IsDisposed   = $false
        }
        $icon | Add-Member -MemberType ScriptMethod -Name 'Dispose' -Value {
            $this.DisposeCount++
            $this.IsDisposed = $true
        }
        return $icon
    }

    function script:Initialize-MockUiControl {
        param(
            [Parameter(Mandatory = $true)]
            [System.Collections.IDictionary]$SyncHash
        )

        if ($script:IsWindowsHost -and -not [string]::IsNullOrEmpty($SyncHash.XAML)) {
            $parsedWindow = [System.Windows.Markup.XamlReader]::Parse($SyncHash.XAML)
            [xml]$xamlDoc = $SyncHash.XAML
            $namedNodes = $xamlDoc.SelectNodes('//*[@Name or @*[local-name()="Name"]]')
            foreach ($node in $namedNodes) {
                $nameAttr = $node.Attributes['Name']
                if ($null -eq $nameAttr) {
                    $nameAttr = $node.Attributes | Where-Object { $_.LocalName -eq 'Name' } | Select-Object -First 1
                }
                if ($null -ne $nameAttr -and -not [string]::IsNullOrEmpty($nameAttr.Value)) {
                    $found = $parsedWindow.FindName($nameAttr.Value)
                    if ($null -ne $found) {
                        $SyncHash[$nameAttr.Value] = $found
                    }
                }
            }
        }
        else {
            $SyncHash['ProgressBar'] = [pscustomobject]@{
                IsIndeterminate = $true
                Value           = 0.0
                Visibility      = 'Visible'
            }
            $SyncHash['PercentCompleteTextBlock'] = [pscustomobject]@{
                Visibility = 'Hidden'
                Text       = ''
            }
            $SyncHash['Status'] = [pscustomobject]@{ Text = '' }
            $SyncHash['TimeRemaining'] = [pscustomobject]@{ Text = '' }
            $SyncHash['CurrentOperation'] = [pscustomobject]@{ Text = '' }
        }

        $SyncHash['Window'] = New-MockWindow
        $SyncHash['Timer'] = New-MockTimer
        $SyncHash['NotifyIcon'] = New-MockNotifyIcon
        $SyncHash['Icon'] = New-MockIcon
        return $SyncHash
    }
}

AfterAll {
    Remove-Module -Name PoshProgressBar -Force -ErrorAction SilentlyContinue
}

Describe 'Manifest and Zero-Dependency Contract' {
    It 'validates the module manifest cleanly' {
        $manifest = Test-ModuleManifest -Path $script:ManifestPath -ErrorAction Stop
        $manifest.Name | Should -Be 'PoshProgressBar'
        $manifest.Version | Should -Be ([version]'1.0.0')
    }

    It 'exports the exact three public functions in PascalCase' {
        $manifest = Test-ModuleManifest -Path $script:ManifestPath -ErrorAction Stop
        $exported = @($manifest.ExportedFunctions.Keys | Sort-Object)
        $exported.Count | Should -Be 3
        ($exported[0] -ceq 'Close-ProgressBar') | Should -BeTrue
        ($exported[1] -ceq 'New-ProgressBar') | Should -BeTrue
        ($exported[2] -ceq 'Write-ProgressBar') | Should -BeTrue
    }

    It 'declares zero NestedModules and ships zero DLL files' {
        $data = Import-PowerShellDataFile -Path $script:ManifestPath
        $nested = @($data.NestedModules | Where-Object { -not [string]::IsNullOrEmpty($_) })
        $nested.Count | Should -Be 0

        $dlls = @(Get-ChildItem -Path $script:ModuleRoot -Filter '*.dll' -Recurse)
        $dlls.Count | Should -Be 0

        $fileList = @($data.FileList | Sort-Object)
        $fileList | Should -Be @('PoshProgressBar.psd1', 'PoshProgressBar.psm1', 'PoshProgressBar.psm1-help.xml')
    }

    It 'supports both Desktop and Core editions on PowerShell 5.1+' {
        $data = Import-PowerShellDataFile -Path $script:ManifestPath
        $data.CompatiblePSEditions | Should -Contain 'Desktop'
        $data.CompatiblePSEditions | Should -Contain 'Core'
        ([version]$data.PowerShellVersion) | Should -BeGreaterOrEqual ([version]'5.1')
    }

    It 'populates PowerShell Gallery PSData metadata' {
        $data = Import-PowerShellDataFile -Path $script:ManifestPath
        $psData = $data.PrivateData.PSData
        $psData.Tags | Should -Contain 'ProgressBar'
        $psData.Tags | Should -Contain 'WPF'
        $psData.Tags | Should -Contain 'Windows'
        $psData.LicenseUri | Should -Match '^https://github\.com/.+/LICENSE\.md$'
        $psData.ProjectUri | Should -Match '^https://github\.com/.+/PoshProgressBar$'
        $psData.ReleaseNotes | Should -Match '1\.0\.0'
    }

    It 'ships valid MAML help XML with accurate parameters and examples' {
        [xml]$helpXml = Get-Content -Path $script:HelpPath -Raw
        $nsMgr = [System.Xml.XmlNamespaceManager]::new($helpXml.NameTable)
        $nsMgr.AddNamespace('maml', 'http://schemas.microsoft.com/maml/2004/10')
        $nsMgr.AddNamespace('command', 'http://schemas.microsoft.com/maml/dev/command/2004/10')
        $nsMgr.AddNamespace('dev', 'http://schemas.microsoft.com/maml/dev/2004/10')

        $commandNames = @(
            $helpXml.SelectNodes('//command:command/command:details/command:name', $nsMgr) |
                ForEach-Object { $_.InnerText.Trim() } |
                Sort-Object
        )
        $commandNames.Count | Should -Be 3
        ($commandNames[0] -ceq 'Close-ProgressBar') | Should -BeTrue
        ($commandNames[1] -ceq 'New-ProgressBar') | Should -BeTrue
        ($commandNames[2] -ceq 'Write-ProgressBar') | Should -BeTrue

        $iconDefault = $helpXml.SelectSingleNode(
            "//command:command[command:details/command:name='New-ProgressBar']/command:parameters/command:parameter[maml:name='IconPath']/dev:defaultValue",
            $nsMgr
        )
        if ($null -ne $iconDefault) {
            $iconDefault.InnerText.Trim() | Should -Not -Be 'Blue'
        }

        $newParams = @(
            $helpXml.SelectNodes(
                "//command:command[command:details/command:name='New-ProgressBar']/command:parameters/command:parameter/maml:name",
                $nsMgr
            ) | ForEach-Object { $_.InnerText.Trim() }
        )
        foreach ($requiredParam in @('Topmost', 'ResizeMode', 'ShowInTaskbar', 'PicturePath', 'ShowOnPrimaryMonitor')) {
            $newParams | Should -Contain $requiredParam
        }

        $writeParams = @(
            $helpXml.SelectNodes(
                "//command:command[command:details/command:name='Write-ProgressBar']/command:parameters/command:parameter/maml:name",
                $nsMgr
            ) | ForEach-Object { $_.InnerText.Trim() }
        )
        $writeParams | Should -Contain 'IsIndeterminate'

        $writeExamples = @(
            $helpXml.SelectNodes(
                "//command:command[command:details/command:name='Write-ProgressBar']//dev:code",
                $nsMgr
            )
        )
        $writeExamples.Count | Should -BeGreaterThan 0
        foreach ($codeNode in $writeExamples) {
            $codeNode.InnerText | Should -Match 'Write-ProgressBar\b'
            $codeNode.InnerText | Should -Match '-Activity\b'
        }
    }
}

Describe 'Static AST Safety Gates' {
    It 'parses PoshProgressBar.psm1 with zero syntax errors' {
        $script:ParseErrors.Count | Should -Be 0
    }

    It 'contains zero ExitStatementAst nodes' {
        $exits = @(
            $script:Ast.FindAll(
                { param($node) $node -is [System.Management.Automation.Language.ExitStatementAst] },
                $true
            )
        )
        $exits.Count | Should -Be 0
    }

    It 'contains zero unenclosed BreakStatementAst nodes' {
        $breaks = @(
            $script:Ast.FindAll(
                { param($node) $node -is [System.Management.Automation.Language.BreakStatementAst] },
                $true
            )
        )
        $unenclosed = foreach ($brk in $breaks) {
            $cursor = $brk.Parent
            $enclosed = $false
            while ($null -ne $cursor) {
                if (
                    $cursor -is [System.Management.Automation.Language.LoopStatementAst] -or
                    $cursor -is [System.Management.Automation.Language.SwitchStatementAst]
                ) {
                    $enclosed = $true
                    break
                }
                if (
                    $cursor -is [System.Management.Automation.Language.ScriptBlockAst] -or
                    $cursor -is [System.Management.Automation.Language.FunctionDefinitionAst]
                ) {
                    break
                }
                $cursor = $cursor.Parent
            }
            if (-not $enclosed) {
                $brk
            }
        }
        @($unenclosed).Count | Should -Be 0
    }

    It 'contains zero calls to obsolete LoadWithPartialName' {
        $calls = @(
            $script:Ast.FindAll(
                {
                    param($node)
                    $node -is [System.Management.Automation.Language.MemberExpressionAst] -and
                    $node.Member.Extent.Text -eq 'LoadWithPartialName'
                },
                $true
            )
        )
        $calls.Count | Should -Be 0
    }

    It 'contains zero calls to Register-ObjectEvent' {
        $calls = @(
            $script:Ast.FindAll(
                {
                    param($node)
                    $node -is [System.Management.Automation.Language.CommandAst] -and
                    $node.GetCommandName() -eq 'Register-ObjectEvent'
                },
                $true
            )
        )
        $calls.Count | Should -Be 0
    }

    It 'never calls Application::Exit (uses thread-local ExitThread instead)' {
        $exitCalls = @(
            $script:Ast.FindAll(
                {
                    param($node)
                    $node -is [System.Management.Automation.Language.InvokeMemberExpressionAst] -and
                    $node.Member.Extent.Text -eq 'Exit' -and
                    $node.Expression.Extent.Text -match 'Application'
                },
                $true
            )
        )
        $exitCalls.Count | Should -Be 0
    }

    It 'never warps the mouse cursor via Cursor::Position' {
        $cursorRefs = @(
            $script:Ast.FindAll(
                {
                    param($node)
                    $node -is [System.Management.Automation.Language.MemberExpressionAst] -and
                    $node.Member.Extent.Text -eq 'Position' -and
                    $node.Expression.Extent.Text -match 'Cursor'
                },
                $true
            )
        )
        $cursorRefs.Count | Should -Be 0
    }

    It 'has zero references to undefined $clock variable' {
        $clocks = @(
            $script:Ast.FindAll(
                {
                    param($node)
                    $node -is [System.Management.Automation.Language.VariableExpressionAst] -and
                    $node.VariablePath.UserPath -eq 'clock'
                },
                $true
            )
        )
        $clocks.Count | Should -Be 0
    }
}

Describe 'Pure Helper Property-Based Tests' {
    Context 'ConvertTo-XamlAttributeValue' {
        It 'escapes XML special characters and leading markup braces' {
            InModuleScope -ModuleName 'PoshProgressBar' {
                ConvertTo-XamlAttributeValue -Value $null | Should -BeExactly ''
                ConvertTo-XamlAttributeValue -Value '' | Should -BeExactly ''
                ConvertTo-XamlAttributeValue -Value 'C:\Images\logo.png' | Should -BeExactly 'C:\Images\logo.png'
                ConvertTo-XamlAttributeValue -Value 'A & B' | Should -BeExactly 'A &amp; B'
                ConvertTo-XamlAttributeValue -Value 'a < b > c' | Should -BeExactly 'a &lt; b &gt; c'
                ConvertTo-XamlAttributeValue -Value 'say "hi"' | Should -BeExactly 'say &quot;hi&quot;'
                ConvertTo-XamlAttributeValue -Value "it's" | Should -BeExactly 'it&apos;s'
                ConvertTo-XamlAttributeValue -Value '{Binding Foo}' | Should -BeExactly '{}{Binding Foo}'
                ConvertTo-XamlAttributeValue -Value 'C:\dir\{guid}\img.png' | Should -BeExactly 'C:\dir\{guid}\img.png'

                $payload = '{x:Static}&"<tag>''"'
                $escaped = ConvertTo-XamlAttributeValue -Value $payload
                $escaped.StartsWith('{}') | Should -BeTrue
                [xml]$parsed = "<Item Attr=`"$escaped`" />"
                $parsed.Item.Attr | Should -BeExactly ('{}' + $payload)
            }
        }
    }

    Context 'Get-MaterialDesignPalette' {
        It 'returns valid hex colors for all 19 PrimaryColors, all 16 AccentColors, and Light/Dark themes' {
            InModuleScope -ModuleName 'PoshProgressBar' {
                $primaryColors = @(
                    'Red', 'Pink', 'Purple', 'DeepPurple', 'Indigo',
                    'Blue', 'LightBlue', 'Cyan', 'Teal', 'Green', 'LightGreen',
                    'Lime', 'Yellow', 'Amber', 'Orange', 'DeepOrange', 'Brown',
                    'Grey', 'BlueGrey'
                )
                $accentColors = @(
                    'Red', 'Pink', 'Purple', 'DeepPurple', 'Indigo',
                    'Blue', 'LightBlue', 'Cyan', 'Teal', 'Green', 'LightGreen',
                    'Lime', 'Yellow', 'Amber', 'Orange', 'DeepOrange'
                )
                $hexPattern = '^#[0-9A-Fa-f]{6}([0-9A-Fa-f]{2})?$'
                $requiredKeys = @('Primary', 'PrimaryTrack', 'Accent', 'Background', 'Foreground', 'SubtleForeground')

                $distinctPrimaries = @{}
                foreach ($primary in $primaryColors) {
                    foreach ($theme in @('Light', 'Dark')) {
                        $palette = Get-MaterialDesignPalette -PrimaryColor $primary -AccentColor 'LightBlue' -Theme $theme
                        foreach ($key in $requiredKeys) {
                            $palette[$key] | Should -Match $hexPattern
                        }
                        $distinctPrimaries[$palette.Primary] = $true
                    }
                }
                $distinctPrimaries.Count | Should -Be 19

                $distinctAccents = @{}
                foreach ($accent in $accentColors) {
                    $palette = Get-MaterialDesignPalette -PrimaryColor 'Blue' -AccentColor $accent -Theme 'Light'
                    $palette.Accent | Should -Match $hexPattern
                    $distinctAccents[$palette.Accent] = $true
                }
                $distinctAccents.Count | Should -Be 16

                $light = Get-MaterialDesignPalette -PrimaryColor 'Blue' -AccentColor 'Amber' -Theme 'Light'
                $dark = Get-MaterialDesignPalette -PrimaryColor 'Blue' -AccentColor 'Amber' -Theme 'Dark'
                $light.Background | Should -Not -Be $dark.Background
                $light.Foreground | Should -Not -Be $dark.Foreground

                # Exercise fallback or ValidateSet branch for unknown colors/theme if present.
                $cmd = Get-Command -Name 'Get-MaterialDesignPalette'
                $hasPrimaryValidateSet = @(
                    $cmd.Parameters['PrimaryColor'].Attributes |
                        Where-Object { $_ -is [System.Management.Automation.ValidateSetAttribute] }
                ).Count -gt 0
                if ($hasPrimaryValidateSet) {
                    { Get-MaterialDesignPalette -PrimaryColor 'NotAColor' -AccentColor 'Blue' -Theme 'Light' } | Should -Throw
                }
                else {
                    $fallback = Get-MaterialDesignPalette -PrimaryColor 'NotAColor' -AccentColor 'NotAnAccent' -Theme 'UnknownTheme'
                    $fallback.Primary | Should -Match $hexPattern
                    $fallback.Accent | Should -Match $hexPattern
                    $fallback.Background | Should -Match $hexPattern
                }
            }
        }
    }

    Context 'Get-CircularArcGeometry' {
        It 'computes exact cardinal arc endpoints, sweep angles, IsLargeArc, and clamping' {
            InModuleScope -ModuleName 'PoshProgressBar' {
                $g0 = Get-CircularArcGeometry -PercentComplete 0 -Diameter 100 -StrokeThickness 10
                $g0.Center | Should -Be 50
                $g0.Radius | Should -Be 45
                $g0.StartX | Should -Be 50
                $g0.StartY | Should -Be 5
                $g0.SweepAngle | Should -Be 0
                $g0.IsLargeArc | Should -BeFalse
                ([math]::Abs($g0.EndX - 50)) | Should -BeLessThan 0.01
                ([math]::Abs($g0.EndY - 5)) | Should -BeLessThan 0.01

                $g25 = Get-CircularArcGeometry -PercentComplete 25 -Diameter 100 -StrokeThickness 10
                $g25.SweepAngle | Should -Be 90
                $g25.IsLargeArc | Should -BeFalse
                ([math]::Abs($g25.EndX - 95)) | Should -BeLessThan 0.01
                ([math]::Abs($g25.EndY - 50)) | Should -BeLessThan 0.01

                $g50 = Get-CircularArcGeometry -PercentComplete 50 -Diameter 100 -StrokeThickness 10
                $g50.SweepAngle | Should -Be 180
                $g50.IsLargeArc | Should -BeFalse
                ([math]::Abs($g50.EndX - 50)) | Should -BeLessThan 0.01
                ([math]::Abs($g50.EndY - 95)) | Should -BeLessThan 0.01

                $g75 = Get-CircularArcGeometry -PercentComplete 75 -Diameter 100 -StrokeThickness 10
                $g75.SweepAngle | Should -Be 270
                $g75.IsLargeArc | Should -BeTrue
                ([math]::Abs($g75.EndX - 5)) | Should -BeLessThan 0.01
                ([math]::Abs($g75.EndY - 50)) | Should -BeLessThan 0.01

                $g100 = Get-CircularArcGeometry -PercentComplete 100 -Diameter 100 -StrokeThickness 10
                $g100.SweepAngle | Should -Be 359.99
                $g100.IsLargeArc | Should -BeTrue
                ([math]::Abs($g100.EndX - 50)) | Should -BeLessThan 0.05
                ([math]::Abs($g100.EndY - 5)) | Should -BeLessThan 0.05

                $gLow = Get-CircularArcGeometry -PercentComplete -25 -Diameter 100 -StrokeThickness 10
                $gLow.SweepAngle | Should -Be 0
                $gLow.IsLargeArc | Should -BeFalse

                $gHigh = Get-CircularArcGeometry -PercentComplete 175 -Diameter 100 -StrokeThickness 10
                $gHigh.SweepAngle | Should -Be 359.99
                $gHigh.IsLargeArc | Should -BeTrue

                # Invariant across 0..100: every endpoint lies on the circle of radius R.
                $prevSweep = -1.0
                for ($pct = 0; $pct -le 100; $pct += 5) {
                    $g = Get-CircularArcGeometry -PercentComplete $pct -Diameter 140 -StrokeThickness 12
                    $dx = $g.EndX - $g.Center
                    $dy = $g.EndY - $g.Center
                    $dist = [math]::Sqrt(($dx * $dx) + ($dy * $dy))
                    ([math]::Abs($dist - $g.Radius)) | Should -BeLessThan 0.01
                    $g.IsLargeArc | Should -Be ($g.SweepAngle -gt 180)
                    $g.SweepAngle | Should -BeGreaterOrEqual $prevSweep
                    $prevSweep = $g.SweepAngle
                }
            }
        }
    }

    Context 'Format-ProgressTimeRemaining' {
        It 'formats <Seconds> seconds as <Expected> without 24-hour wrap' -ForEach @(
            @{ Seconds = $null; Expected = '' }
            @{ Seconds = 0; Expected = '00:00:00' }
            @{ Seconds = 1; Expected = '00:00:01' }
            @{ Seconds = 59; Expected = '00:00:59' }
            @{ Seconds = 60; Expected = '00:01:00' }
            @{ Seconds = 3661; Expected = '01:01:01' }
            @{ Seconds = 86399; Expected = '23:59:59' }
            @{ Seconds = 86400; Expected = '24:00:00' }
            @{ Seconds = 90000; Expected = '25:00:00' }
            @{ Seconds = 360000; Expected = '100:00:00' }
            @{ Seconds = -5; Expected = '00:00:00' }
        ) {
            InModuleScope -ModuleName 'PoshProgressBar' -Parameters @{ Sec = $Seconds; Exp = $Expected } {
                param($Sec, $Exp)
                Format-ProgressTimeRemaining -SecondsRemaining $Sec | Should -BeExactly $Exp
            }
        }
    }

    Context 'Format-NotifyIconText' {
        It 'always returns text of length <= 63 across boundary lengths and percent values' {
            InModuleScope -ModuleName 'PoshProgressBar' {
                $short = Format-NotifyIconText -Activity 'Build' -PercentComplete 42
                $short.Length | Should -BeLessOrEqual 63
                $short | Should -Match 'Build'
                $short | Should -Match '42'

                $longText = Format-NotifyIconText -Activity ('X' * 100) -PercentComplete 100
                $longText.Length | Should -BeLessOrEqual 63
                $longText | Should -Match '\.\.\.'

                $nullActivity = Format-NotifyIconText -Activity $null -PercentComplete $null
                $nullActivity.Length | Should -BeLessOrEqual 63

                foreach ($len in @(0, 1, 10, 30, 31, 32, 33, 40, 50, 63, 64, 100, 200)) {
                    $activity = 'A' * $len
                    foreach ($pct in @($null, 0, 5, 50, 100)) {
                        $formatted = Format-NotifyIconText -Activity $activity -PercentComplete $pct
                        $formatted.Length | Should -BeLessOrEqual 63
                    }
                }
            }
        }
    }

    Context 'Get-PrimaryMonitorWindowPosition' {
        It 'centers normally, respects monitor offsets, and clamps oversized windows' {
            InModuleScope -ModuleName 'PoshProgressBar' {
                $normal = Get-PrimaryMonitorWindowPosition -WorkAreaLeft 0 -WorkAreaTop 0 -WorkAreaWidth 1920 -WorkAreaHeight 1080 -WindowWidth 400 -WindowHeight 200
                $normal.Left | Should -Be 760
                $normal.Top | Should -Be 440

                $offset = Get-PrimaryMonitorWindowPosition -WorkAreaLeft 1920 -WorkAreaTop 100 -WorkAreaWidth 1920 -WorkAreaHeight 1080 -WindowWidth 400 -WindowHeight 200
                $offset.Left | Should -Be 2680
                $offset.Top | Should -Be 540

                $oversized = Get-PrimaryMonitorWindowPosition -WorkAreaLeft 120 -WorkAreaTop 60 -WorkAreaWidth 800 -WorkAreaHeight 600 -WindowWidth 1200 -WindowHeight 900
                $oversized.Left | Should -BeGreaterOrEqual 120
                $oversized.Top | Should -BeGreaterOrEqual 60
                $oversized.Left | Should -Be 120
                $oversized.Top | Should -Be 60
            }
        }
    }

    Context 'New-ProgressBarXaml' {
        It 'produces valid pure-WPF XAML across Standard and MaterialDesign layouts, sizes, themes, and evil paths' {
            InModuleScope -ModuleName 'PoshProgressBar' {
                $evilPicture = 'C:\Pics & Logos\"quote"\{Binding Evil}\logo.png'
                $evilIcon = 'C:\Icons & Assets\{x:Static}\app.ico'

                $matrix = @(
                    @{ MaterialDesign = $false; Type = 'Horizontal'; Size = 'Small'; Theme = 'Light'; IsIndeterminate = $true; PicturePath = ''; IconPath = ''; ShowOnPrimaryMonitor = $false }
                    @{ MaterialDesign = $false; Type = 'Horizontal'; Size = 'Medium'; Theme = 'Light'; IsIndeterminate = $false; PicturePath = $evilPicture; IconPath = $evilIcon; ShowOnPrimaryMonitor = $true }
                    @{ MaterialDesign = $false; Type = 'Horizontal'; Size = 'Large'; Theme = 'Light'; IsIndeterminate = $true; PicturePath = $evilPicture; IconPath = ''; ShowOnPrimaryMonitor = $false }
                    @{ MaterialDesign = $true; Type = 'Horizontal'; Size = 'Small'; Theme = 'Light'; IsIndeterminate = $true; PicturePath = ''; IconPath = ''; ShowOnPrimaryMonitor = $false }
                    @{ MaterialDesign = $true; Type = 'Horizontal'; Size = 'Medium'; Theme = 'Dark'; IsIndeterminate = $false; PicturePath = $evilPicture; IconPath = $evilIcon; ShowOnPrimaryMonitor = $true }
                    @{ MaterialDesign = $true; Type = 'Horizontal'; Size = 'Large'; Theme = 'Light'; IsIndeterminate = $false; PicturePath = $evilPicture; IconPath = ''; ShowOnPrimaryMonitor = $false }
                    @{ MaterialDesign = $true; Type = 'Vertical'; Size = 'Small'; Theme = 'Light'; IsIndeterminate = $true; PicturePath = ''; IconPath = ''; ShowOnPrimaryMonitor = $false }
                    @{ MaterialDesign = $true; Type = 'Vertical'; Size = 'Medium'; Theme = 'Dark'; IsIndeterminate = $false; PicturePath = $evilPicture; IconPath = ''; ShowOnPrimaryMonitor = $true }
                    @{ MaterialDesign = $true; Type = 'Vertical'; Size = 'Large'; Theme = 'Light'; IsIndeterminate = $true; PicturePath = $evilPicture; IconPath = $evilIcon; ShowOnPrimaryMonitor = $false }
                    @{ MaterialDesign = $true; Type = 'Circle'; Size = 'Small'; Theme = 'Light'; IsIndeterminate = $true; PicturePath = ''; IconPath = ''; ShowOnPrimaryMonitor = $false }
                    @{ MaterialDesign = $true; Type = 'Circle'; Size = 'Medium'; Theme = 'Dark'; IsIndeterminate = $false; PicturePath = $evilPicture; IconPath = $evilIcon; ShowOnPrimaryMonitor = $true }
                    @{ MaterialDesign = $true; Type = 'Circle'; Size = 'Large'; Theme = 'Light'; IsIndeterminate = $false; PicturePath = $evilPicture; IconPath = ''; ShowOnPrimaryMonitor = $false }
                )

                foreach ($case in $matrix) {
                    $xaml = New-ProgressBarXaml `
                        -IsIndeterminate $case.IsIndeterminate `
                        -MaterialDesign:$case.MaterialDesign `
                        -Type $case.Type `
                        -PrimaryColor 'Blue' `
                        -AccentColor 'LightBlue' `
                        -Size $case.Size `
                        -Theme $case.Theme `
                        -Topmost $true `
                        -ResizeMode 'NoResize' `
                        -ShowInTaskbar $true `
                        -IconPath $case.IconPath `
                        -PicturePath $case.PicturePath `
                        -ShowOnPrimaryMonitor:$case.ShowOnPrimaryMonitor

                    $xaml | Should -Not -Match 'MaterialDesignThemes\.Wpf'
                    $xaml | Should -Not -Match 'MaterialDesignColors'

                    [xml]$doc = $xaml
                    $doc.Window | Should -Not -BeNullOrEmpty

                    if ($case.ShowOnPrimaryMonitor) {
                        $doc.Window.WindowStartupLocation | Should -Be 'Manual'
                    }
                    else {
                        $doc.Window.WindowStartupLocation | Should -Be 'CenterScreen'
                    }

                    $pbNode = $doc.SelectSingleNode('//*[@Name="ProgressBar" or @*[local-name()="Name"]="ProgressBar"]')
                    $pbNode | Should -Not -BeNullOrEmpty

                    if ($case.MaterialDesign -and $case.Type -eq 'Circle') {
                        $arcNode = $doc.SelectSingleNode('//*[@Name="CircularArc" or @*[local-name()="Name"]="CircularArc"]')
                        $arcNode | Should -Not -BeNullOrEmpty
                    }

                    if ($case.PicturePath) {
                        $imgNode = $doc.SelectSingleNode('//*[local-name()="Image"]')
                        $imgNode | Should -Not -BeNullOrEmpty
                        $imgNode.GetAttribute('Grid.Column') | Should -Be '0'

                        # Progress control or its column container must sit in Grid.Column="1" (no overlap).
                        $colNode = $pbNode
                        $foundCol1 = $false
                        while ($null -ne $colNode -and $colNode.LocalName -ne 'Window') {
                            if ($colNode.GetAttribute('Grid.Column') -eq '1') {
                                $foundCol1 = $true
                                break
                            }
                            $colNode = $colNode.ParentNode
                        }
                        $foundCol1 | Should -BeTrue

                        $barWidth = 0.0
                        if ($pbNode.HasAttribute('Width')) {
                            $barWidth = [double]$pbNode.GetAttribute('Width')
                        }
                        ([double]$doc.Window.Width) | Should -BeGreaterOrEqual (150 + $barWidth)
                    }
                }
            }
        }
    }
}

Describe 'Write-ProgressBar and Close-ProgressBar Behavior' {
    BeforeEach {
        Mock -ModuleName 'PoshProgressBar' -CommandName 'Test-ProgressBarPlatform' -MockWith { }
        Mock -ModuleName 'PoshProgressBar' -CommandName 'Start-ProgressBarUiRunspace' -MockWith {
            param($SyncHash)
            $null = $SyncHash
        }
        $script:Bar = New-ProgressBar
    }

    It 'accepts PercentComplete 0, 50, 100 and rejects out-of-range or non-finite values' {
        foreach ($validPct in @(0, 50, 100)) {
            Write-ProgressBar -ProgressBar $script:Bar -Activity 'Progress' -PercentComplete $validPct
            $script:Bar.Snapshot.PercentComplete | Should -Be $validPct
        }

        { Write-ProgressBar -ProgressBar $script:Bar -Activity 'Bad' -PercentComplete -1 } | Should -Throw
        { Write-ProgressBar -ProgressBar $script:Bar -Activity 'Bad' -PercentComplete 101 } | Should -Throw
        { Write-ProgressBar -ProgressBar $script:Bar -Activity 'Bad' -PercentComplete ([double]::NaN) } | Should -Throw
        { Write-ProgressBar -ProgressBar $script:Bar -Activity 'Bad' -PercentComplete ([double]::PositiveInfinity) } | Should -Throw
    }

    It 'accepts SecondsRemaining 0 and 90000 and rejects negative values' {
        Write-ProgressBar -ProgressBar $script:Bar -Activity 'Zero' -SecondsRemaining 0
        $script:Bar.Snapshot.SecondsRemaining | Should -Be 0

        Write-ProgressBar -ProgressBar $script:Bar -Activity 'Long' -SecondsRemaining 90000
        $script:Bar.Snapshot.SecondsRemaining | Should -Be 90000

        { Write-ProgressBar -ProgressBar $script:Bar -Activity 'Neg' -SecondsRemaining -1 } | Should -Throw
    }

    It 'allows empty string Activity and rejects null or non-IDictionary ProgressBar' {
        Write-ProgressBar -ProgressBar $script:Bar -Activity ''
        $script:Bar.Snapshot.Activity | Should -BeExactly ''

        { Write-ProgressBar -ProgressBar $null -Activity 'x' } | Should -Throw
        { Write-ProgressBar -ProgressBar 42 -Activity 'x' } | Should -Throw
    }

    It 'preserves omitted optional parameters and swaps immutable snapshots with incrementing Version' {
        Write-ProgressBar -ProgressBar $script:Bar -Activity 'Phase 1' -PercentComplete 25 -Status 'Loading' -SecondsRemaining 120 -CurrentOperation 'File A'
        $snap1 = $script:Bar.Snapshot
        $snap1.Activity | Should -BeExactly 'Phase 1'
        $snap1.PercentComplete | Should -Be 25
        $snap1.Status | Should -BeExactly 'Loading'
        $snap1.SecondsRemaining | Should -Be 120
        $snap1.CurrentOperation | Should -BeExactly 'File A'
        $snap1.IsIndeterminate | Should -BeFalse

        Write-ProgressBar -ProgressBar $script:Bar -Activity 'Phase 2'
        $snap2 = $script:Bar.Snapshot
        ([object]::ReferenceEquals($snap1, $snap2)) | Should -BeFalse
        $snap2.Version | Should -Be ($snap1.Version + 1)
        $snap1.Activity | Should -BeExactly 'Phase 1'
        $snap2.Activity | Should -BeExactly 'Phase 2'
        $snap2.PercentComplete | Should -Be 25
        $snap2.Status | Should -BeExactly 'Loading'
        $snap2.SecondsRemaining | Should -Be 120
        $snap2.CurrentOperation | Should -BeExactly 'File A'

        Write-ProgressBar -ProgressBar $script:Bar -Activity 'Phase 3' -IsIndeterminate $true
        $script:Bar.Snapshot.IsIndeterminate | Should -BeTrue
    }

    It 'guards Write-Verbose output and invokes NotifyUpdate when present' {
        $notifyState = [pscustomobject]@{ Count = 0 }
        $script:Bar.NotifyUpdate = { $notifyState.Count++ }.GetNewClosure()

        $quiet = @(Write-ProgressBar -ProgressBar $script:Bar -Activity 'Quiet run' 4>&1)
        $quiet.Count | Should -Be 0
        $notifyState.Count | Should -Be 1

        $loud = @(Write-ProgressBar -ProgressBar $script:Bar -Activity 'Verbose run' -Verbose 4>&1)
        $loud.Count | Should -BeGreaterThan 0
        ($loud | Out-String) | Should -Match 'Verbose run'
        $notifyState.Count | Should -Be 2

        $script:Bar.NotifyUpdate = $null
        { Write-ProgressBar -ProgressBar $script:Bar -Activity 'No callback' } | Should -Not -Throw
    }

    It 'warns and does not mutate Snapshot when writing to a closing bar' {
        Write-ProgressBar -ProgressBar $script:Bar -Activity 'Initial' -PercentComplete 10
        $beforeSnap = $script:Bar.Snapshot
        $script:Bar.Closing = $true

        $warnings = $null
        Write-ProgressBar -ProgressBar $script:Bar -Activity 'After close' -PercentComplete 99 -WarningVariable warnings -WarningAction SilentlyContinue
        @($warnings).Count | Should -Be 1
        ([object]::ReferenceEquals($script:Bar.Snapshot, $beforeSnap)) | Should -BeTrue
        $script:Bar.Snapshot.Activity | Should -BeExactly 'Initial'
    }

    It 'handles null, single, array, pipeline, idempotent double-close, and invalid items in Close-ProgressBar' {
        { Close-ProgressBar -ProgressBar $null } | Should -Not -Throw

        $bar1 = New-ProgressBar
        $bar2 = New-ProgressBar
        $notify1 = [pscustomobject]@{ Count = 0 }
        $notify2 = [pscustomobject]@{ Count = 0 }
        $bar1.NotifyUpdate = { $notify1.Count++ }.GetNewClosure()
        $bar2.NotifyUpdate = { $notify2.Count++ }.GetNewClosure()

        Close-ProgressBar -ProgressBar @($bar1, $null, $bar2)
        $bar1.Closing | Should -BeTrue
        $bar2.Closing | Should -BeTrue
        $notify1.Count | Should -Be 1
        $notify2.Count | Should -Be 1

        # Double-close is idempotent and does not throw.
        { Close-ProgressBar $bar1 } | Should -Not -Throw
        $bar1.Closing | Should -BeTrue

        # Pipeline input closes every bar.
        $bar3 = New-ProgressBar
        $bar4 = New-ProgressBar
        @($bar3, $bar4) | Close-ProgressBar
        $bar3.Closing | Should -BeTrue
        $bar4.Closing | Should -BeTrue

        # Non-IDictionary values throw.
        { Close-ProgressBar -ProgressBar 42 } | Should -Throw
        { Close-ProgressBar -ProgressBar @($bar1, 'invalid') } | Should -Throw
    }
}

Describe 'UI Lifecycle State Machine (MBT)' {
    BeforeEach {
        Mock -ModuleName 'PoshProgressBar' -CommandName 'Test-ProgressBarPlatform' -MockWith { }
        Mock -ModuleName 'PoshProgressBar' -CommandName 'Start-ProgressBarUiRunspace' -MockWith {
            param($SyncHash)
            $null = $SyncHash
        }
    }

    It 'updates IsIndeterminate before PercentCompleteTextBlock.Visibility on the same tick and skips redundant writes' {
        $bar = Initialize-MockUiControl -SyncHash (New-ProgressBar -IsIndeterminate $true)
        $exitState = [pscustomobject]@{ Count = 0 }
        $exitAction = { $exitState.Count++ }.GetNewClosure()

        Write-ProgressBar -ProgressBar $bar -Activity 'Uploading' -PercentComplete 40 -Status 'Chunk 4' -SecondsRemaining 90000 -CurrentOperation 'file.bin'

        InModuleScope -ModuleName 'PoshProgressBar' -Parameters @{ Bar = $bar; ExitAction = $exitAction } {
            param($Bar, $ExitAction)
            Invoke-ProgressBarTick -SyncHash $Bar -ExitThreadAction $ExitAction
        }

        $bar.ProgressBar.IsIndeterminate | Should -BeFalse
        "$($bar.PercentCompleteTextBlock.Visibility)" | Should -Be 'Visible'
        $bar.ProgressBar.Value | Should -Be 40
        $bar.Window.Title | Should -BeExactly 'Uploading'
        $bar.Status.Text | Should -BeExactly 'Chunk 4'
        $bar.TimeRemaining.Text | Should -BeExactly '25:00:00'
        $bar.CurrentOperation.Text | Should -BeExactly 'file.bin'
        $bar.NotifyIcon.TextSetCount | Should -Be 1

        # Second tick with no snapshot change skips all updates (dirty-version skip).
        InModuleScope -ModuleName 'PoshProgressBar' -Parameters @{ Bar = $bar; ExitAction = $exitAction } {
            param($Bar, $ExitAction)
            Invoke-ProgressBarTick -SyncHash $Bar -ExitThreadAction $ExitAction
        }
        $bar.NotifyIcon.TextSetCount | Should -Be 1

        # Update only Status while keeping Activity and PercentComplete unchanged: NotifyIcon.Text assignment skipped.
        Write-ProgressBar -ProgressBar $bar -Activity 'Uploading' -Status 'Chunk 5'
        InModuleScope -ModuleName 'PoshProgressBar' -Parameters @{ Bar = $bar; ExitAction = $exitAction } {
            param($Bar, $ExitAction)
            Invoke-ProgressBarTick -SyncHash $Bar -ExitThreadAction $ExitAction
        }
        $bar.Status.Text | Should -BeExactly 'Chunk 5'
        $bar.NotifyIcon.TextSetCount | Should -Be 1

        # Switching back to indeterminate hides PercentCompleteTextBlock on the same single tick.
        Write-ProgressBar -ProgressBar $bar -Activity 'Finalizing' -IsIndeterminate $true
        InModuleScope -ModuleName 'PoshProgressBar' -Parameters @{ Bar = $bar; ExitAction = $exitAction } {
            param($Bar, $ExitAction)
            Invoke-ProgressBarTick -SyncHash $Bar -ExitThreadAction $ExitAction
        }
        $bar.ProgressBar.IsIndeterminate | Should -BeTrue
        "$($bar.PercentCompleteTextBlock.Visibility)" | Should -Not -Be 'Visible'
        $exitState.Count | Should -Be 0
    }

    It 'updates CircularArc geometry in MaterialDesign Circle mode and toggles indeterminate/determinate' -Skip:(-not $script:IsWindowsHost) {
        $bar = Initialize-MockUiControl -SyncHash (New-ProgressBar -MaterialDesign -Type Circle -Size Medium -Theme Dark -IsIndeterminate $true)
        $exitState = [pscustomobject]@{ Count = 0 }
        $exitAction = { $exitState.Count++ }.GetNewClosure()

        Write-ProgressBar -ProgressBar $bar -Activity 'Circle 25' -PercentComplete 25
        InModuleScope -ModuleName 'PoshProgressBar' -Parameters @{ Bar = $bar; ExitAction = $exitAction } {
            param($Bar, $ExitAction)
            Invoke-ProgressBarTick -SyncHash $Bar -ExitThreadAction $ExitAction
        }
        $bar.ProgressBar.IsIndeterminate | Should -BeFalse
        "$($bar.PercentCompleteTextBlock.Visibility)" | Should -Be 'Visible'
        "$($bar.CircularProgressPath.Visibility)" | Should -Be 'Visible'
        "$($bar.CircularIndeterminatePath.Visibility)" | Should -Be 'Collapsed'
        $point25 = "$($bar.CircularArc.Point)"
        $point25 | Should -Not -BeNullOrEmpty
        $bar.CircularArc.IsLargeArc | Should -BeFalse

        Write-ProgressBar -ProgressBar $bar -Activity 'Circle 75' -PercentComplete 75
        InModuleScope -ModuleName 'PoshProgressBar' -Parameters @{ Bar = $bar; ExitAction = $exitAction } {
            param($Bar, $ExitAction)
            Invoke-ProgressBarTick -SyncHash $Bar -ExitThreadAction $ExitAction
        }
        "$($bar.CircularArc.Point)" | Should -Not -Be $point25
        $bar.CircularArc.IsLargeArc | Should -BeTrue

        Write-ProgressBar -ProgressBar $bar -Activity 'Circle 0' -PercentComplete 0
        InModuleScope -ModuleName 'PoshProgressBar' -Parameters @{ Bar = $bar; ExitAction = $exitAction } {
            param($Bar, $ExitAction)
            Invoke-ProgressBarTick -SyncHash $Bar -ExitThreadAction $ExitAction
        }
        $bar.ProgressBar.Value | Should -Be 0
        $bar.CircularArc.IsLargeArc | Should -BeFalse

        Write-ProgressBar -ProgressBar $bar -Activity 'Circle Indeterminate' -IsIndeterminate $true
        InModuleScope -ModuleName 'PoshProgressBar' -Parameters @{ Bar = $bar; ExitAction = $exitAction } {
            param($Bar, $ExitAction)
            Invoke-ProgressBarTick -SyncHash $Bar -ExitThreadAction $ExitAction
        }
        $bar.ProgressBar.IsIndeterminate | Should -BeTrue
        "$($bar.PercentCompleteTextBlock.Visibility)" | Should -Not -Be 'Visible'
        "$($bar.CircularIndeterminatePath.Visibility)" | Should -Be 'Visible'
        "$($bar.CircularProgressPath.Visibility)" | Should -Be 'Collapsed'
    }

    It 'covers fallback branches for null Snapshot, non-WPF Circle mocks, throwing NotifyUpdate, and coalesced Invoke-ProgressBarNotifyUpdate' {
        # Write-ProgressBar against a plain hashtable without Snapshot initializes Snapshot cleanly.
        $plain = @{ Closing = $false; StateVersion = 0; IsIndeterminate = $true }
        $plain.NotifyUpdate = { throw 'simulated notify error' }
        { Write-ProgressBar -ProgressBar $plain -Activity 'Plain' -PercentComplete 10 } | Should -Not -Throw
        $plain.Snapshot.Version | Should -Be 1
        $plain.Snapshot.PercentComplete | Should -Be 10
        { Close-ProgressBar -ProgressBar $plain } | Should -Not -Throw
        $plain.Closing | Should -BeTrue

        # Invoke-ProgressBarTick handles null Snapshot cleanly.
        $emptyBar = @{ Closing = $false; Snapshot = $null }
        InModuleScope -ModuleName 'PoshProgressBar' -Parameters @{ Bar = $emptyBar } {
            param($Bar)
            Invoke-ProgressBarTick -SyncHash $Bar
            $Bar.Closing | Should -BeFalse
        }

        # Invoke-ProgressBarTick in Circle mode with null BarDiameter and null PercentComplete.
        $circleMock = @{
            Closing                   = $false
            Closed                    = $false
            AppliedVersion            = 0
            BarDiameter               = $null
            Snapshot                  = [pscustomobject]@{
                Version          = 1
                Activity         = 'CircleMock'
                PercentComplete  = $null
                Status           = ''
                SecondsRemaining = $null
                CurrentOperation = ''
                IsIndeterminate  = $false
            }
            Window                    = New-MockWindow
            ProgressBar               = [pscustomobject]@{ IsIndeterminate = $true; Value = 0.0 }
            PercentCompleteTextBlock  = [pscustomobject]@{ Visibility = 'Hidden' }
            Status                    = [pscustomobject]@{ Text = '' }
            TimeRemaining             = [pscustomobject]@{ Text = '' }
            CurrentOperation          = [pscustomobject]@{ Text = '' }
            NotifyIcon                = New-MockNotifyIcon
            CircularArc               = [pscustomobject]@{ Point = $null; Size = $null; IsLargeArc = $false }
            CircularFigure            = [pscustomobject]@{ StartPoint = $null }
            CircularProgressPath      = [pscustomobject]@{ Visibility = 'Collapsed' }
            CircularIndeterminatePath = [pscustomobject]@{ Visibility = 'Visible' }
        }
        InModuleScope -ModuleName 'PoshProgressBar' -Parameters @{ Bar = $circleMock } {
            param($Bar)
            Invoke-ProgressBarTick -SyncHash $Bar
        }
        $circleMock.CircularProgressPath.Visibility | Should -Be 'Visible'
        $circleMock.CircularIndeterminatePath.Visibility | Should -Be 'Collapsed'

        # Invoke-ProgressBarNotifyUpdate dispatches once while gate is held and swallows Dispatcher exceptions.
        $gate = [System.Threading.SemaphoreSlim]::new(1, 1)
        try {
            $mockDisp = [pscustomobject]@{ HasShutdownStarted = $false; InvokeCount = 0; ShouldThrow = $false }
            $mockDisp | Add-Member -MemberType ScriptMethod -Name 'BeginInvoke' -Value {
                param($priority, $action)
                $null = $priority
                $null = $action
                $this.InvokeCount++
                if ($this.ShouldThrow) {
                    throw 'dispatcher stopped'
                }
                return $null
            }
            $notifyHash = @{
                UiDispatcher = $mockDisp
                UiUpdateGate = $gate
                UiTickAction = [System.Action]{ }
            }
            InModuleScope -ModuleName 'PoshProgressBar' -Parameters @{ Hash = $notifyHash } {
                param($Hash)
                Invoke-ProgressBarNotifyUpdate -SyncHash $Hash
                # Second call while gate is acquired is coalesced (skipped).
                Invoke-ProgressBarNotifyUpdate -SyncHash $Hash
            }
            $mockDisp.InvokeCount | Should -Be 1

            [void]$gate.Release()
            $mockDisp.ShouldThrow = $true
            InModuleScope -ModuleName 'PoshProgressBar' -Parameters @{ Hash = $notifyHash } {
                param($Hash)
                Invoke-ProgressBarNotifyUpdate -SyncHash $Hash
                $Hash.UiDispatcher.ShouldThrow | Should -BeTrue
            }
            $mockDisp.InvokeCount | Should -Be 2
        }
        finally {
            $gate.Dispose()
        }
    }

    It 'handles window X close cancel, tray double-click, tray exit, idempotent close, and sibling isolation' {
        $barA = Initialize-MockUiControl -SyncHash (New-ProgressBar)
        $barB = Initialize-MockUiControl -SyncHash (New-ProgressBar)
        $exitA = [pscustomobject]@{ Count = 0 }
        $exitB = [pscustomobject]@{ Count = 0 }
        $actionA = { $exitA.Count++ }.GetNewClosure()
        $actionB = { $exitB.Count++ }.GetNewClosure()

        # Clicking X while open hides window, shows balloon tip, and cancels close.
        $cancelArgs1 = [System.ComponentModel.CancelEventArgs]::new($false)
        InModuleScope -ModuleName 'PoshProgressBar' -Parameters @{ Bar = $barA; CancelArgs = $cancelArgs1 } {
            param($Bar, $CancelArgs)
            Invoke-ProgressBarWindowClosing -SyncHash $Bar -CancelEventArgs $CancelArgs
        }
        $cancelArgs1.Cancel | Should -BeTrue
        $barA.Window.HideCount | Should -Be 1
        $barA.Window.IsVisible | Should -BeFalse
        $barA.NotifyIcon.BalloonTipCount | Should -Be 1

        # Double-clicking tray icon while open restores window.
        InModuleScope -ModuleName 'PoshProgressBar' -Parameters @{ Bar = $barA } {
            param($Bar)
            Invoke-ProgressBarTrayDoubleClick -SyncHash $Bar
        }
        $barA.Window.ShowCount | Should -Be 1
        $barA.Window.IsVisible | Should -BeTrue

        # Tray exit on barA cleans up barA only and leaves sibling barB untouched.
        InModuleScope -ModuleName 'PoshProgressBar' -Parameters @{ Bar = $barA; ExitAction = $actionA } {
            param($Bar, $ExitAction)
            Invoke-ProgressBarTrayExit -SyncHash $Bar -ExitThreadAction $ExitAction
        }
        $barA.Closing | Should -BeTrue
        $barA.Closed | Should -BeTrue
        $barA.Timer.StopCount | Should -Be 1
        $barA.NotifyIcon.Visible | Should -BeFalse
        $barA.NotifyIcon.DisposeCount | Should -Be 1
        $barA.Icon.DisposeCount | Should -Be 1
        $barA.Window.CloseCount | Should -Be 1
        $exitA.Count | Should -Be 1

        # Sibling barB is still open and functional.
        $barB.Closing | Should -BeFalse
        $barB.Closed | Should -BeFalse
        $exitB.Count | Should -Be 0
        Write-ProgressBar -ProgressBar $barB -Activity 'Still alive' -PercentComplete 50
        InModuleScope -ModuleName 'PoshProgressBar' -Parameters @{ Bar = $barB; ExitAction = $actionB } {
            param($Bar, $ExitAction)
            Invoke-ProgressBarTick -SyncHash $Bar -ExitThreadAction $ExitAction
        }
        $barB.Window.Title | Should -BeExactly 'Still alive'

        # Closing window when Closing = $true allows close without cancelling.
        $cancelArgs2 = [System.ComponentModel.CancelEventArgs]::new($false)
        InModuleScope -ModuleName 'PoshProgressBar' -Parameters @{ Bar = $barA; CancelArgs = $cancelArgs2 } {
            param($Bar, $CancelArgs)
            Invoke-ProgressBarWindowClosing -SyncHash $Bar -CancelEventArgs $CancelArgs
        }
        $cancelArgs2.Cancel | Should -BeFalse

        # Double-clicking tray icon after close does nothing.
        InModuleScope -ModuleName 'PoshProgressBar' -Parameters @{ Bar = $barA } {
            param($Bar)
            Invoke-ProgressBarTrayDoubleClick -SyncHash $Bar
        }
        $barA.Window.ShowCount | Should -Be 1

        # Second close tick is strictly idempotent.
        InModuleScope -ModuleName 'PoshProgressBar' -Parameters @{ Bar = $barA; ExitAction = $actionA } {
            param($Bar, $ExitAction)
            Invoke-ProgressBarTick -SyncHash $Bar -ExitThreadAction $ExitAction
        }
        $barA.Timer.StopCount | Should -Be 1
        $barA.NotifyIcon.DisposeCount | Should -Be 1
        $barA.Icon.DisposeCount | Should -Be 1
        $barA.Window.CloseCount | Should -Be 1
        $exitA.Count | Should -Be 1
    }

    It 'satisfies all state-machine invariants across a seeded 120-step randomized MBT trace' {
        $rng = [System.Random]::new(20260417)
        $bar = Initialize-MockUiControl -SyncHash (New-ProgressBar -IsIndeterminate $true)
        $exitState = [pscustomobject]@{ Count = 0 }
        $exitAction = { $exitState.Count++ }.GetNewClosure()

        $model = @{
            Closing          = $false
            Closed           = $false
            Activity         = 'Progress...'
            PercentComplete  = $null
            IsIndeterminate  = $true
            Status           = ''
            SecondsRemaining = $null
            CurrentOperation = ''
            HasWritten       = $false
        }

        for ($step = 1; $step -le 120; $step++) {
            $roll = $rng.Next(0, 100)
            if ($step -eq 105 -and -not $model.Closing) {
                $action = 'CloseApi'
            }
            elseif ($roll -lt 25) {
                $action = 'WriteDeterminate'
            }
            elseif ($roll -lt 40) {
                $action = 'WriteIndeterminate'
            }
            elseif ($roll -lt 55) {
                $action = 'WriteStatusOnly'
            }
            elseif ($roll -lt 75) {
                $action = 'Tick'
            }
            elseif ($roll -lt 88) {
                $action = 'WindowCloseClick'
            }
            elseif ($roll -lt 98) {
                $action = 'TrayDoubleClick'
            }
            else {
                $action = 'TrayExit'
            }

            switch ($action) {
                'WriteDeterminate' {
                    $pct = $rng.Next(0, 101)
                    $act = if ($step % 7 -eq 0) { ('LongActivity_' + ('Z' * 75)) } else { "Step $step" }
                    $sec = if ($step % 5 -eq 0) { 90000 } else { $rng.Next(0, 5000) }
                    $st = "Status $step"
                    $op = "Op $step"
                    Write-ProgressBar -ProgressBar $bar -Activity $act -PercentComplete $pct -Status $st -SecondsRemaining $sec -CurrentOperation $op -WarningAction SilentlyContinue
                    if (-not $model.Closing) {
                        $model.Activity = $act
                        $model.PercentComplete = $pct
                        $model.IsIndeterminate = $false
                        $model.Status = $st
                        $model.SecondsRemaining = $sec
                        $model.CurrentOperation = $op
                        $model.HasWritten = $true
                    }
                }
                'WriteIndeterminate' {
                    $act = "Spinner $step"
                    Write-ProgressBar -ProgressBar $bar -Activity $act -IsIndeterminate $true -WarningAction SilentlyContinue
                    if (-not $model.Closing) {
                        $model.Activity = $act
                        $model.IsIndeterminate = $true
                        $model.HasWritten = $true
                    }
                }
                'WriteStatusOnly' {
                    $st = "StatusOnly $step"
                    Write-ProgressBar -ProgressBar $bar -Activity $model.Activity -Status $st -WarningAction SilentlyContinue
                    if (-not $model.Closing) {
                        $model.Status = $st
                        $model.HasWritten = $true
                    }
                }
                'Tick' {
                    InModuleScope -ModuleName 'PoshProgressBar' -Parameters @{ Bar = $bar; ExitAction = $exitAction } {
                        param($Bar, $ExitAction)
                        Invoke-ProgressBarTick -SyncHash $Bar -ExitThreadAction $ExitAction
                    }
                    if ($model.Closing) {
                        $model.Closed = $true
                    }
                    elseif ($model.HasWritten) {
                        $bar.Window.Title | Should -BeExactly $model.Activity
                        $bar.ProgressBar.IsIndeterminate | Should -Be $model.IsIndeterminate
                        if ($model.IsIndeterminate) {
                            "$($bar.PercentCompleteTextBlock.Visibility)" | Should -Not -Be 'Visible'
                        }
                        else {
                            "$($bar.PercentCompleteTextBlock.Visibility)" | Should -Be 'Visible'
                            $bar.ProgressBar.Value | Should -Be $model.PercentComplete
                        }
                        $bar.Status.Text | Should -BeExactly $model.Status
                        $bar.CurrentOperation.Text | Should -BeExactly $model.CurrentOperation
                        $bar.NotifyIcon.Text.Length | Should -BeLessOrEqual 63
                    }
                }
                'WindowCloseClick' {
                    $cancelArgs = [System.ComponentModel.CancelEventArgs]::new($false)
                    InModuleScope -ModuleName 'PoshProgressBar' -Parameters @{ Bar = $bar; CancelArgs = $cancelArgs } {
                        param($Bar, $CancelArgs)
                        Invoke-ProgressBarWindowClosing -SyncHash $Bar -CancelEventArgs $CancelArgs
                    }
                    $cancelArgs.Cancel | Should -Be (-not $model.Closing)
                }
                'TrayDoubleClick' {
                    $beforeShow = $bar.Window.ShowCount
                    InModuleScope -ModuleName 'PoshProgressBar' -Parameters @{ Bar = $bar } {
                        param($Bar)
                        Invoke-ProgressBarTrayDoubleClick -SyncHash $Bar
                    }
                    if ($model.Closing -or $model.Closed) {
                        $bar.Window.ShowCount | Should -Be $beforeShow
                    }
                    else {
                        $bar.Window.ShowCount | Should -Be ($beforeShow + 1)
                    }
                }
                'CloseApi' {
                    Close-ProgressBar -ProgressBar $bar
                    $model.Closing = $true
                }
                'TrayExit' {
                    InModuleScope -ModuleName 'PoshProgressBar' -Parameters @{ Bar = $bar; ExitAction = $exitAction } {
                        param($Bar, $ExitAction)
                        Invoke-ProgressBarTrayExit -SyncHash $Bar -ExitThreadAction $ExitAction
                    }
                    $model.Closing = $true
                    $model.Closed = $true
                }
            }

            if ($model.Closed) {
                $bar.Closed | Should -BeTrue
                $bar.Timer.StopCount | Should -Be 1
                $bar.Window.CloseCount | Should -Be 1
                $bar.NotifyIcon.DisposeCount | Should -Be 1
                $bar.Icon.DisposeCount | Should -Be 1
                $exitState.Count | Should -Be 1
            }
        }
    }
}

Describe 'New-ProgressBar Orchestration and Platform Checks' {
    Context 'Platform validation' {
        It 'passes Test-ProgressBarPlatform on Windows and throws friendly error on non-Windows' {
            InModuleScope -ModuleName 'PoshProgressBar' -Parameters @{ IsWin = $script:IsWindowsHost } {
                param($IsWin)
                if ($IsWin) {
                    { Test-ProgressBarPlatform } | Should -Not -Throw
                    $cmd = Get-Command -Name 'Test-ProgressBarPlatform'
                    $boolParam = $cmd.Parameters.Values |
                        Where-Object { $_.ParameterType -eq [bool] -or $_.ParameterType -eq [switch] } |
                        Select-Object -First 1
                    if ($null -ne $boolParam) {
                        $splat = @{ $boolParam.Name = $false }
                        { Test-ProgressBarPlatform @splat } | Should -Throw '*Windows*'
                    }
                }
                else {
                    { Test-ProgressBarPlatform } | Should -Throw '*Windows*'
                }
            }
        }

        It 'propagates platform error from New-ProgressBar without starting a runspace' {
            Mock -ModuleName 'PoshProgressBar' -CommandName 'Test-ProgressBarPlatform' -MockWith {
                throw 'PoshProgressBar requires Windows with WPF.'
            }
            Mock -ModuleName 'PoshProgressBar' -CommandName 'Start-ProgressBarUiRunspace' -MockWith {
                param($SyncHash)
                $null = $SyncHash
            }

            { New-ProgressBar } | Should -Throw '*Windows*'
            Should -Invoke -CommandName 'Start-ProgressBarUiRunspace' -ModuleName 'PoshProgressBar' -Times 0 -Exactly -Scope It
        }
    }

    Context 'Parameter sets and optional file validation' {
        BeforeEach {
            Mock -ModuleName 'PoshProgressBar' -CommandName 'Test-ProgressBarPlatform' -MockWith { }
            Mock -ModuleName 'PoshProgressBar' -CommandName 'Start-ProgressBarUiRunspace' -MockWith {
                param($SyncHash)
                $null = $SyncHash
            }
        }

        It 'warns and continues cleanly when IconPath and PicturePath do not exist' {
            $missingIcon = Join-Path -Path $TestDrive -ChildPath 'missing.ico'
            $missingPicture = Join-Path -Path $TestDrive -ChildPath 'missing.png'
            $warnings = $null

            $bar = New-ProgressBar -IconPath $missingIcon -PicturePath $missingPicture -WarningVariable warnings -WarningAction SilentlyContinue
            @($warnings).Count | Should -Be 2
            $bar.XAML | Should -Not -Match 'missing\.ico'
            $bar.XAML | Should -Not -Match '<Image\b'
            Should -Invoke -CommandName 'Start-ProgressBarUiRunspace' -ModuleName 'PoshProgressBar' -Times 1 -Exactly -Scope It
        }

        It 'passes existing IconPath and PicturePath into XAML with zero warnings' {
            $iconFile = Join-Path -Path $TestDrive -ChildPath 'app.ico'
            $pictureFile = Join-Path -Path $TestDrive -ChildPath 'logo.png'
            Set-Content -Path $iconFile -Value 'ico' -Encoding Ascii
            Set-Content -Path $pictureFile -Value 'png' -Encoding Ascii
            $warnings = $null

            $bar = New-ProgressBar -IconPath $iconFile -PicturePath $pictureFile -WarningVariable warnings -WarningAction SilentlyContinue
            @($warnings).Count | Should -Be 0
            [xml]$doc = $bar.XAML
            $doc.Window.Icon | Should -BeExactly $iconFile
            $imgNode = $doc.SelectSingleNode('//*[local-name()="Image"]')
            $imgNode.Source | Should -BeExactly $pictureFile
            Should -Invoke -CommandName 'Start-ProgressBarUiRunspace' -ModuleName 'PoshProgressBar' -Times 1 -Exactly -Scope It
        }

        It 'constructs Standard and MaterialDesign syncHash objects and invokes Start-ProgressBarUiRunspace' {
            $std = New-ProgressBar -Size Small -Topmost $false -ResizeMode CanResize -ShowInTaskbar $false -ShowOnPrimaryMonitor
            $std.Closing | Should -BeFalse
            $std.Snapshot | Should -Not -BeNullOrEmpty
            [xml]$stdDoc = $std.XAML
            $stdDoc.Window.WindowStartupLocation | Should -Be 'Manual'
            $stdDoc.Window.ResizeMode | Should -Be 'CanResize'

            $md = New-ProgressBar -MaterialDesign -Type Circle -PrimaryColor DeepPurple -AccentColor Amber -Size Large -Theme Dark -IsIndeterminate $false
            $md.Closing | Should -BeFalse
            $md.Snapshot | Should -Not -BeNullOrEmpty
            $md.XAML | Should -Not -Match 'MaterialDesignThemes\.Wpf'
            [xml]$mdDoc = $md.XAML
            $mdDoc.SelectSingleNode('//*[@Name="CircularArc" or @*[local-name()="Name"]="CircularArc"]') | Should -Not -BeNullOrEmpty

            Should -Invoke -CommandName 'Start-ProgressBarUiRunspace' -ModuleName 'PoshProgressBar' -Times 2 -Exactly -Scope It
        }
    }
}

Describe 'Windows WPF End-to-End Smoke Tests' {
    It 'runs Standard progress bar end to end with long activity, >24h time, and clean runspace exit' -Skip:(-not $script:IsWindowsHost) {
        $pb = New-ProgressBar -Size Small -Topmost $false -ShowInTaskbar $false
        try {
            Write-ProgressBar -ProgressBar $pb -Activity 'Starting standard smoke test' -PercentComplete 0 -Status 'Init' -CurrentOperation 'Opening'
            Start-Sleep -Milliseconds 150
            Write-ProgressBar -ProgressBar $pb -Activity 'A very long activity description that exceeds fifty characters for tray truncation' -PercentComplete 50 -Status 'Working' -SecondsRemaining 90000 -CurrentOperation 'Halfway'
            Start-Sleep -Milliseconds 300
            Write-ProgressBar -ProgressBar $pb -Activity 'Finished standard smoke test' -PercentComplete 100 -Status 'Done' -SecondsRemaining 0 -CurrentOperation 'Complete'
            Start-Sleep -Milliseconds 150
        }
        finally {
            Close-ProgressBar -ProgressBar $pb
        }

        $deadline = [DateTime]::UtcNow.AddSeconds(5)
        while ([DateTime]::UtcNow -lt $deadline) {
            if ($pb.Closed -eq $true -and $null -ne $pb.Runspace -and $pb.Runspace.RunspaceStateInfo.State -in @('Closed', 'Broken')) {
                break
            }
            Start-Sleep -Milliseconds 50
        }

        $pb.Closed | Should -BeTrue
        $pb.Runspace.RunspaceStateInfo.State | Should -Be 'Closed'
        @($pb.Error).Count | Should -Be 0
    }

    It 'runs MaterialDesign Circle progress bar end to end with sibling isolation' -Skip:(-not $script:IsWindowsHost) {
        $pbCircle = New-ProgressBar -MaterialDesign -Type Circle -PrimaryColor Teal -AccentColor Orange -Theme Dark -Size Small -Topmost $false -ShowInTaskbar $false -ShowOnPrimaryMonitor
        $pbSibling = New-ProgressBar -MaterialDesign -Type Horizontal -PrimaryColor Indigo -AccentColor Pink -Theme Light -Size Small -Topmost $false -ShowInTaskbar $false
        try {
            Write-ProgressBar -ProgressBar $pbCircle -Activity 'Circle indeterminate' -IsIndeterminate $true -Status 'Spinning'
            Write-ProgressBar -ProgressBar $pbSibling -Activity 'Sibling running' -PercentComplete 25 -Status 'Active'
            Start-Sleep -Milliseconds 200
            Write-ProgressBar -ProgressBar $pbCircle -Activity 'Circle determinate with a very long activity name over sixty three characters total' -PercentComplete 50 -SecondsRemaining 90000
            Start-Sleep -Milliseconds 300
            Write-ProgressBar -ProgressBar $pbCircle -Activity 'Circle done' -PercentComplete 100
            Start-Sleep -Milliseconds 150

            # Close only the circle bar; sibling must stay alive (proves ExitThread vs Application::Exit).
            Close-ProgressBar -ProgressBar $pbCircle
            $deadline1 = [DateTime]::UtcNow.AddSeconds(5)
            while ([DateTime]::UtcNow -lt $deadline1) {
                if ($pbCircle.Closed -eq $true -and $null -ne $pbCircle.Runspace -and $pbCircle.Runspace.RunspaceStateInfo.State -in @('Closed', 'Broken')) {
                    break
                }
                Start-Sleep -Milliseconds 50
            }

            $pbCircle.Closed | Should -BeTrue
            $pbCircle.Runspace.RunspaceStateInfo.State | Should -Be 'Closed'
            @($pbCircle.Error).Count | Should -Be 0

            $pbSibling.Closed | Should -Not -BeTrue
            Write-ProgressBar -ProgressBar $pbSibling -Activity 'Sibling still alive after circle closed' -PercentComplete 100 -Status 'Complete'
            Start-Sleep -Milliseconds 200
        }
        finally {
            Close-ProgressBar -ProgressBar @($pbCircle, $pbSibling)
        }

        $deadline2 = [DateTime]::UtcNow.AddSeconds(5)
        while ([DateTime]::UtcNow -lt $deadline2) {
            if ($pbSibling.Closed -eq $true -and $null -ne $pbSibling.Runspace -and $pbSibling.Runspace.RunspaceStateInfo.State -in @('Closed', 'Broken')) {
                break
            }
            Start-Sleep -Milliseconds 50
        }

        $pbSibling.Closed | Should -BeTrue
        $pbSibling.Runspace.RunspaceStateInfo.State | Should -Be 'Closed'
        @($pbSibling.Error).Count | Should -Be 0
    }
}
