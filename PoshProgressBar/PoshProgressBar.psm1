$script:BarSizeMap = @{
    Small  = 140
    Medium = 280
    Large  = 560
}

$script:MaterialPrimaryPalette = @{
    Red        = @{ Primary = '#F44336'; PrimaryTrack = '#FFCDD2' }
    Pink       = @{ Primary = '#E91E63'; PrimaryTrack = '#F8BBD0' }
    Purple     = @{ Primary = '#9C27B0'; PrimaryTrack = '#E1BEE7' }
    DeepPurple = @{ Primary = '#673AB7'; PrimaryTrack = '#D1C4E9' }
    Indigo     = @{ Primary = '#3F51B5'; PrimaryTrack = '#C5CAE9' }
    Blue       = @{ Primary = '#2196F3'; PrimaryTrack = '#BBDEFB' }
    LightBlue  = @{ Primary = '#03A9F4'; PrimaryTrack = '#B3E5FC' }
    Cyan       = @{ Primary = '#00BCD4'; PrimaryTrack = '#B2EBF2' }
    Teal       = @{ Primary = '#009688'; PrimaryTrack = '#B2DFDB' }
    Green      = @{ Primary = '#4CAF50'; PrimaryTrack = '#C8E6C9' }
    LightGreen = @{ Primary = '#8BC34A'; PrimaryTrack = '#DCEDC8' }
    Lime       = @{ Primary = '#CDDC39'; PrimaryTrack = '#F0F4C3' }
    Yellow     = @{ Primary = '#FFEB3B'; PrimaryTrack = '#FFF9C4' }
    Amber      = @{ Primary = '#FFC107'; PrimaryTrack = '#FFECB3' }
    Orange     = @{ Primary = '#FF9800'; PrimaryTrack = '#FFE0B2' }
    DeepOrange = @{ Primary = '#FF5722'; PrimaryTrack = '#FFCCBC' }
    Brown      = @{ Primary = '#795548'; PrimaryTrack = '#D7CCC8' }
    Grey       = @{ Primary = '#9E9E9E'; PrimaryTrack = '#F5F5F5' }
    BlueGrey   = @{ Primary = '#607D8B'; PrimaryTrack = '#CFD8DC' }
}

$script:MaterialAccentPalette = @{
    Red        = '#FF5252'
    Pink       = '#FF4081'
    Purple     = '#E040FB'
    DeepPurple = '#7C4DFF'
    Indigo     = '#536DFE'
    Blue       = '#448AFF'
    LightBlue  = '#40C4FF'
    Cyan       = '#18FFFF'
    Teal       = '#64FFDA'
    Green      = '#69F0AE'
    LightGreen = '#B2FF59'
    Lime       = '#EEFF41'
    Yellow     = '#FFFF00'
    Amber      = '#FFD740'
    Orange     = '#FFAB40'
    DeepOrange = '#FF6E40'
}

$script:MaterialThemePalette = @{
    Light = @{
        Background       = '#FAFAFA'
        Foreground       = '#212121'
        SubtleForeground = '#616161'
    }
    Dark  = @{
        Background       = '#303030'
        Foreground       = '#FFFFFF'
        SubtleForeground = '#BDBDBD'
    }
}

function ConvertTo-XamlAttributeValue {
    [CmdletBinding()]
    param(
        [AllowNull()]
        [string]$Value
    )

    if ([string]::IsNullOrEmpty($Value)) {
        return ''
    }

    $escaped = $Value.
        Replace('&', '&amp;').
        Replace('<', '&lt;').
        Replace('>', '&gt;').
        Replace('"', '&quot;').
        Replace("'", '&apos;')

    if ($escaped.StartsWith('{', [System.StringComparison]::Ordinal)) {
        return '{}' + $escaped
    }

    return $escaped
}

function Get-MaterialDesignPalette {
    [CmdletBinding()]
    param(
        [string]$PrimaryColor = 'Blue',
        [string]$AccentColor = 'LightBlue',
        [string]$Theme = 'Light'
    )

    $primary = if ($script:MaterialPrimaryPalette.ContainsKey($PrimaryColor)) { $script:MaterialPrimaryPalette[$PrimaryColor] } else { $script:MaterialPrimaryPalette['Blue'] }
    $accent = if ($script:MaterialAccentPalette.ContainsKey($AccentColor)) { $script:MaterialAccentPalette[$AccentColor] } else { $script:MaterialAccentPalette['LightBlue'] }
    $themeColors = if ($script:MaterialThemePalette.ContainsKey($Theme)) { $script:MaterialThemePalette[$Theme] } else { $script:MaterialThemePalette['Light'] }

    return @{
        Primary          = $primary.Primary
        PrimaryTrack     = $primary.PrimaryTrack
        Accent           = $accent
        Background       = $themeColors.Background
        Foreground       = $themeColors.Foreground
        SubtleForeground = $themeColors.SubtleForeground
    }
}

function Get-CircularArcGeometry {
    [CmdletBinding()]
    param(
        [double]$PercentComplete,
        [double]$Diameter,
        [double]$StrokeThickness = 8
    )

    $clamped = [Math]::Max(0.0, [Math]::Min(100.0, $PercentComplete))
    $radius = ($Diameter - $StrokeThickness) / 2.0
    $center = $Diameter / 2.0
    $startX = $center
    $startY = $center - $radius

    if ($clamped -le 0.0) {
        return [pscustomobject]@{
            Radius     = $radius
            Center     = $center
            StartX     = $startX
            StartY     = $startY
            EndX       = $startX
            EndY       = $startY
            IsLargeArc = $false
            SweepAngle = 0.0
        }
    }

    # WPF ArcSegment collapses when start and end coincide at 360 degrees.
    $sweepAngle = if ($clamped -ge 100.0) { 359.99 } else { $clamped * 3.6 }
    $radians = ($sweepAngle - 90.0) * [Math]::PI / 180.0
    $endX = $center + ($radius * [Math]::Cos($radians))
    $endY = $center + ($radius * [Math]::Sin($radians))

    return [pscustomobject]@{
        Radius     = $radius
        Center     = $center
        StartX     = $startX
        StartY     = $startY
        EndX       = $endX
        EndY       = $endY
        IsLargeArc = ($sweepAngle -gt 180.0)
        SweepAngle = $sweepAngle
    }
}

