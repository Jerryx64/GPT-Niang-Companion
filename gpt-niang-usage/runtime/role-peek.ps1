function Initialize-WidgetRoleBehavior {
  $script:rolePeekEnabled=$true;$script:rolePeekDock=$true;$script:rolePeekDelaySeconds=3.0;$script:rolePeekSide='right';$script:roleTransitionEnabled=$true;$script:roleIdleEnabled=$true
  $script:roleState=@{mode='hidden';blurAt=$null}
  $script:peekRenderedMode='hidden';$script:fullRoleBounds=$null;$script:peekTransition=$null
  $script:fullRoleAnchor=$null;$script:rolePeekPosition=$null;$script:peekDrag=$null
}
function Read-WidgetRoleSettings($Settings) {
  if($Settings.rolePeekEnabled-is [bool]){$script:rolePeekEnabled=$Settings.rolePeekEnabled}
  if($Settings.rolePeekDock-is [bool]){$script:rolePeekDock=$Settings.rolePeekDock}
  if($Settings.roleIdleEnabled-is [bool]){$script:roleIdleEnabled=$Settings.roleIdleEnabled}
  if($Settings.roleTransitionEnabled-is [bool]){$script:roleTransitionEnabled=$Settings.roleTransitionEnabled}
  if($null-ne $Settings.rolePeekDelaySeconds){try{$seconds=[double]$Settings.rolePeekDelaySeconds;if(![double]::IsNaN($seconds) -and $seconds-ge 0 -and $seconds-le 60){$script:rolePeekDelaySeconds=$seconds}}catch{}}
  if($Settings.rolePeekSide-in @('left','right')){$script:rolePeekSide=[string]$Settings.rolePeekSide}
  if($Settings.rolePeekPosition){
    try{
      $position=@{}
      foreach($name in @('X','Y','OriginX','OriginY','OriginWidth','OriginHeight')){
        $value=$Settings.rolePeekPosition.$name
        if($null-eq $value -and $name-like 'Origin*'){$position[$name]=$null;continue}
        if($null-eq $value){throw 'Missing position'}
        $number=[double]$value;if([double]::IsNaN($number) -or [double]::IsInfinity($number)){throw 'Invalid position'}
        $position[$name]=$number
      }
      if($null-ne $position.OriginWidth -and ($position.OriginWidth-le 0 -or $position.OriginHeight-le 0)){throw 'Invalid origin'}
      $script:rolePeekPosition=$position
    }catch{}
  }
}
function Get-WidgetRoleSettings {
  return @{rolePeekEnabled=$script:rolePeekEnabled;rolePeekDock=$script:rolePeekDock;rolePeekDelaySeconds=$script:rolePeekDelaySeconds;rolePeekSide=$script:rolePeekSide;roleTransitionEnabled=$script:roleTransitionEnabled;roleIdleEnabled=$script:roleIdleEnabled;rolePeekPosition=$script:rolePeekPosition}
}
function Resolve-WidgetRoleMode([long]$Now,[bool]$HostFocused,[bool]$OwnFocused,[bool]$HostExists,[bool]$Interacting=$false) {
  if(!$script:rolePeekEnabled){$script:roleState.mode='legacy';$script:roleState.blurAt=$null;return 'legacy'}
  if(!$HostExists){$script:roleState.mode='hidden';$script:roleState.blurAt=$null;return 'hidden'}
  if($HostFocused){$script:roleState.mode='full';$script:roleState.blurAt=$null;return 'full'}
  if($OwnFocused -or $Interacting){return $script:roleState.mode}
  if($null-eq $script:roleState.blurAt){$script:roleState.blurAt=$Now}
  $script:roleState.mode=if($Now-$script:roleState.blurAt-ge $script:rolePeekDelaySeconds*1000){'peek'}else{'waiting'}
  return $script:roleState.mode
}
function Sync-WidgetRoleIdle {
  if(!$script:ui.Girl){return}
  $target=$null
  if($script:roleIdleEnabled -and [Windows.SystemParameters]::ClientAreaAnimation -and !$script:runtimeClosed -and !$script:peekTransition -and !$script:drag -and !$script:peekDrag){
    if($script:window.IsVisible){$target=$script:window}
    elseif($script:peekWindow.IsVisible -and $script:peekRenderedMode-eq 'peek'){$target=$script:peekWindow}
  }
  if($script:idleTarget-eq $target){return}
  $motion=$script:window.Resources['RoleIdle']
  if($script:idleTarget){$motion.Remove($script:idleTarget)}
  if($target){$motion.Begin($target,$true)}
  $script:idleTarget=$target
}
function Initialize-WidgetPeekWindow {
  $script:peekWindow=[Windows.Markup.XamlReader]::Parse(@'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" Title="GPT 娘 · 侧边陪伴" Width="140" Height="140" WindowStyle="None" ResizeMode="NoResize" AllowsTransparency="True" Background="Transparent" ShowActivated="False" ShowInTaskbar="False" Topmost="True">
 <Grid x:Name="PeekStage" ClipToBounds="True" Background="Transparent" Cursor="Hand" ToolTip="老大，我在这里陪你 · 点击聊天，右键设置">
  <Image x:Name="OriginalGirl" Stretch="Uniform" Opacity="0" RenderTransformOrigin="0.5,0.5" IsHitTestVisible="False"/>
  <Grid x:Name="PeekPose" RenderTransformOrigin="0.5,0.5" IsHitTestVisible="False">
   <Grid RenderTransformOrigin="0.935,0.68">
    <Grid.RenderTransform><TransformGroup><ScaleTransform x:Name="Breathe"/><RotateTransform x:Name="Lean"/></TransformGroup></Grid.RenderTransform>
    <Image x:Name="PeekGirl" Stretch="Uniform"/>
    <Viewbox x:Name="Blink" Opacity="0">
      <Canvas Width="1254" Height="1254">
        <Path Fill="#FFF1E6" Data="M485,799 Q574,721 642,713 Q690,735 698,812 Q701,876 632,890 Q550,905 506,819 Z M778,635 Q860,581 945,572 L963,611 Q995,705 931,747 Q829,792 793,677 L779,677 Z"/>
        <Path Fill="#FAF9FF" Data="M469,811 L513,778 L506,830 L469,854 Z M937,568 L971,569 L975,631 L955,617 Z"/>
        <Path Fill="#503654" Data="M510,765 Q503,826 557,869 Q506,850 498,803 Z M928,570 Q955,599 965,666 L961,602 Z"/>
        <Path Fill="#35223F" Data="M494,815 Q582,856 679,774 Q628,865 519,836 L493,844 L504,830 Z M793,687 Q887,703 950,625 L947,644 L962,637 L945,660 Q883,744 793,687 Z"/>
      </Canvas>
    </Viewbox>
   </Grid>
  </Grid>
 </Grid>
</Window>
'@)
  $script:peekImage=$script:peekWindow.FindName('PeekGirl');$script:peekPose=$script:peekWindow.FindName('PeekPose')
  $script:peekOriginalImage=$script:peekWindow.FindName('OriginalGirl');$script:peekStage=$script:peekWindow.FindName('PeekStage')
  if($script:ui.Girl){$script:peekOriginalImage.Source=$script:ui.Girl.Source}
  $image=[Windows.Media.Imaging.BitmapImage]::new();$image.BeginInit();$image.CacheOption='OnLoad';$image.DecodePixelWidth=280;$image.UriSource=[Uri](Join-Path $script:appDir 'assets\gpt-niang-side-peek-b2.png');$image.EndInit();$image.Freeze()
  $script:peekImage.Source=$image
  $converted=[Windows.Media.Imaging.FormatConvertedBitmap]::new($image,[Windows.Media.PixelFormats]::Bgra32,$null,0)
  $script:peekStride=$image.PixelWidth*4;$script:peekPixels=New-Object byte[] ($script:peekStride*$image.PixelHeight);$converted.CopyPixels($script:peekPixels,$script:peekStride,0)
  $script:peekHandle=[Windows.Interop.WindowInteropHelper]::new($script:peekWindow).EnsureHandle()
  $extended=[GptWidgetNative]::GetWindowLongPtr($script:peekHandle,-20).ToInt64()
  [GptWidgetNative]::SetWindowLongPtr($script:peekHandle,-20,[IntPtr]($extended-bor 0x08000000-bor 0x80))|Out-Null
  $script:peekMessageHook=[GptWidgetMessages]::Filter([Windows.Interop.HwndSourceHook]{param($hwnd,$msg,$w,$l,[ref]$handled)
    if($script:peekTransition.Returning){$handled.Value=$true;return [IntPtr](-1)}
    if($msg-eq 0x84 -and !$script:peekDrag){
      $packed=$l.ToInt64();$x=[int]($packed-band 65535);$y=[int](($packed-shr 16)-band 65535)
      if($x-ge 32768){$x-=65536};if($y-ge 32768){$y-=65536}
      $hit=$false
      if($script:peekImage.Opacity-gt 0.05){$hit=Test-WidgetPeekHit ($script:peekImage.PointFromScreen([Windows.Point]::new($x,$y)))}
      if(!$hit -and $script:peekOriginalImage.Opacity-gt 0.05){$hit=Test-WidgetImageHit ($script:peekOriginalImage.PointFromScreen([Windows.Point]::new($x,$y))) $script:peekOriginalImage $script:alphaPixels $script:alphaStride}
      if(!$hit){$handled.Value=$true;return [IntPtr](-1)}
    }
    return [IntPtr]::Zero
  },$false)
  [Windows.Interop.HwndSource]::FromHwnd($script:peekHandle).AddHook($script:peekMessageHook)
  $script:peekStage.Add_MouseLeftButtonDown({param($sender,$event)
    $cursor=[GptWidgetNative+Point]::new();[GptWidgetNative]::GetCursorPos([ref]$cursor)|Out-Null
    Start-WidgetPeekDrag $cursor.X $cursor.Y $sender;$event.Handled=$true
  })
  $script:peekStage.Add_MouseMove({param($sender,$event)
    if(!$script:peekDrag){return}
    $cursor=[GptWidgetNative+Point]::new();[GptWidgetNative]::GetCursorPos([ref]$cursor)|Out-Null
    Move-WidgetPeekDrag $cursor.X $cursor.Y;$event.Handled=$true
  })
  $script:peekStage.Add_MouseLeftButtonUp({param($sender,$event)Complete-WidgetPeekDrag;$event.Handled=$true})
  $script:peekStage.Add_LostMouseCapture({if($script:peekDrag){Complete-WidgetPeekDrag $false}})
  $script:peekStage.Add_MouseRightButtonUp({param($sender,$event)Open-WidgetMenu;$event.Handled=$true})
  $script:peekWindow.Add_Closing({param($sender,$event)if(!$script:runtimeClosed){$event.Cancel=$true;$sender.Hide()}})
}
function Test-WidgetPeekHit([Windows.Point]$Point) {
  return Test-WidgetImageHit $Point $script:peekImage $script:peekPixels $script:peekStride
}
function Test-WidgetImageHit([Windows.Point]$Point,$Control,[byte[]]$Pixels,[int]$Stride) {
  $image=$Control.Source;$width=$Control.ActualWidth;$height=$Control.ActualHeight
  if(!$image -or !$Pixels){return $false}
  if($width-le 0 -or $height-le 0 -or $Point.X-lt 0 -or $Point.Y-lt 0 -or $Point.X-ge $width -or $Point.Y-ge $height){return $false}
  $x=[int][Math]::Floor($Point.X/$width*$image.PixelWidth);$y=[int][Math]::Floor($Point.Y/$height*$image.PixelHeight)
  return $Pixels[$y*$Stride+$x*4+3]-ge 16
}
function Save-WidgetFullRoleBounds($X,$Y,$Width,$Height) {
  if($null-eq $X){
    $rect=[GptWidgetNative]::Frame($script:widgetHandle)
    $X=$rect.Left;$Y=$rect.Top;$Width=$rect.Right-$X;$Height=$rect.Bottom-$Y
  }
  if($Width-le 0 -or $Height-le 0){return}
  # Use the unanimated design canvas, even if the app started out of focus.
  $root=$script:ui.Root;$girl=$script:ui.Girl;$facing=$script:ui.FacingScale.ScaleX
  $scale=[Math]::Min($Width/$script:designWidth,$Height/$script:designHeight)
  $left=[Windows.Controls.Canvas]::GetLeft($girl)
  if($facing-lt 0){$left=$root.Width-$left-$girl.Width}
  $left=$X+([Windows.Controls.Canvas]::GetLeft($root)+$left)*$scale
  $top=$Y+([Windows.Controls.Canvas]::GetTop($root)+[Windows.Controls.Canvas]::GetTop($girl))*$scale
  $script:fullRoleBounds=@{X=$left;Y=$top;Width=$girl.Width*$scale;Height=$girl.Height*$scale;Facing=$facing}
  $script:fullRoleAnchor=@{X=$X;Y=$Y;Width=$Width;Height=$Height}
}
function Get-WidgetRoleArea([double]$X,[double]$Y) {
  return [Windows.Forms.Screen]::FromPoint([Drawing.Point]::new([int]$X,[int]$Y)).WorkingArea
}
function Get-WidgetPeekPlacement($Area,$Bounds,$Position,[string]$Side='right',[bool]$Dock=$script:rolePeekDock) {
  $middle=($Area.Left+$Area.Right)/2
  if($Position){$centerX=$Position.X+70;$centerY=$Position.Y+70}
  elseif($Bounds){$centerX=$Bounds.X+$Bounds.Width/2;$centerY=$Bounds.Y+$Bounds.Height/2}
  else{$centerX=$middle;$centerY=($Area.Top+$Area.Bottom)/2}
  if($Dock -and $Bounds){$centerY=$Bounds.Y+$Bounds.Height/2}
  if($centerX-ne $middle){$Side=if($centerX-lt $middle){'left'}else{'right'}}
  $x=if(!$Dock -and ($Position -or $Bounds)){$centerX-70}elseif($Side-eq 'left'){$Area.Left}else{$Area.Right-140}
  return @{X=[Math]::Max($Area.Left,[Math]::Min($Area.Right-140,$x));Y=[Math]::Max($Area.Top,[Math]::Min($Area.Bottom-140,$centerY-70));Width=140;Height=140;Side=$Side}
}
function Test-WidgetPeekOrigin($Position,$Origin) {
  if(!$Position -or !$Origin -or $null-eq $Position.OriginWidth){return $true}
  foreach($name in @('X','Y','Width','Height')){if([Math]::Abs($Position[('Origin'+$name)]-$Origin[$name])-gt 2){return $false}}
  return $true
}
function Get-WidgetRoleOrigin {
  if($script:fullRoleAnchor){return $script:fullRoleAnchor};return $script:fullRoleBounds
}
function Get-WidgetPeekTarget([bool]$Dock=$script:rolePeekDock) {
  $origin=Get-WidgetRoleOrigin
  if($script:rolePeekPosition -and !(Test-WidgetPeekOrigin $script:rolePeekPosition $origin)){$script:rolePeekPosition=$null;Save-Settings}
  if($script:rolePeekPosition -and $origin -and $null-eq $script:rolePeekPosition.OriginWidth){
    foreach($name in @('X','Y','Width','Height')){$script:rolePeekPosition[('Origin'+$name)]=$origin[$name]};Save-Settings
  }
  if($script:rolePeekPosition){$x=$script:rolePeekPosition.X+70;$y=$script:rolePeekPosition.Y+70}
  elseif($script:fullRoleBounds){$x=$script:fullRoleBounds.X+$script:fullRoleBounds.Width/2;$y=$script:fullRoleBounds.Y+$script:fullRoleBounds.Height/2}
  else{$area=[Windows.Forms.Screen]::FromHandle($script:hostHandle).WorkingArea;$x=($area.Left+$area.Right)/2;$y=($area.Top+$area.Bottom)/2}
  $area=Get-WidgetRoleArea $x $y
  $target=Get-WidgetPeekPlacement $area $script:fullRoleBounds $script:rolePeekPosition $script:rolePeekSide $Dock
  $script:rolePeekSide=$target.Side;return $target
}
function Get-WidgetPeekFrame {
  $rect=[GptWidgetNative]::Frame($script:peekHandle)
  return @{X=$rect.Left;Y=$rect.Top;Width=$rect.Right-$rect.Left;Height=$rect.Bottom-$rect.Top}
}
function Set-WidgetPeekPosition($Frame) {
  $origin=Get-WidgetRoleOrigin
  $script:rolePeekPosition=@{X=$Frame.X+($Frame.Width-140)/2;Y=$Frame.Y+($Frame.Height-140)/2;OriginX=$origin.X;OriginY=$origin.Y;OriginWidth=$origin.Width;OriginHeight=$origin.Height}
  # Preserve the free drop point so switching docking off restores it.
  $target=Get-WidgetPeekTarget $false
  $script:rolePeekPosition.X=$target.X;$script:rolePeekPosition.Y=$target.Y
}
function Set-WidgetPeekSide([string]$Side) {
  Stop-WidgetPeekTransition
  $script:rolePeekSide=$Side
  if($script:peekWindow -and $script:peekWindow.IsVisible){$bounds=Get-WidgetPeekFrame}else{$bounds=$script:fullRoleBounds}
  if($bounds){
    $area=Get-WidgetRoleArea ($bounds.X+$bounds.Width/2) ($bounds.Y+$bounds.Height/2)
    $x=if($Side-eq 'left'){$area.Left}else{$area.Right-140}
    Set-WidgetPeekPosition @{X=$x;Y=$bounds.Y+($bounds.Height-140)/2;Width=140;Height=140}
  }else{$script:rolePeekPosition=$null}
  Save-Settings;Update-WidgetSettingsMenu;Tick-Widget
}
function Start-WidgetPeekDrag([double]$X,[double]$Y,$Control) {
  $script:peekDrag=@{X=$X;Y=$Y;Frame=(Get-WidgetPeekFrame);Moved=$false;Control=$Control}
  Stop-WidgetPeekTransition
  Sync-WidgetRoleIdle
  if($Control){$Control.CaptureMouse()|Out-Null}
}
function Get-WidgetPeekDragFrame($Area,$Frame,[double]$Dx,[double]$Dy) {
  return @{X=[Math]::Max($Area.Left,[Math]::Min($Area.Right-$Frame.Width,$Frame.X+$Dx));Y=[Math]::Max($Area.Top,[Math]::Min($Area.Bottom-$Frame.Height,$Frame.Y+$Dy));Width=$Frame.Width;Height=$Frame.Height}
}
function Move-WidgetPeekDrag([double]$X,[double]$Y) {
  if(!$script:peekDrag){return}
  $dx=$X-$script:peekDrag.X;$dy=$Y-$script:peekDrag.Y
  if(!$script:peekDrag.Moved -and $dx*$dx+$dy*$dy-lt 9){return}
  $script:peekDrag.Moved=$true
  Set-WidgetRoleFrame (Get-WidgetPeekDragFrame (Get-WidgetRoleArea $X $Y) $script:peekDrag.Frame $dx $dy)
  Position-WidgetChatPanel
}
function Complete-WidgetPeekDrag([bool]$OpenChat=$true) {
  if(!$script:peekDrag){return}
  $drag=$script:peekDrag;$script:peekDrag=$null
  if($drag.Moved){Set-WidgetPeekPosition (Get-WidgetPeekFrame);Save-Settings}
  if($drag.Control){$drag.Control.ReleaseMouseCapture()}
  if($drag.Moved -and $script:roleState.mode-eq 'peek'){Set-WidgetPeekMode 'peek'}
  Sync-WidgetRoleIdle
  if(!$drag.Moved -and $OpenChat){Open-WidgetChatPanel}
}
function Set-WidgetRoleFrame($Frame) {
  $dpi=[GptWidgetNative]::GetDpiForWindow($script:peekHandle)/96.0;if($dpi-le 0){$dpi=1}
  $current=Get-WidgetPeekFrame
  $facing=if($script:rolePeekSide-eq 'left'){-1}else{1}
  # Include the antialiased fingertips, so both hands touch the last physical column.
  $shift=if($script:rolePeekDock){$facing*10.0/$dpi}else{0}
  $matrix=$script:peekPose.RenderTransform.Value
  if($matrix.M11-ne $facing -or $matrix.OffsetX-ne $shift){
    $script:peekPose.RenderTransform=[Windows.Media.MatrixTransform]::new($facing,0,0,1,$shift,0)
  }
  Set-WidgetDesktopLayer $script:peekHandle $true
  if($current.Width-ne [int]$Frame.Width -or $current.Height-ne [int]$Frame.Height -or [Math]::Abs($script:peekWindow.Width-$Frame.Width/$dpi)-gt 0.01 -or [Math]::Abs($script:peekWindow.Height-$Frame.Height/$dpi)-gt 0.01){
    $script:peekWindow.Width=$Frame.Width/$dpi;$script:peekWindow.Height=$Frame.Height/$dpi
    [GptWidgetNative]::SetWindowPos($script:peekHandle,[IntPtr]::Zero,[int]$Frame.X,[int]$Frame.Y,[int]$Frame.Width,[int]$Frame.Height,0x14)|Out-Null
    $script:peekWindow.UpdateLayout()
  }elseif($current.X-ne [int]$Frame.X -or $current.Y-ne [int]$Frame.Y){
    [GptWidgetNative]::SetWindowPos($script:peekHandle,[IntPtr]::Zero,[int]$Frame.X,[int]$Frame.Y,0,0,0x15)|Out-Null
  }
  if(!$script:peekWindow.IsVisible){$script:peekWindow.Show()}
}
function Start-WidgetPeekTransition($From,$To,[double]$Duration,[bool]$Returning=$false) {
  $script:peekTransition=@{From=$From;To=$To;Returning=$Returning;Clock=[Diagnostics.Stopwatch]::StartNew();Duration=$Duration;OriginalFrom=$script:peekOriginalImage.Opacity;PeekFrom=$script:peekImage.Opacity}
  $script:peekRenderedMode='transition'
  if(!$script:peekTransitionTimer){
    $script:peekTransitionTimer=[Windows.Threading.DispatcherTimer]::new()
    $script:peekTransitionTimer.Interval=[TimeSpan]::FromMilliseconds(16)
    $script:peekTransitionTimer.Add_Tick({
      try{Tick-WidgetPeekTransition}catch{
        Stop-WidgetPeekTransition
        $script:peekWindow.Hide();$script:peekRenderedMode='hidden'
        [IO.File]::WriteAllText((Join-Path $script:dataDir 'display-error.txt'),$_.Exception.Message)
      }
    })
  }
  $script:peekTransitionTimer.Start();Tick-WidgetPeekTransition
}
function Stop-WidgetPeekTransition {
  if($script:peekTransitionTimer){$script:peekTransitionTimer.Stop()}
  if($script:peekTransition.Returning){$script:ui.Root.Visibility='Visible'}
  $script:peekTransition=$null
}
function Tick-WidgetPeekTransition([double]$ElapsedMs=-1) {
  $state=$script:peekTransition
  if(!$state){return}
  if($ElapsedMs-lt 0){$ElapsedMs=$state.Clock.Elapsed.TotalMilliseconds}
  $t=[Math]::Min(1.0,$ElapsedMs/$state.Duration)
  $from=$state.From;$to=$state.To
  # Finish shrinking before the glide ends. Keep the outer edge and vertical center anchored.
  $move=$t*$t*(3-2*$t)
  $s=if($state.Returning){[Math]::Max(0.0,1.5*$t-0.5)}elseif($from.Width-gt $to.Width){[Math]::Min(1.0,$t*1.5)}else{$t}
  $size=$s*$s*(3-2*$s)
  $x=$from.X+($to.X-$from.X)*$move
  if($script:rolePeekSide-eq 'right'){$x+=($from.Width-$to.Width)*($size-$move)}
  $y=$from.Y+($to.Y-$from.Y)*$move+($from.Height-$to.Height)*($size-$move)/2
  $frame=@{X=$x;Y=$y;Width=$from.Width+($to.Width-$from.Width)*$size;Height=$from.Height+($to.Height-$from.Height)*$size}
  Set-WidgetRoleFrame $frame
  # Keep the two different face angles superimposed only briefly.
  $p=[Math]::Min(1.0,[Math]::Max(0.0,($t-0.36)/0.18))
  $fade=$p*$p*(3-2*$p)
  $end=[int]$state.Returning
  $script:peekOriginalImage.Opacity=$state.OriginalFrom*(1-$fade)+$end*$fade
  $script:peekImage.Opacity=$state.PeekFrom*(1-$fade)+(1-$end)*$fade
  if($t-ge 1){
    Stop-WidgetPeekTransition
    if(!$state.Returning){$script:peekRenderedMode='peek'}
    elseif($script:window.IsVisible){$script:peekWindow.Hide();$script:peekRenderedMode='hidden'}
    else{$script:peekRenderedMode='waiting'}
    Sync-WidgetRoleIdle
  }
  Position-WidgetChatPanel
}
function Set-WidgetPeekMode([string]$Mode) {
  if($script:peekDelayTimer){$script:peekDelayTimer.Stop()}
  $animate=$script:roleTransitionEnabled -and [Windows.SystemParameters]::ClientAreaAnimation
  if($Mode-notin @('waiting','peek')){
    if($script:peekDrag){Complete-WidgetPeekDrag $false}
    if($Mode-eq 'full' -and $animate -and $script:peekWindow.IsVisible -and $script:fullRoleBounds -and $script:peekOriginalImage.Source -and $script:peekRenderedMode-in @('peek','transition')){
      $target=$script:fullRoleBounds
      $to=$script:peekTransition.To
      if($script:peekTransition.Returning -and $to.X-eq $target.X -and $to.Y-eq $target.Y -and $to.Width-eq $target.Width){return}
      $from=Get-WidgetPeekFrame
      $distance=[Math]::Max([Math]::Abs($from.X-[int]$target.X),[Math]::Abs($from.Y-[int]$target.Y))
      if($script:peekImage.Opacity-gt 0 -or $distance-gt 1 -or [Math]::Abs($from.Width-$target.Width)-gt 1){
        $script:ui.Root.Visibility='Hidden'
        $script:peekOriginalImage.RenderTransform=[Windows.Media.ScaleTransform]::new($target.Facing,1)
        Start-WidgetPeekTransition $from $target (220+[Math]::Min(140.0,$distance*0.20)) $true
        return
      }
    }
    Stop-WidgetPeekTransition
    if($script:ui.Root){$script:ui.Root.Visibility='Visible'}
    if($script:peekWindow -and $script:peekWindow.IsVisible){$script:peekWindow.Hide()}
    $script:peekRenderedMode='hidden';return
  }
  if(!$script:peekWindow){Initialize-WidgetPeekWindow}
  if($script:peekDrag){return}
  $target=Get-WidgetPeekTarget
  if($Mode-eq 'waiting' -or ($animate -and $script:peekRenderedMode-eq 'hidden' -and $script:window.IsVisible)){
    if($script:peekRenderedMode-ne 'waiting' -and !$script:peekTransition.Returning){
      Stop-WidgetPeekTransition
      $hasOriginal=$script:fullRoleBounds -and $script:peekOriginalImage.Source
      $script:peekOriginalImage.Opacity=$(if($hasOriginal){1}else{0});$script:peekImage.Opacity=$(if($hasOriginal){0}else{1})
      if($hasOriginal){$script:peekOriginalImage.RenderTransform=[Windows.Media.ScaleTransform]::new($script:fullRoleBounds.Facing,1);Set-WidgetRoleFrame $script:fullRoleBounds}else{Set-WidgetRoleFrame $target}
      $script:peekRenderedMode='waiting'
    }
    if($Mode-eq 'waiting'){
      # Recheck focus at the selected deadline, independent of the 1 s fallback tick.
      $remaining=$script:roleState.blurAt+$script:rolePeekDelaySeconds*1000-[DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
      if($null-ne $script:roleState.blurAt -and $remaining-gt 0){
        if(!$script:peekDelayTimer){
          $script:peekDelayTimer=[Windows.Threading.DispatcherTimer]::new()
          $script:peekDelayTimer.Add_Tick({$script:peekDelayTimer.Stop();Invoke-WidgetTimerTick})
        }
        $script:peekDelayTimer.Interval=[TimeSpan]::FromMilliseconds([Math]::Ceiling($remaining))
        $script:peekDelayTimer.Start()
      }
      return
    }
  }
  if($script:peekTransition){
    if($animate -and !$script:peekTransition.Returning -and $script:peekTransition.To.X-eq $target.X -and $script:peekTransition.To.Y-eq $target.Y){return}
    Stop-WidgetPeekTransition
  }
  if($animate -and $script:peekRenderedMode-ne 'hidden'){
    $from=Get-WidgetPeekFrame
    $distance=[Math]::Max([Math]::Abs($from.X-[int]$target.X),[Math]::Abs($from.Y-[int]$target.Y))
    if($script:peekOriginalImage.Opacity-gt 0 -or $distance-gt 1 -or $from.Width-ne 140){
      $base=if($script:peekOriginalImage.Opacity-gt 0){290}else{160}
      $duration=$base+[Math]::Min(150.0,$distance*0.22)
      Start-WidgetPeekTransition $from $target $duration;return
    }
  }
  Set-WidgetRoleFrame $target;$script:peekOriginalImage.Opacity=0;$script:peekImage.Opacity=1;$script:peekRenderedMode='peek'
  if($script:context -and $script:context.IsOpen){Set-WidgetMenuBounds;Position-WidgetMenuToHost}
}

function Get-WidgetMenuAnchor {
  if($script:peekWindow -and $script:peekWindow.IsVisible -and !$script:window.IsVisible){
    $dpi=[GptWidgetNative]::GetDpiForWindow($script:peekHandle)/96.0;if($dpi-le 0){$dpi=1}
    return @{Target=$script:peekStage;Frame=[Windows.Forms.Screen]::FromHandle($script:peekHandle).WorkingArea;Dpi=$dpi;Side=$script:rolePeekSide}
  }
  return @{Target=$script:ui.MenuButton;Frame=(Get-WidgetPlacementFrame);Dpi=(Get-WidgetPlacementDpi);Side=$script:side}
}
Initialize-WidgetRoleBehavior
