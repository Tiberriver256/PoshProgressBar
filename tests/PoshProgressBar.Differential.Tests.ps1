BeforeAll {
    $script:RepoRoot = Split-Path -Path $PSScriptRoot -Parent
    $script:ManifestPath = Join-Path -Path (Join-Path -Path $script:RepoRoot -ChildPath 'PoshProgressBar') -ChildPath 'PoshProgressBar.psd1'
    Import-Module -Name $script:ManifestPath -Force

    $script:Seed = if ($env:POSHPROGRESSBAR_DIFF_SEED) { [int]$env:POSHPROGRESSBAR_DIFF_SEED } else { 20261228 }

    function script:New-DiffString {
        param(
            [Parameter(Mandatory = $true)]
            [System.Random]$Rng,
            [int]$MaxLength = 75
        )

        $alphabet = 'abcXYZ0123456789 _-./\:&<>"''{}()[]'
        $len = $Rng.Next(0, $MaxLength + 1)
        if ($len -eq 0) {
            return ''
        }

        $chars = [char[]]::new($len)
        for ($i = 0; $i -lt $len; $i++) {
            $chars[$i] = $alphabet[$Rng.Next(0, $alphabet.Length)]
        }
        return [string]::new($chars)
    }

    function script:New-ReferenceUiMock {
        $win = [pscustomobject]@{ Title = 'Progress...'; IsVisible = $true; ShowCount = 0; HideCount = 0; CloseCount = 0 }
        $win | Add-Member -MemberType ScriptMethod -Name 'Show' -Value { $this.ShowCount++; $this.IsVisible = $true }
        $win | Add-Member -MemberType ScriptMethod -Name 'Hide' -Value { $this.HideCount++; $this.IsVisible = $false }
        $win | Add-Member -MemberType ScriptMethod -Name 'Close' -Value { $this.CloseCount++; $this.IsVisible = $false }

        $timer = [pscustomobject]@{ StopCount = 0 }
        $timer | Add-Member -MemberType ScriptMethod -Name 'Stop' -Value { $this.StopCount++ }

        $tray = [pscustomobject]@{ Text = ''; Visible = $true; BalloonCount = 0; DisposeCount = 0; BalloonTipTitle = ''; BalloonTipText = '' }
        $tray | Add-Member -MemberType ScriptMethod -Name 'ShowBalloonTip' -Value { param($t); $null = $t; $this.BalloonCount++ }
        $tray | Add-Member -MemberType ScriptMethod -Name 'Dispose' -Value { $this.DisposeCount++ }

        $icon = [pscustomobject]@{ DisposeCount = 0 }
        $icon | Add-Member -MemberType ScriptMethod -Name 'Dispose' -Value { $this.DisposeCount++ }

        return @{
            Window                   = $win
            Timer                    = $timer
            NotifyIcon               = $tray
            Icon                     = $icon
            ProgressBar              = [pscustomobject]@{ IsIndeterminate = $true; Value = 0.0 }
            PercentCompleteTextBlock = [pscustomobject]@{ Visibility = 'Hidden' }
            Status                   = [pscustomobject]@{ Text = '' }
            TimeRemaining            = [pscustomobject]@{ Text = '' }
            CurrentOperation         = [pscustomobject]@{ Text = '' }
        }
    }
}

