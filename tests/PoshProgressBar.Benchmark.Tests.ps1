BeforeDiscovery {
    $script:IsWindowsHost = ($PSVersionTable.PSEdition -eq 'Desktop') -or [bool]$IsWindows
}

BeforeAll {
    $script:RepoRoot = Split-Path -Path $PSScriptRoot -Parent
    $script:ManifestPath = Join-Path -Path (Join-Path -Path $script:RepoRoot -ChildPath 'PoshProgressBar') -ChildPath 'PoshProgressBar.psd1'
    $script:IsWindowsHost = ($PSVersionTable.PSEdition -eq 'Desktop') -or [bool]$IsWindows
    Import-Module -Name $script:ManifestPath -Force

    $script:Benchmarks = [System.Collections.Generic.List[object]]::new()

    function script:Measure-BenchmarkDuration {
        param(
            [Parameter(Mandatory = $true)]
            [string]$Name,
            [Parameter(Mandatory = $true)]
            [int]$Operations,
            [Parameter(Mandatory = $true)]
            [scriptblock]$Action,
            [int]$Runs = 7
        )

        # Warmup run (discarded).
        & $Action

        $samples = [System.Collections.Generic.List[double]]::new()
        for ($r = 0; $r -lt $Runs; $r++) {
            $sw = [System.Diagnostics.Stopwatch]::StartNew()
            & $Action
            $sw.Stop()
            $samples.Add($sw.Elapsed.TotalMilliseconds)
        }

        $sorted = @($samples | Sort-Object)
        $mid = [int][Math]::Floor($sorted.Count / 2)
        $median = [Math]::Round($sorted[$mid], 3)
        $minVal = [Math]::Round($sorted[0], 3)
        $maxVal = [Math]::Round($sorted[$sorted.Count - 1], 3)
        $usPerOp = [Math]::Round(($median * 1000.0) / $Operations, 2)

        $entry = [pscustomobject]@{
            Name       = $Name
            Edition    = $PSVersionTable.PSEdition
            PSVersion  = $PSVersionTable.PSVersion.ToString()
            Runs       = $Runs
            Operations = $Operations
            MedianMs   = $median
            MinMs      = $minVal
            MaxMs      = $maxVal
            UsPerOp    = $usPerOp
        }
        $script:Benchmarks.Add($entry)
        return $entry
    }
}

AfterAll {
    $outDir = Join-Path -Path $script:RepoRoot -ChildPath 'test-results'
    if (Test-Path -Path $outDir -PathType Container) {
        $tag = if ($PSVersionTable.PSEdition -eq 'Desktop') { 'winps51' } else { 'pwsh7' }
        $outPath = Join-Path -Path $outDir -ChildPath "benchmarks-$tag.json"
        $script:Benchmarks | ConvertTo-Json -Depth 4 | Set-Content -Path $outPath -Encoding UTF8
    }
}