function Format-ProgressTimeRemaining {
    [CmdletBinding()]
    param(
        [AllowNull()]
        [object]$SecondsRemaining
    )

    if ($null -eq $SecondsRemaining) {
        return ''
    }

    $sec = [Math]::Max(0, [int]$SecondsRemaining)
    $ts = [System.TimeSpan]::FromSeconds($sec)
    $totalHours = [int][Math]::Floor($ts.TotalHours)
    return '{0:00}:{1:00}:{2:00}' -f $totalHours, $ts.Minutes, $ts.Seconds
}

function Format-NotifyIconText {
    [CmdletBinding()]
    param(
        [AllowNull()]
        [string]$Activity,
        [AllowNull()]
        [object]$PercentComplete
    )

    $pct = if ($null -eq $PercentComplete) { '' } else { "$PercentComplete%" }
    $prefix = 'Activity: '
    $suffix = "`nPercent Complete: $pct"
    $full = "$prefix$Activity$suffix"

    if ($full.Length -le 63) {
        return $full
    }

    $maxActivityLength = 63 - $prefix.Length - $suffix.Length
    return "$prefix$($Activity.Substring(0, $maxActivityLength - 3))...$suffix"
}

function Get-PrimaryMonitorWindowPosition {
    [CmdletBinding()]
    param(
        [double]$WorkAreaLeft,
        [double]$WorkAreaTop,
        [double]$WorkAreaWidth,
        [double]$WorkAreaHeight,
        [double]$WindowWidth,
        [double]$WindowHeight
    )

    return @{
        Left = [Math]::Round($WorkAreaLeft + [Math]::Max(0, ($WorkAreaWidth - $WindowWidth) / 2.0))
        Top  = [Math]::Round($WorkAreaTop + [Math]::Max(0, ($WorkAreaHeight - $WindowHeight) / 2.0))
    }
}

