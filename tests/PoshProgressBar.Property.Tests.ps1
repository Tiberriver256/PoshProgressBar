BeforeAll {
    $script:RepoRoot = Split-Path -Path $PSScriptRoot -Parent
    $script:ManifestPath = Join-Path -Path (Join-Path -Path $script:RepoRoot -ChildPath 'PoshProgressBar') -ChildPath 'PoshProgressBar.psd1'
    Import-Module -Name $script:ManifestPath -Force

    $script:Seed = if ($env:POSHPROGRESSBAR_PBT_SEED) { [int]$env:POSHPROGRESSBAR_PBT_SEED } else { 20261227 }

    function script:New-RandomString {
        param(
            [Parameter(Mandatory = $true)]
            [System.Random]$Rng,
            [int]$MinLength = 0,
            [int]$MaxLength = 80,
            [string]$Alphabet = 'abcXYZ0123456789 _-./\:&<>"''{}()[]!@#$%^*+=?'
        )

        $len = $Rng.Next($MinLength, $MaxLength + 1)
        if ($len -eq 0) {
            return ''
        }

        $chars = [char[]]::new($len)
        for ($i = 0; $i -lt $len; $i++) {
            $chars[$i] = $Alphabet[$Rng.Next(0, $Alphabet.Length)]
        }
        return [string]::new($chars)
    }
}

