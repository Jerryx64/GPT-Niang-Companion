param([string]$TestRoot=$PSScriptRoot,[string]$WidgetSource)
$ErrorActionPreference='Stop'
if(!$WidgetSource){$WidgetSource=Join-Path (Split-Path $TestRoot -Parent) 'widget.ps1'}
$source=[IO.File]::ReadAllText($WidgetSource,[Text.Encoding]::UTF8)
$tokens=$null;$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseInput($source,[ref]$tokens,[ref]$errors)
if($errors.Count){throw ($errors|Out-String)}
$move=$ast.Find({param($node)$node-is [Management.Automation.Language.AssignmentStatementAst] -and $node.Left.Extent.Text-eq '$pressMove'},$true)
$pressMove=[ScriptBlock]::Create($move.Right.Extent.Text.Trim().Substring(1,$move.Right.Extent.Text.Trim().Length-2))
$tick=$ast.Find({param($node)$node-is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name-eq 'Tick-Widget'},$true)
. ([ScriptBlock]::Create($tick.Extent.Text))
Add-Type -TypeDefinition @'
using System;
public static class GptWidgetNative {
 public static IntPtr ObservedHost;
 public struct Point {public int X,Y;}
 public struct Rect {public int Left,Top,Right,Bottom;}
 public static Rect Frame(IntPtr h){return new Rect{Left=0,Top=0,Right=8000,Bottom=6000};}
 public static int X,Y,Width,Height,Calls,Top;public static uint Flags;
 public static bool GetCursorPos(out Point point){point=new Point{X=X,Y=Y};return true;}
 public static bool SetWindowPos(IntPtr h,IntPtr after,int x,int y,int width,int height,uint flags){Top=y;Width=width;Height=height;Flags=flags;Calls++;return true;}
 public static IntPtr GetForegroundWindow(){return new IntPtr(1);}
 public static IntPtr GetAncestor(IntPtr h,uint flags){return h;}
 public static bool IsWindow(IntPtr h){return true;}
 public static bool IsIconic(IntPtr h){return false;}
}
public static class GptWidgetZOrderNative {public static bool Minimized; public static bool VisibleSurface(IntPtr h){return !Minimized;}}
public static class GptWidgetMemory {public static void Check(long now){}}
'@
function Get-WidgetPlacementFrame {return [pscustomobject]@{Left=0;Top=0;Right=$script:frameWidth;Bottom=$script:frameHeight}}
function Get-WidgetPlacementDpi {return $script:testDpi}
function Set-Facing {}
# Actual physical sizing is exercised against real HWNDs by display/size tests.
function Set-WidgetPixelSize {}
$validFrame=$ast.Find({param($n)$n-is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name-eq 'Test-WidgetPlacementFrame'},$true)
. ([ScriptBlock]::Create($validFrame.Extent.Text))
$script:designWidth=378;$script:designHeight=378
Add-Type -AssemblyName PresentationFramework,PresentationCore,WindowsBase
$xaml=Join-Path (Split-Path $WidgetSource -Parent) 'widget.xaml'
$layout=[Windows.Markup.XamlReader]::Parse([IO.File]::ReadAllText($xaml))
$script:ui=@{}
foreach($name in @('Root','Girl','Bubble','BubbleShape','Tail','TailNear','ChatButton')){$script:ui[$name]=$layout.FindName($name)}
$vertical=$ast.Find({param($n)$n-is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name-eq 'Set-WidgetVerticalPlacement'},$true)
. ([ScriptBlock]::Create($vertical.Extent.Text))
function Tick-Scene {}
function Tick-WidgetUpdater {}
function Ensure-QuotaWorker {}
function Test-WidgetHostReady {return $true}
function Set-WidgetAboveHost {}
function Set-WidgetDesktopLayer {}
function Request-Refresh {}
# Keep this native-size fixture focused on legacy placement; role/chat behavior
# has separate real WPF transition and drag coverage.
function Save-WidgetFullRoleBounds($x,$y,$w,$h){$script:projectedY=$y-$script:roleLiftPx}
function Resolve-WidgetRoleMode {return 'legacy'}
function Set-WidgetPeekMode {}
function Sync-WidgetRoleIdle {}
function Set-MenuVisible {}
function Set-WidgetChatMode {throw 'Placement must not override the chat collapse preference'}
function Position-WidgetChatPanel {}
function Tick-WidgetChatBehavior {}
function Assert-SizeAfterNativeMove([string]$Context){
  # Reproduce the failure when the host DPI differs from the WPF window DPI:
  # WM_SIZE feeds a native resize back into Window.Width/Height in its own DIPs.
  if(([GptWidgetNative]::Flags-band 1)-eq 0){
    $script:window.Width=[GptWidgetNative]::Width
    $script:window.Height=[GptWidgetNative]::Height
  }
  if($script:window.Width-ne 378 -or $script:window.Height-ne 378){throw ('Window size changed during '+$Context+' at DPI '+$script:testDpi)}
  if($script:scale-ne 1){throw 'Placement changed the user scale.'}
}
$script:hostHandle=[IntPtr](1);$script:widgetHandle=[IntPtr](2)
$script:hostReadiness=[pscustomobject]@{desktopStarted=$true}
$script:context=[pscustomobject]@{IsOpen=$false}
$script:hostFollower=New-Object PSObject
$script:hostFollower|Add-Member ScriptMethod Configure {}
$script:hostFollower|Add-Member ScriptMethod Suspend {}
$script:lastForeground=[IntPtr](1);$script:attachedHost=[IntPtr](1)
$script:lastPresence=[DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()+3600000
$script:dataDir=$TestRoot
$cases=0
$script:frameWidth=8000;$script:frameHeight=6000
foreach($follow in @($true,$false)){
  foreach($dpi in @(1.0,1.5,2.0)){
    $script:testDpi=$dpi;$script:followHost=$follow
    $script:window=[pscustomobject]@{Width=378;Height=378;IsVisible=$true}
    $script:window|Add-Member ScriptMethod UpdateLayout {}
    $script:scale=1.0;$script:displayScale=1.0
    $script:offsetLeft=20;$script:offsetRight=0;$script:offsetBottom=0;$script:anchor='free'
    $script:desktopLeft=100;$script:desktopTop=100
    $script:drag=@{x=0;y=0;left=100;top=100;moved=$false}
    $event=[pscustomobject]@{Handled=$false}
    for($i=0;$i-lt 20;$i++){
      [GptWidgetNative]::X=100+$i*10;[GptWidgetNative]::Y=100+$i*7
      $before=[GptWidgetNative]::Calls
      & $pressMove $null $event
      if([GptWidgetNative]::Calls-ne $before+1){throw 'Drag did not move the native window.'}
      Assert-SizeAfterNativeMove 'dragging'
    }
    $script:drag=$null
    for($i=0;$i-lt 20;$i++){
      $script:lastPosition=$null;$before=[GptWidgetNative]::Calls
      Tick-Widget
      if([GptWidgetNative]::Calls-ne $before+1){throw 'Placement tick did not move the native window.'}
      Assert-SizeAfterNativeMove 'placement ticks'
    }
    $script:drag=@{x=0;y=0;left=100;top=0;moved=$true}
    foreach($cursorY in @(-1,-54,-140,-450)){
      [GptWidgetNative]::Y=$cursorY
      & $pressMove $null $event
      $expected=[Math]::Max(0,$cursorY+156*$dpi)
      $head=[GptWidgetNative]::Top+([Windows.Controls.Canvas]::GetTop($script:ui.Root)+142)*$dpi
      if([Math]::Abs($head-$expected)-gt 1 -or [GptWidgetNative]::Top-lt 0){throw "Top drag stopped early at $head, expected $expected"}
      Assert-SizeAfterNativeMove 'top edge drag'
    }
    $script:drag=$null;Tick-Widget
    if([GptWidgetNative]::Top-ne 0 -or $script:roleLiftPx-ne 156*$dpi){throw "Top drag snapped back at DPI $dpi"}
    $bubbleTop=[Windows.Controls.Canvas]::GetTop($script:ui.Root)+[Windows.Controls.Canvas]::GetTop($script:ui.Bubble)
    $shape=$script:ui.BubbleShape
    $extent=$shape.RenderTransform.TransformBounds($shape.Data.Bounds)
    if($bubbleTop-lt 192 -or $bubbleTop+$extent.Bottom+$shape.StrokeThickness/2-gt 378){throw 'Quota bubble escaped the lower part of the canvas'}
    $script:offsetBottom=0;$script:desktopTop=100;Tick-Widget
    if($script:roleLiftPx -or [Windows.Controls.Canvas]::GetTop($script:ui.Root)-ne 14){throw 'Normal pose was not restored'}
    $cases++
  }
}
Write-Output ('PASS: '+$cases+' host/desktop DPI cases preserve 100% size through 20 drags and 20 placement ticks each')
$script:followHost=$true;$script:testDpi=1.25
$script:window|Add-Member ScriptMethod Hide {$this.IsVisible=$false}
$script:window|Add-Member ScriptMethod Show {$this.IsVisible=$true}
$script:frameWidth=2;$script:frameHeight=2
$script:chatCollapseOnBlur=$false;$script:chatPanel=[pscustomobject]@{Owner=$script:window}
$script:lastPosition=$null
Tick-Widget
if($script:chatPanel.Owner){throw 'The hidden character still owns the open panel'}
if($script:window.IsVisible){throw 'Transient 2x2 host frame was treated as usable'}
Assert-SizeAfterNativeMove 'transient 2x2 host'
if($script:displayScale-ne 1){throw 'Transient host frame changed saved display scale'}
$script:frameWidth=8000;$script:frameHeight=6000
Tick-Widget
if(!$script:window.IsVisible){throw 'Widget did not recover after valid host frame returned'}
Assert-SizeAfterNativeMove 'host restart recovery'
Write-Output 'PASS: temporary 2x2 host hides without resizing; valid host restores the existing size'
$script:followHost=$false;$script:hostReadiness.desktopStarted=$false
[GptWidgetZOrderNative]::Minimized=$true
$script:window.Hide();$script:desktopTop=-58;$script:lastPosition=$null;$script:projectedY=$null
Tick-Widget
if($script:projectedY-ne -58 -or $script:window.IsVisible){throw 'Project desktop pose on a minimized cold start without displaying the full window'}
Write-Output 'PASS: minimized startup preserves desktop pose coordinates'