function New-ProgressBarXaml {
    [CmdletBinding()]
    param(
        [AllowNull()]
        [string]$IconPath = '',
        [bool]$IsIndeterminate = $true,
        [switch]$MaterialDesign,
        [ValidateSet('Circle', 'Horizontal', 'Vertical')]
        [string]$Type = 'Horizontal',
        [string]$PrimaryColor = 'Blue',
        [string]$AccentColor = 'LightBlue',
        [ValidateSet('Large', 'Medium', 'Small')]
        [string]$Size = 'Medium',
        [ValidateSet('Dark', 'Light')]
        [string]$Theme = 'Light',
        [bool]$Topmost = $true,
        [ValidateSet('NoResize', 'CanMinimize', 'CanResize', 'CanResizeWithGrip')]
        [string]$ResizeMode = 'NoResize',
        [bool]$ShowInTaskbar = $true,
        [AllowNull()]
        [string]$PicturePath = '',
        [switch]$ShowOnPrimaryMonitor
    )

    $barWidth = $script:BarSizeMap[$Size]
    $hasPicture = -not [string]::IsNullOrEmpty($PicturePath)
    $windowWidth = if ($hasPicture) { $barWidth + 110 + 60 } else { $barWidth + 75 }
    $startupLocation = if ($ShowOnPrimaryMonitor) { 'Manual' } else { 'CenterScreen' }
    $escapedIconPath = ConvertTo-XamlAttributeValue -Value $IconPath
    $escapedPicturePath = ConvertTo-XamlAttributeValue -Value $PicturePath
    $percentVisibility = if ($IsIndeterminate) { 'Hidden' } else { 'Visible' }
    $progressGridAttrs = if ($hasPicture) { 'Grid.Row="0" Grid.Column="1"' } else { '' }

    $iconAttr = if (-not [string]::IsNullOrEmpty($escapedIconPath)) {
        "Icon=`"$escapedIconPath`""
    }
    else {
        ''
    }

    $windowThemeAttrs = ''
    $windowResources = ''
    $subtleForegroundAttr = ''

    if ($MaterialDesign) {
        $palette = Get-MaterialDesignPalette -PrimaryColor $PrimaryColor -AccentColor $AccentColor -Theme $Theme
        $windowThemeAttrs = @"
    Background="$($palette.Background)"
    TextElement.Foreground="$($palette.Foreground)"
    TextElement.FontWeight="Medium"
    TextElement.FontSize="14"
    FontFamily="Segoe UI"
"@
        $subtleForegroundAttr = " Foreground=`"$($palette.SubtleForeground)`""

        if ($Type -ne 'Circle') {
            $windowResources = @"
    <Window.Resources>
        <Style x:Key="MaterialFlatProgressBar" TargetType="ProgressBar">
            <Setter Property="Background" Value="$($palette.PrimaryTrack)"/>
            <Setter Property="Foreground" Value="$($palette.Primary)"/>
            <Setter Property="BorderThickness" Value="0"/>
            <Setter Property="MinHeight" Value="8"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="ProgressBar">
                        <Grid x:Name="TemplateRoot">
                            <Border x:Name="PART_Track" Background="{TemplateBinding Background}" CornerRadius="2" ClipToBounds="True">
                                <Grid>
                                    <Border x:Name="PART_Indicator" Background="{TemplateBinding Foreground}" HorizontalAlignment="Left" CornerRadius="2"/>
                                    <Border x:Name="IndeterminateIndicator" Background="{TemplateBinding Foreground}" Width="80" HorizontalAlignment="Left" CornerRadius="2" Visibility="Collapsed">
                                        <Border.RenderTransform>
                                            <TranslateTransform x:Name="IndeterminateTransform" X="-80"/>
                                        </Border.RenderTransform>
                                    </Border>
                                </Grid>
                            </Border>
                        </Grid>
                        <ControlTemplate.Triggers>
                            <Trigger Property="Orientation" Value="Vertical">
                                <Setter TargetName="TemplateRoot" Property="LayoutTransform">
                                    <Setter.Value>
                                        <RotateTransform Angle="-90"/>
                                    </Setter.Value>
                                </Setter>
                            </Trigger>
                            <Trigger Property="IsIndeterminate" Value="True">
                                <Setter TargetName="PART_Indicator" Property="Visibility" Value="Collapsed"/>
                                <Setter TargetName="IndeterminateIndicator" Property="Visibility" Value="Visible"/>
                                <Trigger.EnterActions>
                                    <BeginStoryboard x:Name="IndeterminateStoryboard">
                                        <Storyboard RepeatBehavior="Forever">
                                            <DoubleAnimation Storyboard.TargetName="IndeterminateTransform" Storyboard.TargetProperty="X" From="-80" To="$barWidth" Duration="0:0:1.4"/>
                                        </Storyboard>
                                    </BeginStoryboard>
                                </Trigger.EnterActions>
                                <Trigger.ExitActions>
                                    <StopStoryboard BeginStoryboardName="IndeterminateStoryboard"/>
                                </Trigger.ExitActions>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
    </Window.Resources>
"@
        }
    }

    $pictureXaml = if ($hasPicture) {
        @"
            <Grid.ColumnDefinitions>
                <ColumnDefinition Width="Auto"/>
                <ColumnDefinition Width="*"/>
            </Grid.ColumnDefinitions>
            <Grid.RowDefinitions>
                <RowDefinition Height="*"/>
                <RowDefinition Height="Auto"/>
            </Grid.RowDefinitions>
            <Image Source="$escapedPicturePath" Width="100" Height="100" Stretch="Uniform" Margin="0,0,10,0" Grid.Row="0" Grid.Column="0"/>
"@
    }
    else {
        ''
    }

    if ($MaterialDesign) {
        switch ($Type) {
            'Circle' {
                $inv = [System.Globalization.CultureInfo]::InvariantCulture
                $initArc = Get-CircularArcGeometry -PercentComplete 0 -Diameter $barWidth -StrokeThickness 8
                $spinArc = Get-CircularArcGeometry -PercentComplete 25 -Diameter $barWidth -StrokeThickness 8
                $initStartPt = [string]::Format($inv, '{0},{1}', $initArc.StartX, $initArc.StartY)
                $initEndPt = [string]::Format($inv, '{0},{1}', $initArc.EndX, $initArc.EndY)
                $spinStartPt = [string]::Format($inv, '{0},{1}', $spinArc.StartX, $spinArc.StartY)
                $spinEndPt = [string]::Format($inv, '{0},{1}', $spinArc.EndX, $spinArc.EndY)
                $arcSize = [string]::Format($inv, '{0},{1}', $initArc.Radius, $initArc.Radius)
                $centerStr = [string]::Format($inv, '{0}', $initArc.Center)
                $detVisibility = if ($IsIndeterminate) { 'Collapsed' } else { 'Visible' }
                $indetVisibility = if ($IsIndeterminate) { 'Visible' } else { 'Collapsed' }

                $progressControlXaml = @"
            <Grid Name="CircularContainer" Width="$barWidth" Height="$barWidth" HorizontalAlignment="Center" $progressGridAttrs>
                <Ellipse Width="$barWidth" Height="$barWidth" Stroke="$($palette.PrimaryTrack)" StrokeThickness="8" Fill="Transparent"/>
                <Path Name="CircularProgressPath" Width="$barWidth" Height="$barWidth" Stroke="$($palette.Primary)" StrokeThickness="8" StrokeStartLineCap="Round" StrokeEndLineCap="Round" Visibility="$detVisibility">
                    <Path.Data>
                        <PathGeometry>
                            <PathFigure x:Name="CircularFigure" StartPoint="$initStartPt" IsClosed="False">
                                <ArcSegment x:Name="CircularArc" Point="$initEndPt" Size="$arcSize" SweepDirection="Clockwise" IsLargeArc="False"/>
                            </PathFigure>
                        </PathGeometry>
                    </Path.Data>
                </Path>
                <Path Name="CircularIndeterminatePath" Width="$barWidth" Height="$barWidth" Stroke="$($palette.Primary)" StrokeThickness="8" StrokeStartLineCap="Round" StrokeEndLineCap="Round" Visibility="$indetVisibility">
                    <Path.RenderTransform>
                        <RotateTransform x:Name="CircularSpinTransform" Angle="0" CenterX="$centerStr" CenterY="$centerStr"/>
                    </Path.RenderTransform>
                    <Path.Triggers>
                        <EventTrigger RoutedEvent="FrameworkElement.Loaded">
                            <BeginStoryboard>
                                <Storyboard RepeatBehavior="Forever">
                                    <DoubleAnimation Storyboard.TargetName="CircularSpinTransform" Storyboard.TargetProperty="Angle" From="0" To="360" Duration="0:0:1.2"/>
                                </Storyboard>
                            </BeginStoryboard>
                        </EventTrigger>
                    </Path.Triggers>
                    <Path.Data>
                        <PathGeometry>
                            <PathFigure StartPoint="$spinStartPt" IsClosed="False">
                                <ArcSegment Point="$spinEndPt" Size="$arcSize" SweepDirection="Clockwise" IsLargeArc="False"/>
                            </PathFigure>
                        </PathGeometry>
                    </Path.Data>
                </Path>
                <ProgressBar Name="ProgressBar" Visibility="Collapsed" IsIndeterminate="$IsIndeterminate" Minimum="0" Maximum="100" Value="0"/>
            </Grid>
"@
            }
            'Vertical' {
                $progressControlXaml = @"
            <ProgressBar Name="ProgressBar" Style="{StaticResource MaterialFlatProgressBar}" Orientation="Vertical" IsIndeterminate="$IsIndeterminate" Width="8" Height="$barWidth" HorizontalAlignment="Center" $progressGridAttrs/>
"@
            }
            default {
                $progressControlXaml = @"
            <ProgressBar Name="ProgressBar" Style="{StaticResource MaterialFlatProgressBar}" Orientation="Horizontal" IsIndeterminate="$IsIndeterminate" Width="$barWidth" Height="8" $progressGridAttrs/>
"@
            }
        }
    }
    else {
        $progressControlXaml = @"
            <ProgressBar Name="ProgressBar" IsIndeterminate="$IsIndeterminate" Width="$barWidth" Height="20" $progressGridAttrs/>
"@
    }

    return @"
<Window
    xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
    xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
    Name="Window"
    Title="Progress..."
    WindowStartupLocation="$startupLocation"
    Topmost="$Topmost"
    ResizeMode="$ResizeMode"
    Width="$windowWidth"
    SizeToContent="Height"
    ShowInTaskbar="$ShowInTaskbar"
    $windowThemeAttrs
    $iconAttr>
$windowResources
    <StackPanel Margin="20">
        <Grid>
$pictureXaml
$progressControlXaml
        </Grid>
        <TextBlock Name="PercentCompleteTextBlock" Visibility="$percentVisibility" Panel.ZIndex="99" Text="{Binding ElementName=ProgressBar, Path=Value, StringFormat={}{0:0}%}" HorizontalAlignment="Center" VerticalAlignment="Center" Margin="0,6,0,2"/>
        <TextBlock Name="Status" Text="" HorizontalAlignment="Left" TextTrimming="CharacterEllipsis"/>
        <TextBlock Name="TimeRemaining" Text="" HorizontalAlignment="Left"$subtleForegroundAttr/>
        <TextBlock Name="CurrentOperation" Text="" HorizontalAlignment="Left" TextTrimming="CharacterEllipsis"$subtleForegroundAttr/>
    </StackPanel>
</Window>
"@
}