Describe 'Property-Based Tests (PBT)' -Tag 'Property' {
    It 'round-trips 200 arbitrary strings through ConvertTo-XamlAttributeValue and XML parsing' {
        $rng = [System.Random]::new($script:Seed + 1)
        $cases = for ($i = 0; $i -lt 200; $i++) {
            New-RandomString -Rng $rng -MinLength 0 -MaxLength 90
        }

        InModuleScope -ModuleName 'PoshProgressBar' -Parameters @{ Cases = $cases; Seed = $script:Seed } {
            param($Cases, $Seed)
            $idx = 0
            foreach ($raw in $Cases) {
                $idx++
                $escaped = ConvertTo-XamlAttributeValue -Value $raw
                [xml]$doc = "<Probe Value=`"$escaped`" />"
                $expectedDecoded = if ($raw.StartsWith('{', [System.StringComparison]::Ordinal)) { '{}' + $raw } else { $raw }
                $doc.Probe.Value | Should -BeExactly $expectedDecoded -Because "seed=$Seed case=$idx raw='$raw'"
            }
        }
    }

    It 'never exceeds 63 characters in Format-NotifyIconText across 250 generated activity and percent pairs' {
        $rng = [System.Random]::new($script:Seed + 2)
        $pairs = for ($i = 0; $i -lt 250; $i++) {
            $act = if ($i -eq 0) { $null } else { New-RandomString -Rng $rng -MinLength 0 -MaxLength 220 }
            $pct = if ($rng.Next(0, 5) -eq 0) { $null } else { $rng.Next(0, 101) }
            @{ Activity = $act; Percent = $pct }
        }

        InModuleScope -ModuleName 'PoshProgressBar' -Parameters @{ Pairs = $pairs; Seed = $script:Seed } {
            param($Pairs, $Seed)
            $idx = 0
            foreach ($pair in $Pairs) {
                $idx++
                $result = Format-NotifyIconText -Activity $pair.Activity -PercentComplete $pair.Percent
                $result.Length | Should -BeLessOrEqual 63 -Because "seed=$Seed case=$idx len=$($result.Length)"

                $pctSuffix = if ($null -eq $pair.Percent) { '' } else { "$($pair.Percent)%" }
                $result.EndsWith("`nPercent Complete: $pctSuffix", [System.StringComparison]::Ordinal) | Should -BeTrue -Because "seed=$Seed case=$idx"

                $untruncated = "Activity: $($pair.Activity)`nPercent Complete: $pctSuffix"
                if ($untruncated.Length -le 63) {
                    $result | Should -BeExactly $untruncated -Because "seed=$Seed case=$idx"
                }
                else {
                    $result | Should -Match '\.\.\.' -Because "seed=$Seed case=$idx"
                }
            }
        }
    }

    It 'preserves monotonicity, exact total seconds, and zero 24-hour wrapping across 200 generated durations' {
        $rng = [System.Random]::new($script:Seed + 3)
        $samples = for ($i = 0; $i -lt 200; $i++) {
            $a = $rng.Next(-500, 10000000)
            $b = $rng.Next(-500, 10000000)
            @{ Lo = [Math]::Min($a, $b); Hi = [Math]::Max($a, $b) }
        }

        InModuleScope -ModuleName 'PoshProgressBar' -Parameters @{ Samples = $samples; Seed = $script:Seed } {
            param($Samples, $Seed)
            $idx = 0
            foreach ($sample in $Samples) {
                $idx++
                foreach ($sec in @($sample.Lo, $sample.Hi)) {
                    $formatted = Format-ProgressTimeRemaining -SecondsRemaining $sec
                    $formatted | Should -Match '^\d{2,}:\d{2}:\d{2}$' -Because "seed=$Seed case=$idx sec=$sec"
                    $parts = $formatted.Split(':')
                    $reconstructed = ([long]$parts[0] * 3600L) + ([long]$parts[1] * 60L) + [long]$parts[2]
                    $expectedSec = [long][Math]::Max(0, $sec)
                    $reconstructed | Should -Be $expectedSec -Because "seed=$Seed case=$idx sec=$sec formatted=$formatted"
                    ([int]$parts[1]) | Should -BeLessThan 60
                    ([int]$parts[2]) | Should -BeLessThan 60
                }
            }
        }
    }

    It 'preserves circle radius, sweep monotonicity, and large-arc predicate across 200 generated geometries' {
        $rng = [System.Random]::new($script:Seed + 4)
        $trials = for ($i = 0; $i -lt 200; $i++) {
            $diameter = [double]$rng.Next(24, 1200)
            $stroke = [double]$rng.Next(1, [Math]::Max(2, [int]($diameter / 4)))
            $p1 = ($rng.NextDouble() * 140.0) - 20.0
            $p2 = ($rng.NextDouble() * 140.0) - 20.0
            @{
                Diameter = $diameter
                Stroke   = $stroke
                LoPct    = [Math]::Min($p1, $p2)
                HiPct    = [Math]::Max($p1, $p2)
            }
        }

        InModuleScope -ModuleName 'PoshProgressBar' -Parameters @{ Trials = $trials; Seed = $script:Seed } {
            param($Trials, $Seed)
            $idx = 0
            foreach ($trial in $Trials) {
                $idx++
                $gLo = Get-CircularArcGeometry -PercentComplete $trial.LoPct -Diameter $trial.Diameter -StrokeThickness $trial.Stroke
                $gHi = Get-CircularArcGeometry -PercentComplete $trial.HiPct -Diameter $trial.Diameter -StrokeThickness $trial.Stroke

                $gHi.SweepAngle | Should -BeGreaterOrEqual $gLo.SweepAngle -Because "seed=$Seed case=$idx"

                foreach ($g in @($gLo, $gHi)) {
                    $g.SweepAngle | Should -BeGreaterOrEqual 0.0
                    $g.SweepAngle | Should -BeLessOrEqual 359.99
                    $g.IsLargeArc | Should -Be ($g.SweepAngle -gt 180.0) -Because "seed=$Seed case=$idx"
                    $dx = $g.EndX - $g.Center
                    $dy = $g.EndY - $g.Center
                    $dist = [Math]::Sqrt(($dx * $dx) + ($dy * $dy))
                    ([Math]::Abs($dist - $g.Radius)) | Should -BeLessThan 1e-6 -Because "seed=$Seed case=$idx"
                    ([Math]::Abs($g.StartX - $g.Center)) | Should -BeLessThan 1e-9
                    ([Math]::Abs($g.StartY - ($g.Center - $g.Radius))) | Should -BeLessThan 1e-9
                }
            }
        }
    }

    It 'keeps primary-monitor window position inside work area bounds across 200 generated monitor layouts' {
        $rng = [System.Random]::new($script:Seed + 5)
        $layouts = for ($i = 0; $i -lt 200; $i++) {
            @{
                Left   = [double]$rng.Next(-3840, 3840)
                Top    = [double]$rng.Next(-2160, 2160)
                Width  = [double]$rng.Next(640, 5120)
                Height = [double]$rng.Next(480, 2880)
                WinW   = [double]$rng.Next(100, 2000)
                WinH   = [double]$rng.Next(80, 1200)
            }
        }

        InModuleScope -ModuleName 'PoshProgressBar' -Parameters @{ Layouts = $layouts; Seed = $script:Seed } {
            param($Layouts, $Seed)
            $idx = 0
            foreach ($l in $Layouts) {
                $idx++
                $pos = Get-PrimaryMonitorWindowPosition `
                    -WorkAreaLeft $l.Left `
                    -WorkAreaTop $l.Top `
                    -WorkAreaWidth $l.Width `
                    -WorkAreaHeight $l.Height `
                    -WindowWidth $l.WinW `
                    -WindowHeight $l.WinH

                $pos.Left | Should -BeGreaterOrEqual $l.Left -Because "seed=$Seed case=$idx"
                $pos.Top | Should -BeGreaterOrEqual $l.Top -Because "seed=$Seed case=$idx"

                if ($l.WinW -le $l.Width) {
                    ($pos.Left + $l.WinW) | Should -BeLessOrEqual ($l.Left + $l.Width + 1.0) -Because "seed=$Seed case=$idx"
                    $leftMargin = $pos.Left - $l.Left
                    $rightMargin = ($l.Left + $l.Width) - ($pos.Left + $l.WinW)
                    ([Math]::Abs($leftMargin - $rightMargin)) | Should -BeLessOrEqual 1.0 -Because "seed=$Seed case=$idx"
                }

                if ($l.WinH -le $l.Height) {
                    ($pos.Top + $l.WinH) | Should -BeLessOrEqual ($l.Top + $l.Height + 1.0) -Because "seed=$Seed case=$idx"
                }
            }
        }
    }

    It 'generates valid, dependency-free, non-overlapping XAML across 100 randomized parameter combinations' {
        $rng = [System.Random]::new($script:Seed + 6)
        $primaries = @('Red', 'Pink', 'Purple', 'DeepPurple', 'Indigo', 'Blue', 'LightBlue', 'Cyan', 'Teal', 'Green', 'LightGreen', 'Lime', 'Yellow', 'Amber', 'Orange', 'DeepOrange', 'Brown', 'Grey', 'BlueGrey')
        $accents = @('Red', 'Pink', 'Purple', 'DeepPurple', 'Indigo', 'Blue', 'LightBlue', 'Cyan', 'Teal', 'Green', 'LightGreen', 'Lime', 'Yellow', 'Amber', 'Orange', 'DeepOrange')
        $types = @('Circle', 'Horizontal', 'Vertical')
        $sizes = @('Small', 'Medium', 'Large')
        $themes = @('Dark', 'Light')
        $resizes = @('NoResize', 'CanMinimize', 'CanResize', 'CanResizeWithGrip')

        $combos = for ($i = 0; $i -lt 100; $i++) {
            $hasPic = ($rng.Next(0, 2) -eq 1)
            $hasIcon = ($rng.Next(0, 2) -eq 1)
            @{
                MaterialDesign       = ($rng.Next(0, 2) -eq 1)
                Type                 = $types[$rng.Next(0, $types.Length)]
                PrimaryColor         = $primaries[$rng.Next(0, $primaries.Length)]
                AccentColor          = $accents[$rng.Next(0, $accents.Length)]
                Size                 = $sizes[$rng.Next(0, $sizes.Length)]
                Theme                = $themes[$rng.Next(0, $themes.Length)]
                ResizeMode           = $resizes[$rng.Next(0, $resizes.Length)]
                Topmost              = ($rng.Next(0, 2) -eq 1)
                ShowInTaskbar        = ($rng.Next(0, 2) -eq 1)
                IsIndeterminate      = ($rng.Next(0, 2) -eq 1)
                ShowOnPrimaryMonitor = ($rng.Next(0, 2) -eq 1)
                PicturePath          = if ($hasPic) { New-RandomString -Rng $rng -MinLength 5 -MaxLength 40 } else { '' }
                IconPath             = if ($hasIcon) { New-RandomString -Rng $rng -MinLength 5 -MaxLength 40 } else { '' }
            }
        }

        InModuleScope -ModuleName 'PoshProgressBar' -Parameters @{ Combos = $combos; Seed = $script:Seed } {
            param($Combos, $Seed)
            $sizeMap = @{ Small = 140; Medium = 280; Large = 560 }
            $idx = 0
            foreach ($c in $Combos) {
                $idx++
                $xaml = New-ProgressBarXaml `
                    -IconPath $c.IconPath `
                    -IsIndeterminate $c.IsIndeterminate `
                    -MaterialDesign:$c.MaterialDesign `
                    -Type $c.Type `
                    -PrimaryColor $c.PrimaryColor `
                    -AccentColor $c.AccentColor `
                    -Size $c.Size `
                    -Theme $c.Theme `
                    -Topmost $c.Topmost `
                    -ResizeMode $c.ResizeMode `
                    -ShowInTaskbar $c.ShowInTaskbar `
                    -PicturePath $c.PicturePath `
                    -ShowOnPrimaryMonitor:$c.ShowOnPrimaryMonitor

                $xaml | Should -Not -Match 'pack://application' -Because "seed=$Seed case=$idx"
                [xml]$doc = $xaml
                $doc.Window.ResizeMode | Should -BeExactly $c.ResizeMode

                if ($c.PicturePath) {
                    $img = $doc.SelectSingleNode('//*[local-name()="Image"]')
                    $img.GetAttribute('Grid.Column') | Should -Be '0' -Because "seed=$Seed case=$idx"

                    $pb = $doc.SelectSingleNode('//*[@Name="ProgressBar" or @*[local-name()="Name"]="ProgressBar"]')
                    $cur = $pb
                    $inCol1 = $false
                    while ($null -ne $cur -and $cur.LocalName -ne 'Window') {
                        if ($cur.GetAttribute('Grid.Column') -eq '1') {
                            $inCol1 = $true
                            break
                        }
                        $cur = $cur.ParentNode
                    }
                    $inCol1 | Should -BeTrue -Because "seed=$Seed case=$idx"

                    $barWidth = $sizeMap[$c.Size]
                    ([double]$doc.Window.Width) | Should -BeGreaterOrEqual ($barWidth + 150) -Because "seed=$Seed case=$idx"
                }
            }
        }
    }

    It 'maintains strict snapshot immutability and field preservation across 150 randomized Write-ProgressBar calls' {
        Mock -ModuleName 'PoshProgressBar' -CommandName 'Test-ProgressBarPlatform' -MockWith { }
        Mock -ModuleName 'PoshProgressBar' -CommandName 'Start-ProgressBarUiRunspace' -MockWith {
            param($SyncHash)
            $null = $SyncHash
        }

        $rng = [System.Random]::new($script:Seed + 7)
        $bar = New-ProgressBar -IsIndeterminate $true
        $history = [System.Collections.Generic.List[object]]::new()

        $expected = @{
            Version          = 1
            Activity         = 'Progress...'
            PercentComplete  = $null
            Status           = ''
            SecondsRemaining = $null
            CurrentOperation = ''
            IsIndeterminate  = $true
        }

        for ($step = 1; $step -le 150; $step++) {
            $act = New-RandomString -Rng $rng -MinLength 0 -MaxLength 60
            $params = @{ ProgressBar = $bar; Activity = $act }
            $expected.Activity = $act
            $expected.Version++

            $hasPct = ($rng.Next(0, 2) -eq 1)
            if ($hasPct) {
                $pct = $rng.Next(0, 101)
                $params['PercentComplete'] = $pct
                $expected.PercentComplete = $pct
            }
            if ($rng.Next(0, 2) -eq 1) {
                $st = New-RandomString -Rng $rng -MinLength 0 -MaxLength 40
                $params['Status'] = $st
                $expected.Status = $st
            }
            if ($rng.Next(0, 2) -eq 1) {
                $sec = $rng.Next(0, 200000)
                $params['SecondsRemaining'] = $sec
                $expected.SecondsRemaining = $sec
            }
            if ($rng.Next(0, 2) -eq 1) {
                $op = New-RandomString -Rng $rng -MinLength 0 -MaxLength 40
                $params['CurrentOperation'] = $op
                $expected.CurrentOperation = $op
            }
            if ($rng.Next(0, 3) -eq 0) {
                $ind = ($rng.Next(0, 2) -eq 1)
                $params['IsIndeterminate'] = $ind
                $expected.IsIndeterminate = $ind
            }
            elseif ($hasPct) {
                $expected.IsIndeterminate = $false
            }

            Write-ProgressBar @params

            $snap = $bar.Snapshot
            $snap.Version | Should -Be $expected.Version
            $snap.Activity | Should -BeExactly $expected.Activity
            $snap.PercentComplete | Should -Be $expected.PercentComplete
            $snap.Status | Should -BeExactly $expected.Status
            $snap.SecondsRemaining | Should -Be $expected.SecondsRemaining
            $snap.CurrentOperation | Should -BeExactly $expected.CurrentOperation
            $snap.IsIndeterminate | Should -Be $expected.IsIndeterminate

            $history.Add(@{ Ref = $snap; Version = $snap.Version; Activity = $snap.Activity })
        }

        # Verify no earlier snapshot object was mutated in place by later writes.
        foreach ($entry in $history) {
            $entry.Ref.Version | Should -Be $entry.Version
            $entry.Ref.Activity | Should -BeExactly $entry.Activity
        }

        # Closing freezes Snapshot against all further writes.
        $finalSnap = $bar.Snapshot
        Close-ProgressBar -ProgressBar $bar
        Write-ProgressBar -ProgressBar $bar -Activity 'Ignored' -PercentComplete 50 -WarningAction SilentlyContinue
        ([object]::ReferenceEquals($bar.Snapshot, $finalSnap)) | Should -BeTrue
    }
}
