$ErrorActionPreference='Stop'
$sourceApp=Split-Path $PSScriptRoot -Parent
$fixtureRoot=Join-Path ([IO.Path]::GetTempPath()) ('gpt-niang-transition-'+[Guid]::NewGuid().ToString('N'))
$taskApp=Join-Path $fixtureRoot 'app'
$fixtureData=Join-Path $fixtureRoot 'state'
$null=New-Item -ItemType Directory -Path $taskApp,$fixtureData -Force
try{
Copy-Item -LiteralPath (Join-Path $sourceApp 'runtime'),(Join-Path $sourceApp 'assets') -Destination $taskApp -Recurse
foreach($name in @('widget.ps1','widget.xaml','chat-panel.xaml')){Copy-Item -LiteralPath (Join-Path $sourceApp $name) -Destination $taskApp}
@{dataDir=$fixtureData;version='1.3.4';nodePath=(Get-Command node.exe).Source}|ConvertTo-Json|Set-Content -LiteralPath (Join-Path $taskApp 'installation.json') -Encoding UTF8
# Load the real WPF/native implementation without starting a worker or event loop.
. ([ScriptBlock]::Create([IO.File]::ReadAllText((Join-Path $taskApp 'widget.ps1'),[Text.Encoding]::UTF8))) -AppDir $taskApp -CheckOnly | Out-Null
function Assert-Transition($Condition,[string]$Message){if(!$Condition){throw $Message}}
$script:widgetHandle=[Windows.Interop.WindowInteropHelper]::new($script:window).EnsureHandle()
$script:hostHandle=$script:widgetHandle;$script:runtimeClosed=$false
$script:window.Opacity=0;$script:window.ShowActivated=$false
try{
  # A background launch must know the position before the first Window.Show().
  $work=[Windows.Forms.Screen]::PrimaryScreen.WorkingArea
  $coldY=Set-WidgetVerticalPlacement $work 378 ($work.Top-156)
  Save-WidgetFullRoleBounds ($work.Left+100) $coldY 378 378
  $cold=Get-WidgetPeekTarget
  Assert-Transition ($cold.Y+70-eq $work.Top+104 -and !$script:window.IsVisible) 'Cold launch must use the projected head position instead of the screen midpoint'
  $null=Set-WidgetVerticalPlacement $work 378 $work.Top
  $script:window.Show();$script:window.UpdateLayout();Save-WidgetFullRoleBounds
  Assert-Transition ($script:fullRoleBounds -and $script:fullRoleBounds.Width-gt 0) 'Real transformed character bounds were not cached'
  Initialize-WidgetPeekWindow;$script:peekWindow.Opacity=0
  $script:roleState.blurAt=[DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
  Set-WidgetPeekMode waiting
  Assert-Transition ($script:peekDelayTimer.IsEnabled -and $script:peekDelayTimer.Interval.TotalMilliseconds-le 3000) 'Recheck focus at the deadline'
  Assert-Transition ($script:peekWindow.IsVisible -and $script:window.IsVisible) 'The independent clone must show before hiding the original window'
  Assert-Transition ($script:peekOriginalImage.Opacity-eq 1 -and $script:peekImage.Opacity-eq 0) 'Waiting must keep the original silhouette visible'
  $script:window.Hide()
  Assert-Transition $script:peekWindow.IsVisible 'Minimizing/hiding the original must not leave a blank delay'
  $script:roleTransitionEnabled=$true
  Set-WidgetPeekMode peek
  Assert-Transition (!$script:peekDelayTimer.IsEnabled) 'Docking must not leave a pending delay timer'
  if([Windows.SystemParameters]::ClientAreaAnimation){
    Assert-Transition ([bool]$script:peekTransition) 'A single native transition should start after the delay'
    $duration=$script:peekTransition.Duration
    Assert-Transition ($duration-ge 290 -and $duration-le 440) 'Glide duration must stay bounded'
    $start=Get-WidgetPeekFrame
    foreach($step in 1..4){
      Tick-WidgetPeekTransition ($duration*$step/10)
      $mid=Get-WidgetPeekFrame
      Assert-Transition ([Math]::Abs($mid.Y+$mid.Height/2-$start.Y-$start.Height/2)-le 1.5) 'Dock glide drifted vertically'
    }
    Tick-WidgetPeekTransition ($duration*0.45)
    Assert-Transition ($script:peekOriginalImage.Opacity-gt 0 -and $script:peekImage.Opacity-gt 0) 'Both poses must overlap during the crossfade'
    Assert-Transition ([Math]::Abs($script:peekOriginalImage.Opacity+$script:peekImage.Opacity-1)-lt 0.001) 'Transition opacity must never introduce a blank frame'
    Tick-WidgetPeekTransition ($duration*0.71)
    $near=Get-WidgetPeekFrame
    Assert-Transition ($near.Width-eq 140 -and $near.Height-eq 140 -and $script:peekImage.Opacity-eq 1) 'The small pose must settle before arriving at the edge'
    Tick-WidgetPeekTransition 500
  }
  $frame=[GptWidgetNative]::Frame($script:peekHandle)
  Assert-Transition (($frame.Right-$frame.Left)-eq 140 -and ($frame.Bottom-$frame.Top)-eq 140) 'The final native pose must be exactly 140 physical pixels'
  $target=Get-WidgetPeekTarget
  Assert-Transition ($frame.Left-eq $target.X -and [Math]::Abs($frame.Top-$target.Y)-le 1) 'The final frame must land at the work-area edge'
  $dpi=[GptWidgetNative]::GetDpiForWindow($script:peekHandle)/96.0
  $transform=$script:peekPose.RenderTransform.Value
  Assert-Transition ([Math]::Abs($transform.M11*$transform.OffsetX*$dpi-10)-lt 0.1) 'The mirrored hand must meet the edge at any DPI'
  Assert-Transition (!$script:peekTransition -and $script:peekRenderedMode-eq 'peek') 'Transition must finish once, not restart each tick'
  Set-WidgetPeekMode peek
  Assert-Transition (!$script:peekTransition) 'Stable peek must not restart the animation'
  if([Windows.SystemParameters]::ClientAreaAnimation){
    Sync-WidgetRoleIdle
    $idle=$script:window.Resources['RoleIdle']
    $idle.Pause($script:peekWindow)
    $idle.SeekAlignedToLastTick($script:peekWindow,[TimeSpan]::FromMilliseconds(2410),'BeginTime')
    Assert-Transition ($script:peekWindow.FindName('Blink').Opacity-eq 1 -and $script:peekWindow.FindName('Breathe').ScaleY-lt 1) 'The visible pose must breathe and blink'
    $idle.SeekAlignedToLastTick($script:peekWindow,[TimeSpan]::FromMilliseconds(5610),'BeginTime')
    Assert-Transition ($script:peekWindow.FindName('Blink').Opacity-eq 0 -and $script:peekWindow.FindName('Lean').Angle-lt -1) 'The eyes must reopen before the tilt'
    $script:roleIdleEnabled=$false;Sync-WidgetRoleIdle
    # Storyboard.Remove is applied by WPF on its next render tick.
    $script:peekWindow.Dispatcher.Invoke([Windows.Threading.DispatcherPriority]::ApplicationIdle,[Action]{})
    Assert-Transition (!$script:idleTarget -and $script:peekWindow.FindName('Lean').Angle-eq 0) 'Disabling idle must restore the neutral pose'
    $script:roleIdleEnabled=$true
  }
  foreach($edge in @('left','right')){
    $script:rolePeekSide=$edge;Set-WidgetRoleFrame $target
    $script:peekWindow.UpdateLayout()
    $bmp=[Windows.Media.Imaging.RenderTargetBitmap]::new(140,140,96*$dpi,96*$dpi,[Windows.Media.PixelFormats]::Pbgra32)
    $bmp.Render($script:peekStage)
    $pixels=New-Object byte[] (140*140*4);$bmp.CopyPixels($pixels,560,0)
    $x=if($edge-eq 'right'){139}else{0}
    foreach($row in @(74,92)){
      $touch=0
      for($i=$row;$i-lt $row+15;$i++){if($pixels[($i*140+$x)*4+3]-ge 128){$touch++}}
      Assert-Transition ($touch-ge 6) "Visible hand at row $row must actually touch the $edge edge"
    }
  }
  $script:rolePeekSide=$target.Side;Set-WidgetRoleFrame $target
  $script:window.Show();Set-WidgetPeekMode full
  if([Windows.SystemParameters]::ClientAreaAnimation){
    Assert-Transition ($script:peekTransition.Returning -and $script:ui.Root.Visibility-eq 'Hidden') 'Return must animate one visible pose'
    $returnTime=$script:peekTransition.Duration
    foreach($step in 1..9){
      Tick-WidgetPeekTransition ($returnTime*$step/10)
      $mid=Get-WidgetPeekFrame
      Assert-Transition ([Math]::Abs($mid.Y+$mid.Height/2-$target.Y-70)-le 1.5) 'Return glide drifted vertically'
    }
    Tick-WidgetPeekTransition 500
    Assert-Transition (!$script:peekWindow.IsVisible -and $script:ui.Root.Visibility-eq 'Visible' -and $script:idleTarget-eq $script:window) 'Return must restore the full pose and transfer idle motion'
    $script:roleIdleEnabled=$false;Sync-WidgetRoleIdle
  }
  Set-WidgetPeekMode waiting;Set-WidgetPeekMode peek
  $script:window.Show();Set-WidgetPeekMode full
  Assert-Transition ($script:window.IsVisible -and !$script:peekWindow.IsVisible) 'Returning to Codex must show the original before removing the clone'
  Assert-Transition (!$script:peekTransition -and (!$script:peekTransitionTimer -or !$script:peekTransitionTimer.IsEnabled)) 'Quick return must cancel pending animation'
  $script:roleState.blurAt=$null
  Set-WidgetPeekMode peek
  if([Windows.SystemParameters]::ClientAreaAnimation){
    Assert-Transition ($script:peekTransition -and $script:peekTransition.OriginalFrom-eq 1) 'A zero-second delay must still allow animation'
  }
  Set-WidgetPeekMode full
  Set-WidgetPeekMode waiting;$script:roleTransitionEnabled=$false;Set-WidgetPeekMode peek
  Assert-Transition ($script:peekWindow.IsVisible -and !$script:peekTransition -and $script:peekImage.Opacity-eq 1) 'Disabling motion must preserve gapless handoff'
  $script:rolePeekDock=$false
  Set-WidgetPeekMode peek
  # Exercise the real physical GetWindowRect/SetWindowPos path on this fully
  # transparent test window. Control=null avoids mouse capture and user input.
  $script:window.Hide()
  $before=Get-WidgetPeekFrame
  $centerX=$before.X+$before.Width/2;$centerY=$before.Y+$before.Height/2
  $area=Get-WidgetRoleArea $centerX $centerY
  $dx=if($centerX-lt ($area.Left+$area.Right)/2){100}else{-100}
  $dy=if($centerY-lt ($area.Top+$area.Bottom)/2){40}else{-40}
  $expected=Get-WidgetPeekDragFrame $area $before $dx $dy
  Start-WidgetPeekDrag $centerX $centerY $null
  Move-WidgetPeekDrag ($centerX+$dx) ($centerY+$dy)
  $moved=Get-WidgetPeekFrame
  foreach($name in @('X','Y','Width','Height')){Assert-Transition ([Math]::Abs($moved[$name]-$expected[$name])-le 1) "Native drag did not apply expected physical $name"}
  Complete-WidgetPeekDrag $false
  Assert-Transition ($null-eq $script:peekDrag -and [Math]::Abs(($script:rolePeekPosition.X+70)-($moved.X+$moved.Width/2))-le 1 -and [Math]::Abs(($script:rolePeekPosition.Y+70)-($moved.Y+$moved.Height/2))-le 1) 'Native drag release must preserve the dragged center without a chat click'
  Set-WidgetPeekMode peek
  $held=Get-WidgetPeekFrame
  foreach($name in @('X','Y','Width','Height')){Assert-Transition ([Math]::Abs($held[$name]-$moved[$name])-le 1) "Stable peek reset native dragged $name"}
  $persisted=Get-Content -LiteralPath (Join-Path $script:dataDir 'settings.json') -Raw -Encoding UTF8|ConvertFrom-Json
  Assert-Transition ($persisted.rolePeekPosition -and [Math]::Abs($persisted.rolePeekPosition.X-$moved.X)-le 1 -and [Math]::Abs($persisted.rolePeekPosition.Y-$moved.Y)-le 1) 'Native dragged position did not persist to JSON settings'
  $script:rolePeekPosition=$null;Read-WidgetRoleSettings $persisted;Set-WidgetPeekMode peek
  $restored=Get-WidgetPeekFrame
  foreach($name in @('X','Y','Width','Height')){Assert-Transition ([Math]::Abs($restored[$name]-$held[$name])-le 1) "JSON reload reset native dragged $name"}
  $script:rolePeekDock=$true
  Set-WidgetPeekMode peek
  $docked=Get-WidgetPeekFrame
  Assert-Transition (($docked.X-eq $area.Left -or $docked.X-eq $area.Right-140) -and [Math]::Abs($docked.Y+70-$script:fullRoleBounds.Y-$script:fullRoleBounds.Height/2)-le 1) 'Re-enable docking to realign the two poses'
  Assert-Transition ($script:peekWindow.Opacity-eq 0 -and !$script:peekWindow.ShowActivated) 'Native drag regression must remain transparent and non-activating'
  Write-Output 'PASS: real WPF clone handoff, overlap, 140 px endpoint, cancellation, native physical drag and persisted JSON handoff'
}finally{Stop-WidgetPeekTransition;$script:runtimeClosed=$true;if($script:peekWindow){$script:peekWindow.Close()};$script:window.Close()}
}finally{
  $resolvedFixture=[IO.Path]::GetFullPath($fixtureRoot)
  $tempParent=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')+'\'
  if($resolvedFixture.StartsWith($tempParent,[StringComparison]::OrdinalIgnoreCase) -and (Split-Path $resolvedFixture -Leaf)-like 'gpt-niang-transition-*'){
    Remove-Item -LiteralPath $resolvedFixture -Recurse -Force
  }
}