function Invoke-ProgressBarTick {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [System.Collections.IDictionary]$SyncHash,
        [scriptblock]$ExitThreadAction
    )

    if ($SyncHash.Closing -eq $true) {
        if ($SyncHash.Closed -eq $true) {
            return
        }

        if ($null -ne $SyncHash.Timer) {
            $SyncHash.Timer.Stop()
        }
        if ($null -ne $SyncHash.NotifyIcon) {
            $SyncHash.NotifyIcon.Visible = $false
            $SyncHash.NotifyIcon.Dispose()
        }
        if ($null -ne $SyncHash.Icon) {
            $SyncHash.Icon.Dispose()
        }
        if ($null -ne $SyncHash.Window) {
            $SyncHash.Window.Close()
        }

        $SyncHash.Closed = $true
        if ($null -ne $ExitThreadAction) {
            & $ExitThreadAction
        }
        return
    }

    $snap = $SyncHash.Snapshot
    if ($null -eq $snap) {
        return
    }

    if ($SyncHash.AppliedVersion -eq $snap.Version) {
        return
    }

    $isIndet = [bool]$snap.IsIndeterminate
    $SyncHash.ProgressBar.IsIndeterminate = $isIndet
    $SyncHash.PercentCompleteTextBlock.Visibility = if ($isIndet) { 'Hidden' } else { 'Visible' }
    $SyncHash.Window.Title = $snap.Activity

    if ($null -ne $snap.PercentComplete) {
        $SyncHash.ProgressBar.Value = [double]$snap.PercentComplete
    }

    if ($null -ne $SyncHash.CircularArc -and $null -ne $SyncHash.CircularIndeterminatePath) {
        if ($isIndet) {
            $SyncHash.CircularIndeterminatePath.Visibility = 'Visible'
            if ($null -ne $SyncHash.CircularProgressPath) {
                $SyncHash.CircularProgressPath.Visibility = 'Collapsed'
            }
        }
        else {
            $SyncHash.CircularIndeterminatePath.Visibility = 'Collapsed'
            if ($null -ne $SyncHash.CircularProgressPath) {
                $SyncHash.CircularProgressPath.Visibility = 'Visible'
            }

            $diameter = if ($null -ne $SyncHash.BarDiameter) { [double]$SyncHash.BarDiameter } else { 280.0 }
            $pctValue = if ($null -ne $snap.PercentComplete) { [double]$snap.PercentComplete } else { 0.0 }
            $arc = Get-CircularArcGeometry -PercentComplete $pctValue -Diameter $diameter
            if ($SyncHash.CircularArc.GetType().FullName -eq 'System.Windows.Media.ArcSegment') {
                $SyncHash.CircularArc.Point = [System.Windows.Point]::new($arc.EndX, $arc.EndY)
                $SyncHash.CircularArc.Size = [System.Windows.Size]::new($arc.Radius, $arc.Radius)
                if ($null -ne $SyncHash.CircularFigure) {
                    $SyncHash.CircularFigure.StartPoint = [System.Windows.Point]::new($arc.StartX, $arc.StartY)
                }
            }
            else {
                $inv = [System.Globalization.CultureInfo]::InvariantCulture
                $SyncHash.CircularArc.Point = [string]::Format($inv, '{0},{1}', $arc.EndX, $arc.EndY)
                $SyncHash.CircularArc.Size = [string]::Format($inv, '{0},{1}', $arc.Radius, $arc.Radius)
                if ($null -ne $SyncHash.CircularFigure) {
                    $SyncHash.CircularFigure.StartPoint = [string]::Format($inv, '{0},{1}', $arc.StartX, $arc.StartY)
                }
            }
            $SyncHash.CircularArc.IsLargeArc = $arc.IsLargeArc
        }
    }

    $SyncHash.Status.Text = $snap.Status
    $SyncHash.TimeRemaining.Text = Format-ProgressTimeRemaining -SecondsRemaining $snap.SecondsRemaining
    $SyncHash.CurrentOperation.Text = $snap.CurrentOperation

    $trayText = Format-NotifyIconText -Activity $snap.Activity -PercentComplete $snap.PercentComplete
    if ($null -ne $SyncHash.NotifyIcon -and $SyncHash.LastNotifyIconText -ne $trayText) {
        $SyncHash.NotifyIcon.Text = $trayText
        $SyncHash.LastNotifyIconText = $trayText
    }

    $SyncHash.AppliedVersion = $snap.Version
}