Describe 'Performance Profiling and Benchmark Tests' -Tag 'Benchmark' {
    It 'benchmarks Write-ProgressBar throughput (1,000 updates) with guarded Write-Verbose' {
        Mock -ModuleName 'PoshProgressBar' -CommandName 'Test-ProgressBarPlatform' -MockWith { }
        Mock -ModuleName 'PoshProgressBar' -CommandName 'Start-ProgressBarUiRunspace' -MockWith {
            param($SyncHash)
            $null = $SyncHash
        }

        $bar = New-ProgressBar -IsIndeterminate $true
        $result = Measure-BenchmarkDuration -Name 'Write-ProgressBar (1000 calls)' -Operations 1000 -Runs 7 -Action {
            for ($i = 0; $i -lt 1000; $i++) {
                Write-ProgressBar -ProgressBar $bar -Activity 'Benchmark' -PercentComplete ($i % 101) -Status "Item $i" -SecondsRemaining (1000 - $i) -CurrentOperation "Op $i"
            }
        }

        # Work verification and generous CI-safe regression budget.
        $bar.Snapshot.PercentComplete | Should -Be 90
        $bar.Snapshot.Status | Should -BeExactly 'Item 999'
        $result.MedianMs | Should -BeLessThan 2500
    }

    It 'verifies idle dirty-version ticks skip redundant UI work and beat active ticks' {
        $idleCount = [pscustomobject]@{ TraySets = 0 }
        $activeCount = [pscustomobject]@{ TraySets = 0 }

        $makeTray = {
            param($counter)
            $t = [pscustomobject]@{ _text = ''; Counter = $counter }
            $t | Add-Member -MemberType ScriptProperty -Name 'Text' -Value { $this._text } -SecondValue {
                param($v)
                $this._text = $v
                $this.Counter.TraySets++
            }
            return $t
        }

        $idleHash = [hashtable]::Synchronized(@{
                Closing                  = $false
                Closed                   = $false
                AppliedVersion           = 1
                LastNotifyIconText       = "Activity: Idle`nPercent Complete: 50%"
                Snapshot                 = @{ Version = 1; Activity = 'Idle'; PercentComplete = 50; Status = 'S'; SecondsRemaining = 120; CurrentOperation = 'O'; IsIndeterminate = $false }
                Window                   = [pscustomobject]@{ Title = 'Idle' }
                ProgressBar              = [pscustomobject]@{ IsIndeterminate = $false; Value = 50.0 }
                PercentCompleteTextBlock = [pscustomobject]@{ Visibility = 'Visible' }
                Status                   = [pscustomobject]@{ Text = 'S' }
                TimeRemaining            = [pscustomobject]@{ Text = '00:02:00' }
                CurrentOperation         = [pscustomobject]@{ Text = 'O' }
                NotifyIcon               = (& $makeTray $idleCount)
            })

        $activeHash = [hashtable]::Synchronized(@{
                Closing                  = $false
                Closed                   = $false
                AppliedVersion           = 0
                LastNotifyIconText       = ''
                Snapshot                 = @{ Version = 1; Activity = 'Active'; PercentComplete = 50; Status = 'S'; SecondsRemaining = 120; CurrentOperation = 'O'; IsIndeterminate = $false }
                Window                   = [pscustomobject]@{ Title = '' }
                ProgressBar              = [pscustomobject]@{ IsIndeterminate = $true; Value = 0.0 }
                PercentCompleteTextBlock = [pscustomobject]@{ Visibility = 'Hidden' }
                Status                   = [pscustomobject]@{ Text = '' }
                TimeRemaining            = [pscustomobject]@{ Text = '' }
                CurrentOperation         = [pscustomobject]@{ Text = '' }
                NotifyIcon               = (& $makeTray $activeCount)
            })

        $idleBench = Measure-BenchmarkDuration -Name 'Invoke-ProgressBarTick idle skip (1000 ticks)' -Operations 1000 -Runs 7 -Action {
            InModuleScope -ModuleName 'PoshProgressBar' -Parameters @{ Hash = $idleHash } {
                param($Hash)
                for ($i = 0; $i -lt 1000; $i++) {
                    Invoke-ProgressBarTick -SyncHash $Hash
                }
            }
        }

        $activeBench = Measure-BenchmarkDuration -Name 'Invoke-ProgressBarTick active (1000 ticks)' -Operations 1000 -Runs 7 -Action {
            InModuleScope -ModuleName 'PoshProgressBar' -Parameters @{ Hash = $activeHash } {
                param($Hash)
                for ($i = 1; $i -le 1000; $i++) {
                    $Hash.Snapshot = @{ Version = ($Hash.AppliedVersion + 1); Activity = 'Active'; PercentComplete = ($i % 101); Status = "S$i"; SecondsRemaining = $i; CurrentOperation = "O$i"; IsIndeterminate = $false }
                    Invoke-ProgressBarTick -SyncHash $Hash
                }
            }
        }

        # Structural causal invariant: idle ticks perform zero NotifyIcon IPC sets and run strictly faster than active ticks.
        $idleCount.TraySets | Should -Be 0
        $activeCount.TraySets | Should -BeGreaterThan 0
        $idleBench.MedianMs | Should -BeLessThan $activeBench.MedianMs
    }

    It 'benchmarks pure-WPF XAML generation (100 MaterialDesign Circle windows) and geometry math (1,000 arcs)' {
        $xamlBench = Measure-BenchmarkDuration -Name 'New-ProgressBarXaml MaterialDesign Circle (100 calls)' -Operations 100 -Runs 7 -Action {
            InModuleScope -ModuleName 'PoshProgressBar' {
                $last = ''
                for ($i = 0; $i -lt 100; $i++) {
                    $last = New-ProgressBarXaml -MaterialDesign -Type Circle -PrimaryColor DeepPurple -AccentColor Amber -Theme Dark -Size Medium -PicturePath 'C:\R&D\logo.png' -ShowOnPrimaryMonitor
                }
                if ($last.Length -lt 500) {
                    throw 'Unexpected XAML output'
                }
            }
        }

        $arcBench = Measure-BenchmarkDuration -Name 'Get-CircularArcGeometry (1000 calls)' -Operations 1000 -Runs 7 -Action {
            InModuleScope -ModuleName 'PoshProgressBar' {
                $lastAngle = -1.0
                for ($i = 0; $i -lt 1000; $i++) {
                    $g = Get-CircularArcGeometry -PercentComplete ($i % 101) -Diameter 280 -StrokeThickness 8
                    $lastAngle = $g.SweepAngle
                }
                if ($lastAngle -lt 0) {
                    throw 'Unexpected arc angle'
                }
            }
        }

        $xamlBench.MedianMs | Should -BeLessThan 2500
        $arcBench.MedianMs | Should -BeLessThan 1500
    }

    It 'benchmarks CreateDefault2 runspace startup and verifies zero event-subscriber leaks on Windows' -Skip:(-not $script:IsWindowsHost) {
        $rsBench = Measure-BenchmarkDuration -Name 'InitialSessionState.CreateDefault2 Open/Close (5 runspaces)' -Operations 5 -Runs 5 -Action {
            for ($i = 0; $i -lt 5; $i++) {
                $iss = [System.Management.Automation.Runspaces.InitialSessionState]::CreateDefault2()
                $rs = [System.Management.Automation.Runspaces.RunspaceFactory]::CreateRunspace($iss)
                $rs.Open()
                $rs.Close()
                $rs.Dispose()
            }
        }
        $rsBench.MedianMs | Should -BeLessThan 5000

        $subsBefore = @(Get-EventSubscriber).Count
        $pb = New-ProgressBar -Size Small -Topmost $false -ShowInTaskbar $false
        Write-ProgressBar -ProgressBar $pb -Activity 'Leak check' -PercentComplete 100
        Start-Sleep -Milliseconds 150
        Close-ProgressBar -ProgressBar $pb

        $deadline = [DateTime]::UtcNow.AddSeconds(5)
        while ([DateTime]::UtcNow -lt $deadline -and $pb.Runspace.RunspaceStateInfo.State -ne 'Closed') {
            Start-Sleep -Milliseconds 50
        }

        $pb.Runspace.RunspaceStateInfo.State | Should -Be 'Closed'
        @(Get-EventSubscriber).Count | Should -Be $subsBefore
    }
}