Describe 'Differential Tests Against Independent Reference Oracles' -Tag 'Differential' {
    It 'matches .NET SecurityElement::Escape plus XAML brace rule across 200 random inputs' {
        $rng = [System.Random]::new($script:Seed + 1)
        $samples = @($null, '', '{', '{Binding X}', 'C:\R&D\"a''b"<c>') + @(
            for ($i = 0; $i -lt 195; $i++) {
                New-DiffString -Rng $rng -MaxLength 80
            }
        )

        InModuleScope -ModuleName 'PoshProgressBar' -Parameters @{ Samples = $samples } {
            param($Samples)
            foreach ($s in $Samples) {
                $actual = ConvertTo-XamlAttributeValue -Value $s
                $oracle = if ([string]::IsNullOrEmpty($s)) {
                    ''
                }
                else {
                    $esc = [System.Security.SecurityElement]::Escape($s)
                    if ($esc.StartsWith('{', [System.StringComparison]::Ordinal)) { '{}' + $esc } else { $esc }
                }
                $actual | Should -BeExactly $oracle
            }
        }
    }

    It 'matches pure integer-division arithmetic oracle for Format-ProgressTimeRemaining across 200 inputs' {
        $rng = [System.Random]::new($script:Seed + 2)
        $samples = @($null, -100, -1, 0, 1, 59, 60, 3599, 3600, 86399, 86400, 90000, 359999, 360000) + @(
            for ($i = 0; $i -lt 186; $i++) {
                $rng.Next(-50, 2000000)
            }
        )

        InModuleScope -ModuleName 'PoshProgressBar' -Parameters @{ Samples = $samples } {
            param($Samples)
            foreach ($sec in $Samples) {
                $actual = Format-ProgressTimeRemaining -SecondsRemaining $sec
                $oracle = if ($null -eq $sec) {
                    ''
                }
                else {
                    $clamped = if ($sec -lt 0) { 0 } else { [int]$sec }
                    $h = [int][Math]::Floor($clamped / 3600)
                    $m = [int][Math]::Floor(($clamped % 3600) / 60)
                    $s = $clamped % 60
                    '{0:D2}:{1:D2}:{2:D2}' -f $h, $m, $s
                }
                $actual | Should -BeExactly $oracle
            }
        }
    }

    It 'matches independent 2D rotation-matrix oracle for Get-CircularArcGeometry across 200 inputs' {
        $rng = [System.Random]::new($script:Seed + 3)
        $cases = @(
            @{ Pct = -10.0; Dia = 100.0; Stroke = 8.0 }
            @{ Pct = 0.0; Dia = 140.0; Stroke = 8.0 }
            @{ Pct = 25.0; Dia = 280.0; Stroke = 8.0 }
            @{ Pct = 50.0; Dia = 560.0; Stroke = 8.0 }
            @{ Pct = 75.0; Dia = 280.0; Stroke = 10.0 }
            @{ Pct = 100.0; Dia = 280.0; Stroke = 8.0 }
            @{ Pct = 125.0; Dia = 280.0; Stroke = 8.0 }
        ) + @(
            for ($i = 0; $i -lt 193; $i++) {
                $d = [double]$rng.Next(40, 800)
                $st = [double]$rng.Next(2, [int]($d / 5))
                $p = ($rng.NextDouble() * 130.0) - 15.0
                @{ Pct = $p; Dia = $d; Stroke = $st }
            }
        )

        InModuleScope -ModuleName 'PoshProgressBar' -Parameters @{ Cases = $cases } {
            param($Cases)
            foreach ($c in $Cases) {
                $actual = Get-CircularArcGeometry -PercentComplete $c.Pct -Diameter $c.Dia -StrokeThickness $c.Stroke

                # Independent reference oracle: rotate vector (0, -R) clockwise by angle theta in screen coordinates (Y down).
                $clamped = [Math]::Max(0.0, [Math]::Min(100.0, $c.Pct))
                $r = ($c.Dia - $c.Stroke) / 2.0
                $cx = $c.Dia / 2.0
                $cy = $c.Dia / 2.0
                $deg = if ($clamped -le 0.0) { 0.0 } elseif ($clamped -ge 100.0) { 359.99 } else { $clamped * 3.6 }
                $theta = $deg * [Math]::PI / 180.0
                # Clockwise rotation of (0, -r) in Y-down screen coordinates: x' = r*sin(theta), y' = -r*cos(theta)
                $oracleEndX = $cx + ($r * [Math]::Sin($theta))
                $oracleEndY = $cy - ($r * [Math]::Cos($theta))
                $oracleLarge = ($deg -gt 180.0)

                ([Math]::Abs($actual.EndX - $oracleEndX)) | Should -BeLessThan 1e-9
                ([Math]::Abs($actual.EndY - $oracleEndY)) | Should -BeLessThan 1e-9
                ([Math]::Abs($actual.SweepAngle - $deg)) | Should -BeLessThan 1e-9
                $actual.IsLargeArc | Should -Be $oracleLarge
            }
        }
    }

    It 'matches an independent pure functional state-machine reducer across 250 randomized operations' {
        Mock -ModuleName 'PoshProgressBar' -CommandName 'Test-ProgressBarPlatform' -MockWith { }
        Mock -ModuleName 'PoshProgressBar' -CommandName 'Start-ProgressBarUiRunspace' -MockWith {
            param($SyncHash)
            $null = $SyncHash
        }

        $bar = New-ProgressBar -IsIndeterminate $true
        $ui = New-ReferenceUiMock
        foreach ($k in $ui.Keys) {
            $bar[$k] = $ui[$k]
        }

        $exitCount = [pscustomobject]@{ Value = 0 }
        $exitAction = { $exitCount.Value++ }.GetNewClosure()

        # Independent pure-data reference state.
        $ref = @{
            Closing          = $false
            Closed           = $false
            Version          = 1
            AppliedVersion   = 0
            Activity         = 'Progress...'
            PercentComplete  = $null
            Status           = ''
            SecondsRemaining = $null
            CurrentOperation = ''
            IsIndeterminate  = $true
            UiTitle          = 'Progress...'
            UiValue          = 0.0
            UiIndeterminate  = $true
            UiPctVis         = 'Hidden'
            UiStatus         = ''
            UiTime           = ''
            UiOp             = ''
            UiVisible        = $true
            ExitCount        = 0
        }

        $rng = [System.Random]::new($script:Seed + 4)

        for ($step = 1; $step -le 250; $step++) {
            $op = if ($step -eq 220 -and -not $ref.Closing) {
                'Close'
            }
            else {
                $r = $rng.Next(0, 100)
                if ($r -lt 35) { 'Write' }
                elseif ($r -lt 70) { 'Tick' }
                elseif ($r -lt 82) { 'WindowClose' }
                elseif ($r -lt 95) { 'TrayDoubleClick' }
                else { 'TrayExit' }
            }

            switch ($op) {
                'Write' {
                    $act = New-DiffString -Rng $rng -MaxLength 85
                    $writeParams = @{ ProgressBar = $bar; Activity = $act; WarningAction = 'SilentlyContinue' }
                    $hasPct = ($rng.Next(0, 2) -eq 1)
                    $pct = $rng.Next(0, 101)
                    $hasStatus = ($rng.Next(0, 2) -eq 1)
                    $st = "S$step"
                    $hasSec = ($rng.Next(0, 2) -eq 1)
                    $sec = $rng.Next(0, 120000)
                    $hasOp = ($rng.Next(0, 2) -eq 1)
                    $curOp = "O$step"
                    $hasInd = ($rng.Next(0, 4) -eq 0)
                    $ind = ($rng.Next(0, 2) -eq 1)

                    if ($hasPct) { $writeParams['PercentComplete'] = $pct }
                    if ($hasStatus) { $writeParams['Status'] = $st }
                    if ($hasSec) { $writeParams['SecondsRemaining'] = $sec }
                    if ($hasOp) { $writeParams['CurrentOperation'] = $curOp }
                    if ($hasInd) { $writeParams['IsIndeterminate'] = $ind }

                    Write-ProgressBar @writeParams

                    if (-not $ref.Closing) {
                        $ref.Version++
                        $ref.Activity = $act
                        if ($hasPct) { $ref.PercentComplete = $pct }
                        if ($hasStatus) { $ref.Status = $st }
                        if ($hasSec) { $ref.SecondsRemaining = $sec }
                        if ($hasOp) { $ref.CurrentOperation = $curOp }
                        if ($hasInd) { $ref.IsIndeterminate = $ind }
                        elseif ($hasPct) { $ref.IsIndeterminate = $false }
                    }
                }
                'Tick' {
                    InModuleScope -ModuleName 'PoshProgressBar' -Parameters @{ Bar = $bar; ExitAction = $exitAction } {
                        param($Bar, $ExitAction)
                        Invoke-ProgressBarTick -SyncHash $Bar -ExitThreadAction $ExitAction
                    }

                    if ($ref.Closing) {
                        if (-not $ref.Closed) {
                            $ref.Closed = $true
                            $ref.UiVisible = $false
                            $ref.ExitCount++
                        }
                    }
                    elseif ($ref.AppliedVersion -ne $ref.Version) {
                        $ref.UiIndeterminate = $ref.IsIndeterminate
                        $ref.UiPctVis = if ($ref.IsIndeterminate) { 'Hidden' } else { 'Visible' }
                        $ref.UiTitle = $ref.Activity
                        if ($null -ne $ref.PercentComplete) { $ref.UiValue = [double]$ref.PercentComplete }
                        $ref.UiStatus = $ref.Status
                        $ref.UiTime = if ($null -eq $ref.SecondsRemaining) {
                            ''
                        }
                        else {
                            $h = [int][Math]::Floor($ref.SecondsRemaining / 3600)
                            $m = [int][Math]::Floor(($ref.SecondsRemaining % 3600) / 60)
                            $s = $ref.SecondsRemaining % 60
                            '{0:D2}:{1:D2}:{2:D2}' -f $h, $m, $s
                        }
                        $ref.UiOp = $ref.CurrentOperation
                        $ref.AppliedVersion = $ref.Version
                    }
                }
                'WindowClose' {
                    $ce = [System.ComponentModel.CancelEventArgs]::new($false)
                    InModuleScope -ModuleName 'PoshProgressBar' -Parameters @{ Bar = $bar; CancelArgs = $ce } {
                        param($Bar, $CancelArgs)
                        Invoke-ProgressBarWindowClosing -SyncHash $Bar -CancelEventArgs $CancelArgs
                    }
                    if (-not $ref.Closing) {
                        $ref.UiVisible = $false
                        $ce.Cancel | Should -BeTrue
                    }
                    else {
                        $ce.Cancel | Should -BeFalse
                    }
                }
                'TrayDoubleClick' {
                    InModuleScope -ModuleName 'PoshProgressBar' -Parameters @{ Bar = $bar } {
                        param($Bar)
                        Invoke-ProgressBarTrayDoubleClick -SyncHash $Bar
                    }
                    if (-not $ref.Closing -and -not $ref.Closed) {
                        $ref.UiVisible = $true
                    }
                }
                'Close' {
                    Close-ProgressBar -ProgressBar $bar
                    $ref.Closing = $true
                }
                'TrayExit' {
                    InModuleScope -ModuleName 'PoshProgressBar' -Parameters @{ Bar = $bar; ExitAction = $exitAction } {
                        param($Bar, $ExitAction)
                        Invoke-ProgressBarTrayExit -SyncHash $Bar -ExitThreadAction $ExitAction
                    }
                    $ref.Closing = $true
                    if (-not $ref.Closed) {
                        $ref.Closed = $true
                        $ref.UiVisible = $false
                        $ref.ExitCount++
                    }
                }
            }

            # Assert complete differential state equivalence after every single step.
            $bar.Closing | Should -Be $ref.Closing -Because "step=$step op=$op"
            $bar.Closed | Should -Be $ref.Closed -Because "step=$step op=$op"
            $bar.Window.Title | Should -BeExactly $ref.UiTitle -Because "step=$step op=$op"
            $bar.Window.IsVisible | Should -Be $ref.UiVisible -Because "step=$step op=$op"
            $bar.ProgressBar.IsIndeterminate | Should -Be $ref.UiIndeterminate -Because "step=$step op=$op"
            $bar.ProgressBar.Value | Should -Be $ref.UiValue -Because "step=$step op=$op"
            $bar.PercentCompleteTextBlock.Visibility | Should -BeExactly $ref.UiPctVis -Because "step=$step op=$op"
            $bar.Status.Text | Should -BeExactly $ref.UiStatus -Because "step=$step op=$op"
            $bar.TimeRemaining.Text | Should -BeExactly $ref.UiTime -Because "step=$step op=$op"
            $bar.CurrentOperation.Text | Should -BeExactly $ref.UiOp -Because "step=$step op=$op"
            $bar.NotifyIcon.Text.Length | Should -BeLessOrEqual 63 -Because "step=$step op=$op"
            $exitCount.Value | Should -Be $ref.ExitCount -Because "step=$step op=$op"
        }
    }

    It 'preserves 100% backward-compatible public parameter contract against v0.134 specification' {
        $newCmd = Get-Command -Name 'New-ProgressBar'
        foreach ($paramName in @('IconPath', 'IsIndeterminate', 'MaterialDesign', 'Type', 'PrimaryColor', 'AccentColor', 'Size', 'Theme', 'Topmost', 'ResizeMode', 'ShowInTaskbar', 'PicturePath', 'ShowOnPrimaryMonitor')) {
            $newCmd.Parameters.ContainsKey($paramName) | Should -BeTrue -Because "New-ProgressBar must preserve -$paramName"
        }

        $writeCmd = Get-Command -Name 'Write-ProgressBar'
        foreach ($paramName in @('ProgressBar', 'Activity', 'PercentComplete', 'Status', 'SecondsRemaining', 'CurrentOperation', 'IsIndeterminate')) {
            $writeCmd.Parameters.ContainsKey($paramName) | Should -BeTrue -Because "Write-ProgressBar must preserve -$paramName"
        }

        $closeCmd = Get-Command -Name 'Close-ProgressBar'
        $closeCmd.Parameters.ContainsKey('ProgressBar') | Should -BeTrue
    }
}