function Invoke-ProgressBarWindowClosing {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [System.Collections.IDictionary]$SyncHash,
        [Parameter(Mandatory = $true)]
        [object]$CancelEventArgs
    )

    if ($SyncHash.Closing -eq $true) {
        return
    }

    $SyncHash.Window.Hide()
    if ($null -ne $SyncHash.NotifyIcon) {
        $SyncHash.NotifyIcon.BalloonTipTitle = 'Your script is still running...'
        $SyncHash.NotifyIcon.BalloonTipText = 'Double click to open the progress bar again.'
        $SyncHash.NotifyIcon.ShowBalloonTip(100)
    }
    $CancelEventArgs.Cancel = $true
}

function Invoke-ProgressBarTrayDoubleClick {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [System.Collections.IDictionary]$SyncHash
    )

    if (-not $SyncHash.Closing -and -not $SyncHash.Closed) {
        $SyncHash.Window.Show()
    }
}

function Invoke-ProgressBarTrayExit {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [System.Collections.IDictionary]$SyncHash,
        [scriptblock]$ExitThreadAction
    )

    $SyncHash.Closing = $true
    Invoke-ProgressBarTick -SyncHash $SyncHash -ExitThreadAction $ExitThreadAction
}

function Test-ProgressBarPlatform {
    [CmdletBinding()]
    param(
        [bool]$IsWindowsPlatform = (
            ([bool]([System.Management.Automation.PSTypeName]'System.Windows.Window').Type) -or
            ($PSVersionTable.PSEdition -eq 'Desktop') -or
            ([bool]$IsWindows)
        )
    )

    if ($IsWindowsPlatform) {
        return $true
    }

    throw 'New-ProgressBar requires Windows (Windows PowerShell 5.1 or PowerShell 7+ on Windows) with WPF (PresentationFramework). This platform is not supported.'
}

function Invoke-ProgressBarNotifyUpdate {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [System.Collections.IDictionary]$SyncHash
    )

    $disp = $SyncHash.UiDispatcher
    $gate = $SyncHash.UiUpdateGate
    $action = $SyncHash.UiTickAction
    if ($null -ne $disp -and $null -ne $gate -and $null -ne $action -and -not $disp.HasShutdownStarted) {
        if ($gate.Wait(0)) {
            try {
                [void]$disp.BeginInvoke(
                    [System.Windows.Threading.DispatcherPriority]::Background,
                    $action
                )
            }
            catch {
                Write-Verbose -Message "PoshProgressBar: Dispatcher.BeginInvoke skipped: $_"
            }
        }
    }
}

$script:UiRunspaceBootstrap = @'
Add-Type -AssemblyName System.Drawing -ErrorAction SilentlyContinue

$appContext = $null
$contextMenu = $null
$updateGate = $null

try {
    $syncHash.Window = [System.Windows.Markup.XamlReader]::Parse($syncHash.XAML)
    foreach ($elementName in @(
            'ProgressBar', 'PercentCompleteTextBlock', 'Status', 'TimeRemaining',
            'CurrentOperation', 'CircularContainer', 'CircularProgressPath',
            'CircularFigure', 'CircularArc', 'CircularIndeterminatePath'
        )) {
        $found = $syncHash.Window.FindName($elementName)
        if ($null -ne $found) {
            $syncHash[$elementName] = $found
        }
    }

    $appContext = [System.Windows.Forms.ApplicationContext]::new()
    $exitThreadAction = { $appContext.ExitThread() }

    $updateGate = [System.Threading.SemaphoreSlim]::new(1, 1)
    $syncHash.UiDispatcher = $syncHash.Window.Dispatcher
    $syncHash.UiUpdateGate = $updateGate
    $syncHash.UiTickAction = [System.Action]{
        try {
            [void]$updateGate.Release()
        }
        catch [System.Threading.SemaphoreFullException] {
            $null = $_
        }
        Invoke-ProgressBarTick -SyncHash $syncHash -ExitThreadAction $exitThreadAction
    }

    $icon = $null
    if ($syncHash.IconPath) {
        try {
            $icon = [System.Drawing.Icon]::new($syncHash.IconPath)
        }
        catch {
            $icon = $null
        }
    }
    if ($null -eq $icon) {
        $hostExe = Join-Path -Path $PSHOME -ChildPath 'pwsh.exe'
        if (-not (Test-Path -Path $hostExe -PathType Leaf)) {
            $hostExe = Join-Path -Path $PSHOME -ChildPath 'powershell.exe'
        }
        if (Test-Path -Path $hostExe -PathType Leaf) {
            $icon = [System.Drawing.Icon]::ExtractAssociatedIcon($hostExe)
        }
    }
    $syncHash.Icon = $icon

    $notifyIcon = [System.Windows.Forms.NotifyIcon]::new()
    $initialTrayText = Format-NotifyIconText -Activity $syncHash.Snapshot.Activity -PercentComplete $syncHash.Snapshot.PercentComplete
    $notifyIcon.Text = $initialTrayText
    $syncHash.LastNotifyIconText = $initialTrayText
    if ($null -ne $icon) {
        $notifyIcon.Icon = $icon
    }
    $notifyIcon.Visible = $true
    $syncHash.NotifyIcon = $notifyIcon

    $menuItem = [System.Windows.Forms.ToolStripMenuItem]::new('Exit')
    $contextMenu = [System.Windows.Forms.ContextMenuStrip]::new()
    [void]$contextMenu.Items.Add($menuItem)
    $notifyIcon.ContextMenuStrip = $contextMenu

    $notifyIcon.add_DoubleClick({
        Invoke-ProgressBarTrayDoubleClick -SyncHash $syncHash
    })
    $menuItem.add_Click({
        Invoke-ProgressBarTrayExit -SyncHash $syncHash -ExitThreadAction $exitThreadAction
    })
    $syncHash.Window.Add_Closing({
        param($sender, $eventArgs)
        $null = $sender
        Invoke-ProgressBarWindowClosing -SyncHash $syncHash -CancelEventArgs $eventArgs
    })

    $syncHash.Window.Add_SourceInitialized({
        if ($syncHash.ShowOnPrimaryMonitor) {
            $workArea = [System.Windows.SystemParameters]::WorkArea
            $winHeight = if ($syncHash.Window.ActualHeight -gt 0) { $syncHash.Window.ActualHeight } else { 150.0 }
            $pos = Get-PrimaryMonitorWindowPosition `
                -WorkAreaLeft $workArea.Left `
                -WorkAreaTop $workArea.Top `
                -WorkAreaWidth $workArea.Width `
                -WorkAreaHeight $workArea.Height `
                -WindowWidth $syncHash.Window.Width `
                -WindowHeight $winHeight
            $syncHash.Window.Left = $pos.Left
            $syncHash.Window.Top = $pos.Top
        }

        $timer = [System.Windows.Threading.DispatcherTimer]::new()
        $timer.Interval = [System.TimeSpan]::FromMilliseconds(250)
        $timer.Add_Tick({
            Invoke-ProgressBarTick -SyncHash $syncHash -ExitThreadAction $exitThreadAction
        })
        $syncHash.Timer = $timer
        $timer.Start()

        Invoke-ProgressBarTick -SyncHash $syncHash -ExitThreadAction $exitThreadAction
    })

    if ($syncHash.Closing -ne $true) {
        [void]$syncHash.Window.Show()
        [void][System.Windows.Forms.Application]::Run($appContext)
    }
}
finally {
    $syncHash.Closing = $true
    Invoke-ProgressBarTick -SyncHash $syncHash
    if ($null -ne $contextMenu) {
        $contextMenu.Dispose()
    }
    if ($null -ne $appContext) {
        $appContext.Dispose()
    }
    if ($null -ne $updateGate) {
        $updateGate.Dispose()
    }
    $syncHash.Error = @($Error)
}
'@

function Start-ProgressBarUiRunspace {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [System.Collections.IDictionary]$SyncHash
    )

    # Pure .NET AsyncCallback runs on the ThreadPool without touching the caller's PowerShell runspace.
    if (-not ('PoshProgressBar.RunspaceCleanup' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Management.Automation;
using System.Management.Automation.Runspaces;

namespace PoshProgressBar
{
    public static class RunspaceCleanup
    {
        public static readonly AsyncCallback OnCompleted = delegate (IAsyncResult ar)
        {
            var ps = ar.AsyncState as PowerShell;
            if (ps == null)
            {
                return;
            }

            Runspace rs = ps.Runspace;
            try
            {
                ps.EndInvoke(ar);
            }
            catch
            {
            }
            finally
            {
                try { ps.Dispose(); } catch { }
                if (rs != null)
                {
                    try { rs.Close(); } catch { }
                    try { rs.Dispose(); } catch { }
                }
            }
        };

        public static IAsyncResult StartAsync(PowerShell ps)
        {
            var output = new PSDataCollection<PSObject>();
            return ps.BeginInvoke<PSObject, PSObject>(null, output, null, OnCompleted, ps);
        }
    }
}
'@ -ReferencedAssemblies ([System.Management.Automation.PowerShell].Assembly.Location)
    }

    $iss = [System.Management.Automation.Runspaces.InitialSessionState]::CreateDefault2()
    foreach ($helperName in @(
            'Get-CircularArcGeometry',
            'Format-ProgressTimeRemaining',
            'Format-NotifyIconText',
            'Get-PrimaryMonitorWindowPosition',
            'Invoke-ProgressBarTick',
            'Invoke-ProgressBarWindowClosing',
            'Invoke-ProgressBarTrayDoubleClick',
            'Invoke-ProgressBarTrayExit'
        )) {
        $fn = Get-Item -Path "Function:\$helperName"
        $iss.Commands.Add(
            [System.Management.Automation.Runspaces.SessionStateFunctionEntry]::new($helperName, $fn.Definition)
        )
    }

    $runspace = [System.Management.Automation.Runspaces.RunspaceFactory]::CreateRunspace($iss)
    $runspace.ApartmentState = [System.Threading.ApartmentState]::STA
    $runspace.ThreadOptions = [System.Management.Automation.Runspaces.PSThreadOptions]::ReuseThread
    $runspace.Open()
    $runspace.SessionStateProxy.SetVariable('syncHash', $SyncHash)
    $SyncHash.Runspace = $runspace

    # Created on the caller's runspace so Write-/Close-ProgressBar invoke on the caller thread.
    $targetHash = $SyncHash
    $SyncHash.NotifyUpdate = {
        Invoke-ProgressBarNotifyUpdate -SyncHash $targetHash
    }.GetNewClosure()

    $psCommand = [System.Management.Automation.PowerShell]::Create()
    $psCommand.Runspace = $runspace
    [void]$psCommand.AddScript($script:UiRunspaceBootstrap)
    $null = [PoshProgressBar.RunspaceCleanup]::StartAsync($psCommand)
}

#.ExternalHelp PoshProgressBar.psm1-help.xml
function New-ProgressBar {
    [CmdletBinding(DefaultParameterSetName = 'Standard')]
    param(
        [Parameter(ParameterSetName = 'Standard')]
        [Parameter(ParameterSetName = 'MaterialDesign')]
        [String]$IconPath,

        [Parameter(ParameterSetName = 'Standard')]
        [Parameter(ParameterSetName = 'MaterialDesign')]
        [Bool]$IsIndeterminate = $true,

        [Parameter(ParameterSetName = 'MaterialDesign', Mandatory = $true)]
        [switch]$MaterialDesign,

        [Parameter(ParameterSetName = 'MaterialDesign')]
        [ValidateSet('Circle', 'Horizontal', 'Vertical')]
        [String]$Type = 'Horizontal',

        [Parameter(ParameterSetName = 'MaterialDesign')]
        [ValidateSet(
            'Red', 'Pink', 'Purple', 'DeepPurple', 'Indigo',
            'Blue', 'LightBlue', 'Cyan', 'Teal', 'Green', 'LightGreen',
            'Lime', 'Yellow', 'Amber', 'Orange', 'DeepOrange', 'Brown',
            'Grey', 'BlueGrey'
        )]
        [String]$PrimaryColor = 'Blue',

        [Parameter(ParameterSetName = 'MaterialDesign')]
        [ValidateSet(
            'Red', 'Pink', 'Purple', 'DeepPurple', 'Indigo',
            'Blue', 'LightBlue', 'Cyan', 'Teal', 'Green', 'LightGreen',
            'Lime', 'Yellow', 'Amber', 'Orange', 'DeepOrange'
        )]
        [String]$AccentColor = 'LightBlue',

        [Parameter(ParameterSetName = 'Standard')]
        [Parameter(ParameterSetName = 'MaterialDesign')]
        [ValidateSet('Large', 'Medium', 'Small')]
        [String]$Size = 'Medium',

        [Parameter(ParameterSetName = 'MaterialDesign')]
        [ValidateSet('Dark', 'Light')]
        [String]$Theme = 'Light',

        [Parameter(ParameterSetName = 'Standard')]
        [Parameter(ParameterSetName = 'MaterialDesign')]
        [Bool]$Topmost = $true,

        [Parameter(ParameterSetName = 'Standard')]
        [Parameter(ParameterSetName = 'MaterialDesign')]
        [ValidateSet('NoResize', 'CanMinimize', 'CanResize', 'CanResizeWithGrip')]
        [String]$ResizeMode = 'NoResize',

        [Parameter(ParameterSetName = 'Standard')]
        [Parameter(ParameterSetName = 'MaterialDesign')]
        [Bool]$ShowInTaskbar = $true,

        [Parameter(ParameterSetName = 'Standard')]
        [Parameter(ParameterSetName = 'MaterialDesign')]
        [String]$PicturePath = '',

        [Parameter(ParameterSetName = 'Standard')]
        [Parameter(ParameterSetName = 'MaterialDesign')]
        [switch]$ShowOnPrimaryMonitor
    )

    $null = Test-ProgressBarPlatform

    if ($IconPath -and -not (Test-Path -Path $IconPath -PathType Leaf)) {
        Write-Warning -Message "New-ProgressBar: IconPath '$IconPath' not found. Continuing without a custom icon."
        $IconPath = ''
    }

    if ($PicturePath -and -not (Test-Path -Path $PicturePath -PathType Leaf)) {
        Write-Warning -Message "New-ProgressBar: PicturePath '$PicturePath' not found. Continuing without a picture."
        $PicturePath = ''
    }

    Add-Type -AssemblyName System.Windows.Forms -ErrorAction Stop
    Add-Type -AssemblyName PresentationFramework -ErrorAction Stop

    $barDiameter = $script:BarSizeMap[$Size]
    $xaml = New-ProgressBarXaml `
        -IconPath $IconPath `
        -IsIndeterminate $IsIndeterminate `
        -MaterialDesign:$MaterialDesign `
        -Type $Type `
        -PrimaryColor $PrimaryColor `
        -AccentColor $AccentColor `
        -Size $Size `
        -Theme $Theme `
        -Topmost $Topmost `
        -ResizeMode $ResizeMode `
        -ShowInTaskbar $ShowInTaskbar `
        -PicturePath $PicturePath `
        -ShowOnPrimaryMonitor:$ShowOnPrimaryMonitor

    $syncHash = [hashtable]::Synchronized(@{
            Closing               = $false
            Closed                = $false
            StateVersion          = 1
            AppliedVersion        = 0
            IconPath              = $IconPath
            PicturePath           = $PicturePath
            ShowOnPrimaryMonitor  = [bool]$ShowOnPrimaryMonitor
            IsMaterialDesign      = [bool]$MaterialDesign
            Type                  = $Type
            BarDiameter           = $barDiameter
            XAML                  = $xaml
            Activity              = 'Progress...'
            PercentComplete       = $null
            StatusInput           = ''
            SecondsRemainingInput = $null
            CurrentOperationInput = ''
            IsIndeterminate       = $IsIndeterminate
            Snapshot              = [pscustomobject]@{
                Version          = 1
                Activity         = 'Progress...'
                PercentComplete  = $null
                Status           = ''
                SecondsRemaining = $null
                CurrentOperation = ''
                IsIndeterminate  = $IsIndeterminate
            }
            Error                 = @()
        })

    Start-ProgressBarUiRunspace -SyncHash $syncHash
    return $syncHash
}

#.ExternalHelp PoshProgressBar.psm1-help.xml
function Write-ProgressBar {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [System.Collections.IDictionary]$ProgressBar,

        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [String]$Activity,

        [ValidateRange(0, 100)]
        [int]$PercentComplete,

        [AllowNull()]
        [String]$Status,

        [ValidateRange(0, [int]::MaxValue)]
        [int]$SecondsRemaining,

        [AllowNull()]
        [String]$CurrentOperation,

        [bool]$IsIndeterminate
    )

    if ($ProgressBar.Closing -eq $true) {
        Write-Warning -Message "Write-ProgressBar: the progress bar is closing; ignoring update for activity '$Activity'."
        return
    }

    if ($VerbosePreference -ne 'SilentlyContinue') {
        Write-Verbose -Message "Setting activity to $Activity"
    }

    $prev = $ProgressBar.Snapshot
    if ($null -eq $prev) {
        $prev = [pscustomobject]@{
            Version          = [int]$ProgressBar.StateVersion
            PercentComplete  = $ProgressBar.PercentComplete
            Status           = $ProgressBar.StatusInput
            SecondsRemaining = $ProgressBar.SecondsRemainingInput
            CurrentOperation = $ProgressBar.CurrentOperationInput
            IsIndeterminate  = [bool]$ProgressBar.IsIndeterminate
        }
    }

    $nextPercent = if ($PSBoundParameters.ContainsKey('PercentComplete')) { $PercentComplete } else { $prev.PercentComplete }
    $nextStatus = if ($PSBoundParameters.ContainsKey('Status')) { $Status } else { $prev.Status }
    $nextSeconds = if ($PSBoundParameters.ContainsKey('SecondsRemaining')) { $SecondsRemaining } else { $prev.SecondsRemaining }
    $nextOperation = if ($PSBoundParameters.ContainsKey('CurrentOperation')) { $CurrentOperation } else { $prev.CurrentOperation }
    $nextIndeterminate = if ($PSBoundParameters.ContainsKey('IsIndeterminate')) {
        $IsIndeterminate
    }
    elseif ($PSBoundParameters.ContainsKey('PercentComplete')) {
        $false
    }
    else {
        [bool]$prev.IsIndeterminate
    }

    $nextVersion = ([int]$prev.Version) + 1
    $snapshot = [pscustomobject]@{
        Version          = $nextVersion
        Activity         = $Activity
        PercentComplete  = $nextPercent
        Status           = $nextStatus
        SecondsRemaining = $nextSeconds
        CurrentOperation = $nextOperation
        IsIndeterminate  = $nextIndeterminate
    }

    $ProgressBar.Snapshot = $snapshot
    $ProgressBar.Activity = $Activity
    $ProgressBar.PercentComplete = $nextPercent
    $ProgressBar.StatusInput = $nextStatus
    $ProgressBar.SecondsRemainingInput = $nextSeconds
    $ProgressBar.CurrentOperationInput = $nextOperation
    $ProgressBar.IsIndeterminate = $nextIndeterminate
    $ProgressBar.StateVersion = $nextVersion

    if ($ProgressBar.NotifyUpdate -is [scriptblock]) {
        try {
            & $ProgressBar.NotifyUpdate
        }
        catch {
            Write-Verbose -Message "Write-ProgressBar: NotifyUpdate failed: $_"
        }
    }
}

#.ExternalHelp PoshProgressBar.psm1-help.xml
function Close-ProgressBar {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, Position = 0, ValueFromPipeline = $true)]
        [AllowNull()]
        [Object[]]$ProgressBar
    )

    process {
        if ($null -eq $ProgressBar) {
            return
        }

        foreach ($bar in $ProgressBar) {
            if ($null -eq $bar) {
                continue
            }

            if (-not ($bar -is [System.Collections.IDictionary])) {
                throw 'Close-ProgressBar: ProgressBar must be a progress bar hashtable created by New-ProgressBar.'
            }

            $bar.Closing = $true
            $bar.StateVersion = ([int]$bar.StateVersion) + 1

            if ($bar.NotifyUpdate -is [scriptblock]) {
                try {
                    & $bar.NotifyUpdate
                }
                catch {
                    Write-Verbose -Message "Close-ProgressBar: NotifyUpdate failed: $_"
                }
            }
        }
    }
}

Export-ModuleMember -Function 'Close-ProgressBar', 'New-ProgressBar', 'Write-ProgressBar'
