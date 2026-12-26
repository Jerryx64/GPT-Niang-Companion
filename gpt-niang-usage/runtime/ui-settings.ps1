function Open-QuoteEditor {
  if($script:quoteEditor -and $script:quoteEditor.IsVisible){$script:quoteEditor.Activate()|Out-Null;return}
  $editor=[Windows.Markup.XamlReader]::Parse(@'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
 Title="GPT 娘 · 我的语录" Width="540" Height="480" MinWidth="440" MinHeight="340" ShowInTaskbar="False"
 FontFamily="Microsoft YaHei UI" FontSize="14" Background="#FAF8FD" WindowStartupLocation="CenterScreen">
 <Grid Margin="22">
  <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
  <TextBlock Margin="0,0,0,14" TextWrapping="Wrap" Foreground="#745A98" Text="一行一句语录。想让某句更常出现，可写：3 | 这句语录。"/>
  <TextBox x:Name="Lines" Grid.Row="1" AcceptsReturn="True" AcceptsTab="True" VerticalScrollBarVisibility="Auto" TextWrapping="Wrap" FontSize="16" Padding="12" Background="White" BorderBrush="#DDD4EA"/>
  <TextBlock x:Name="Feedback" Grid.Row="2" Margin="0,12,0,10" Foreground="#745A98" TextWrapping="Wrap"/>
  <Grid Grid.Row="3">
   <Button x:Name="Defaults" Content="恢复内置语录" Padding="12,6" HorizontalAlignment="Left"/>
   <StackPanel Orientation="Horizontal" HorizontalAlignment="Right">
    <Button x:Name="Save" Content="保存" Padding="20,6" Margin="0,0,10,0"/>
    <Button x:Name="Done" Content="关闭" Padding="20,6"/>
   </StackPanel>
  </Grid>
 </Grid>
</Window>
'@)
  $script:quoteEditor=$editor
  $editor.Owner=$script:window
  $lines=$editor.FindName('Lines');$feedback=$editor.FindName('Feedback')
  $current=Get-WidgetQuoteSettings $script:dataDir
  $lines.Text=($current.quotes|ForEach-Object{if($_.weight-eq 1){$_.text}else{([string]$_.weight)+' | '+$_.text}})-join [Environment]::NewLine
  $feedback.Text=if($current.error){$current.error}else{'每条最多 200 字。语录在你的电脑上保存。'}
  $editor.FindName('Save').Add_Click({
    try{
      $rows=@(foreach($line in ($script:quoteEditor.FindName('Lines').Text -split '\r?\n')){
        $text=$line.Trim();if(!$text){continue}
        if($text-match '^\s*(\d+(?:\.\d+)?)\s*\|\s*(.+)$'){@{text=$Matches[2].Trim();weight=[double]::Parse($Matches[1],[Globalization.CultureInfo]::InvariantCulture)}}
        else{@{text=$text;weight=1}}
      })
      $saved=Save-WidgetQuotes $script:dataDir $rows
      $script:quoteEditor.FindName('Feedback').Text="已保存 $($saved.quotes.Count) 句。下一次点击气泡时就会使用。"
    }catch{$script:quoteEditor.FindName('Feedback').Text=$_.Exception.Message}
  })
  $editor.FindName('Defaults').Add_Click({
    try{
      $restored=Reset-WidgetQuotes $script:dataDir
      $script:quoteEditor.FindName('Lines').Text=($restored.quotes|ForEach-Object{$_.text})-join [Environment]::NewLine
      $script:quoteEditor.FindName('Feedback').Text='已恢复内置语录，你的旧列表已备份。'
    }catch{$script:quoteEditor.FindName('Feedback').Text=$_.Exception.Message}
  })
  $editor.FindName('Done').Add_Click({$script:quoteEditor.Close()})
  $editor.Add_KeyDown({param($sender,$event)if($event.Key-eq [Windows.Input.Key]::Escape){$sender.Close();$event.Handled=$true}})
  $editor.Show()
}

function Initialize-WidgetMenuPointer {
  if(!('GptNiangMenuPointer' -as [type])){Add-Type @'
using System;using System.ComponentModel;using System.Runtime.InteropServices;
public static class GptNiangMenuPointer {
 [StructLayout(LayoutKind.Sequential)] public struct Point {public int X,Y;}
 [StructLayout(LayoutKind.Sequential)] public struct Rect {public int Left,Top,Right,Bottom;}
 delegate IntPtr HookProc(int code,IntPtr message,IntPtr data);
 static readonly HookProc Callback=OnMouse;
 static IntPtr hook,clickedWindow;static IntPtr[] windows=new IntPtr[0];static bool clicked;
 [DllImport("user32.dll",SetLastError=true)] static extern IntPtr SetWindowsHookEx(int id,HookProc callback,IntPtr module,uint thread);
 [DllImport("user32.dll")] static extern bool UnhookWindowsHookEx(IntPtr value);
 [DllImport("user32.dll")] static extern IntPtr CallNextHookEx(IntPtr value,int code,IntPtr message,IntPtr data);
 [DllImport("kernel32.dll",CharSet=CharSet.Unicode)] static extern IntPtr GetModuleHandle(string name);
 [DllImport("user32.dll")] static extern IntPtr WindowFromPhysicalPoint(Point point);
 [DllImport("user32.dll")] static extern IntPtr GetAncestor(IntPtr window,uint flags);
 [DllImport("user32.dll")] static extern bool GetCursorPos(out Point point);
 [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr window,out Rect rect);
 [DllImport("user32.dll")] public static extern uint GetDpiForWindow(IntPtr window);
 [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr window,IntPtr after,int x,int y,int width,int height,uint flags);
 public static Point Cursor(){Point point;GetCursorPos(out point);return point;}
 public static Rect Frame(IntPtr window){Rect rect;GetWindowRect(window,out rect);return rect;}
 public static bool Active {get{return hook!=IntPtr.Zero;}}
 public static void Targets(IntPtr[] values){windows=values;}
 public static void Start(){Stop();hook=SetWindowsHookEx(14,Callback,GetModuleHandle(null),0);if(hook==IntPtr.Zero)throw new Win32Exception();}
 public static void Stop(){if(hook!=IntPtr.Zero){UnhookWindowsHookEx(hook);hook=IntPtr.Zero;}clicked=false;windows=new IntPtr[0];}
 public static bool TakeOutside(){if(!clicked)return false;clicked=false;foreach(IntPtr window in windows)if(window==clickedWindow)return false;return true;}
 static IntPtr OnMouse(int code,IntPtr message,IntPtr data){
  if(code>=0&&(message.ToInt32()==0x201||message.ToInt32()==0x204||message.ToInt32()==0x207||message.ToInt32()==0x20B)){
   Point point=(Point)Marshal.PtrToStructure(data,typeof(Point));clickedWindow=GetAncestor(WindowFromPhysicalPoint(point),2);clicked=true;
  }
  return CallNextHookEx(hook,code,message,data);
 }
 public static int[] Position(int x,int y,int width,int height,int left,int top,int right,int bottom,int gap){
  int px=x+gap;if(px+width>right-gap)px=x-width-gap;
  return new[]{Math.Max(left+gap,Math.Min(px,right-width-gap)),Math.Max(top+gap,Math.Min(y,bottom-height-gap))};
 }
}
'@}
  if(!$script:menuPointerTimer){
    $script:menuPointerTimer=New-Object Windows.Threading.DispatcherTimer
    $script:menuPointerTimer.Interval=[TimeSpan]::FromMilliseconds(50)
    $script:menuPointerTimer.Add_Tick({Update-WidgetMenuPointerTargets;if([GptNiangMenuPointer]::TakeOutside()){Close-WidgetSettingsMenu}})
  }
}
function Update-WidgetMenuPointerTargets {
  $handles=@()
  $source=[Windows.Interop.HwndSource]::FromVisual($script:context)
  if($source){$handles+=,$source.Handle}
  foreach($item in $script:settingsSubmenus){
    if(!$item.IsSubmenuOpen){continue}
    $popup=$item.Template.FindName('PART_Popup',$item)
    if($popup -and $popup.Child){$source=[Windows.Interop.HwndSource]::FromVisual($popup.Child);if($source){$handles+=,$source.Handle}}
  }
  [GptNiangMenuPointer]::Targets([IntPtr[]]$handles)
}

function Initialize-WidgetSettingsMenu {
  Initialize-WidgetMenuPointer
  $script:settingsMenuResources=[Windows.Markup.XamlReader]::Parse(@'
<ResourceDictionary xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml">
 <Style x:Key="SettingsItem" TargetType="MenuItem">
  <Setter Property="Foreground" Value="#443552"/><Setter Property="FontSize" Value="14.5"/>
  <Setter Property="Padding" Value="10,7"/><Setter Property="Margin" Value="0,1"/><Setter Property="Cursor" Value="Hand"/>
  <Setter Property="MinHeight" Value="36"/>
  <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="MenuItem">
   <Grid><Border x:Name="ItemBody" Background="Transparent" CornerRadius="8" Padding="{TemplateBinding Padding}">
    <Grid><Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="22"/></Grid.ColumnDefinitions>
     <ContentPresenter ContentSource="Header" RecognizesAccessKey="True" VerticalAlignment="Center"/>
     <TextBlock x:Name="CheckMark" Grid.Column="1" Text="✓" Foreground="#8461B0" FontSize="17" FontWeight="Bold" Visibility="Collapsed" VerticalAlignment="Center" HorizontalAlignment="Right"/>
     <TextBlock x:Name="SubmenuArrow" Grid.Column="1" Text="›" Foreground="#9C80B6" FontSize="22" Visibility="Collapsed" VerticalAlignment="Center" HorizontalAlignment="Right"/>
    </Grid>
   </Border>
   <Popup x:Name="PART_Popup" Placement="{Binding Tag, RelativeSource={RelativeSource TemplatedParent}, FallbackValue=Right, TargetNullValue=Right}" PlacementTarget="{Binding ElementName=ItemBody}" IsOpen="{Binding IsSubmenuOpen, RelativeSource={RelativeSource TemplatedParent}}" AllowsTransparency="True" Focusable="False" PopupAnimation="Fade">
    <Border x:Name="SubmenuBody" Background="#FFFCFF" BorderBrush="#DFD1EC" BorderThickness="1" CornerRadius="12" Padding="9,8" MinWidth="{DynamicResource SettingsSubmenuWidth}" MaxWidth="{DynamicResource SettingsSubmenuWidth}" MaxHeight="{DynamicResource SettingsSubmenuMaxHeight}">
     <ScrollViewer VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled" CanContentScroll="False"><ItemsPresenter KeyboardNavigation.DirectionalNavigation="Cycle" KeyboardNavigation.TabNavigation="Cycle"/></ScrollViewer>
    </Border>
   </Popup></Grid>
   <ControlTemplate.Triggers>
    <Trigger Property="IsHighlighted" Value="True"><Setter TargetName="ItemBody" Property="Background" Value="#F0E8F8"/></Trigger>
    <Trigger Property="IsChecked" Value="True"><Setter TargetName="CheckMark" Property="Visibility" Value="Visible"/></Trigger>
    <Trigger Property="Uid" Value="radio"><Setter TargetName="CheckMark" Property="Text" Value="●"/><Setter TargetName="CheckMark" Property="FontSize" Value="14"/></Trigger>
    <Trigger Property="HasItems" Value="True"><Setter TargetName="SubmenuArrow" Property="Visibility" Value="Visible"/></Trigger>
    <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.5"/></Trigger>
   </ControlTemplate.Triggers>
  </ControlTemplate></Setter.Value></Setter>
 </Style>
 <Style x:Key="SettingsPreset" TargetType="Button">
  <Setter Property="FontSize" Value="13"/><Setter Property="Foreground" Value="#75588E"/><Setter Property="Background" Value="#F2ECF8"/>
  <Setter Property="Padding" Value="8,6"/><Setter Property="BorderThickness" Value="0"/><Setter Property="Cursor" Value="Hand"/>
  <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
   <Border x:Name="PresetBody" Background="{TemplateBinding Background}" CornerRadius="7" Padding="{TemplateBinding Padding}"><ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
   <ControlTemplate.Triggers>
    <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="PresetBody" Property="Background" Value="#E7DCF2"/></Trigger>
    <Trigger Property="IsPressed" Value="True"><Setter TargetName="PresetBody" Property="Background" Value="#DACAED"/></Trigger>
   </ControlTemplate.Triggers>
  </ControlTemplate></Setter.Value></Setter>
 </Style>
 <Style x:Key="SettingsSlider" TargetType="Slider">
  <Setter Property="Height" Value="26"/><Setter Property="IsMoveToPointEnabled" Value="True"/>
  <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Slider"><Grid Background="Transparent">
   <Track x:Name="PART_Track" VerticalAlignment="Center">
    <Track.DecreaseRepeatButton><RepeatButton Command="Slider.DecreaseLarge" Focusable="False"><RepeatButton.Template><ControlTemplate TargetType="RepeatButton"><Border Height="4" Background="#AC8BCB" CornerRadius="2"/></ControlTemplate></RepeatButton.Template></RepeatButton></Track.DecreaseRepeatButton>
    <Track.Thumb><Thumb Width="16" Height="16"><Thumb.Template><ControlTemplate TargetType="Thumb"><Border Background="White" BorderBrush="#9F7CC2" BorderThickness="2.5" CornerRadius="8"/></ControlTemplate></Thumb.Template></Thumb></Track.Thumb>
    <Track.IncreaseRepeatButton><RepeatButton Command="Slider.IncreaseLarge" Focusable="False"><RepeatButton.Template><ControlTemplate TargetType="RepeatButton"><Border Height="4" Background="#E8DFF0" CornerRadius="2"/></ControlTemplate></RepeatButton.Template></RepeatButton></Track.IncreaseRepeatButton>
   </Track>
  </Grid></ControlTemplate></Setter.Value></Setter>
  <Style.Triggers><Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.4"/></Trigger></Style.Triggers>
 </Style>
</ResourceDictionary>
'@)
  $script:settingsMenuSync=$false;$script:settingsMenuUi=@{};$script:settingsSubmenus=@()
  $script:context=New-Object Windows.Controls.ContextMenu
  $script:context.StaysOpen=$false
  # Keep ordinary WPF dismissal, with a native mouse observer for clicks that
  # never reach this non-activating process. The hook never consumes input.
  $script:context.Add_Closed({
    if($script:menuTimer){$script:menuTimer.Start()}
    $script:menuPointerTimer.Stop();[GptNiangMenuPointer]::Stop();$script:menuClickPoint=$null
    foreach($submenu in $script:settingsSubmenus){$submenu.IsSubmenuOpen=$false}
  })
  $script:context.FontFamily=[Windows.Media.FontFamily]::new('Microsoft YaHei UI');$script:context.FontSize=14.5;$script:context.Width=328
  $script:context.MaxHeight=[Math]::Max(360,[Math]::Min(730,[Windows.SystemParameters]::WorkArea.Height-28))
  $script:context.Resources.MergedDictionaries.Add($script:settingsMenuResources)
  $script:context.Resources['SettingsSubmenuWidth']=[double]300
  $script:context.Resources['SettingsSubmenuMaxHeight']=[double]600
  $script:settingsMenuTarget=$script:context
  $script:context.Template=[Windows.Markup.XamlReader]::Parse(@'
<ControlTemplate xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" TargetType="ContextMenu"><Border Background="#FFFCFF" BorderBrush="#DFD1EC" BorderThickness="1" CornerRadius="12" Padding="9,8"><ScrollViewer VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled" CanContentScroll="False"><ItemsPresenter/></ScrollViewer></Border></ControlTemplate>
'@)
  $script:settingsMenuUi.Bubble=Add-SettingsAction '查看额度' {if(!$script:collapsed -and $script:bubbleMode-eq 'quota'){Hide-Quota}else{Show-Quota}} -ReturnItem
  Add-SettingsAction '聊天与运行情况' {Open-WidgetChatPanel}
  $script:settingsMenuUi.ChatBehavior=Add-SettingsSubmenu '聊天显示与收起' {
    $script:settingsMenuUi.ChatTaskOnly=Add-SettingsAction '有任务时自动出现' {param($sender,$event)$script:chatTaskOnly=$sender.IsChecked;Save-Settings;Update-WidgetSettingsMenu;Tick-WidgetChatBehavior} -Description '无任务自动隐藏，关闭后手动打开' -Checkable -ReturnItem
    $script:settingsMenuUi.ChatBlur=Add-SettingsAction '焦点变化后收起面板' {param($sender,$event)$script:chatCollapseOnBlur=$sender.IsChecked;Save-Settings;Update-WidgetSettingsMenu;Tick-WidgetChatBehavior} -Description '重新展开时保留未发送的草稿' -Checkable -ReturnItem
    $script:settingsMenuUi.ChatAutoCollapse=Add-SettingsAction '无操作时收成小点' {param($sender,$event)$script:chatAutoCollapse=$sender.IsChecked;Save-Settings;Update-WidgetSettingsMenu;Tick-WidgetChatBehavior} -Description '先显示任务状态，未点击则延时收起' -Checkable -ReturnItem
    $script:settingsMenuUi.ChatMotion=Add-SettingsAction '三个小点轮动' {param($sender,$event)$script:chatDotsMotion=$sender.IsChecked;Set-WidgetChatDotAnimation;Save-Settings} -Checkable -ReturnItem
    $script:settingsMenuUi.ChatAttention=Add-SettingsAction '需要操作时显示气泡' {param($sender,$event)$script:chatAttentionBubble=$sender.IsChecked;Save-Settings} -Description '等老大授权、回答问题或处理异常' -Checkable -ReturnItem
    Add-SettingsDivider
    $auto=New-SettingsSlider '状态提示停留时间' 0 60 1
    $script:settingsMenuUi.ChatAutoCollapseDelay=$auto.Slider;$script:settingsMenuUi.ChatAutoCollapseDelayText=$auto.Value;$auto.Slider.Value=$script:chatAutoCollapseDelaySeconds
    $auto.Slider.Add_ValueChanged({param($sender,$event)if($script:settingsMenuSync){return};$script:chatAutoCollapseDelaySeconds=[Math]::Round($sender.Value);$script:settingsMenuUi.ChatAutoCollapseDelayText.Text=$script:chatAutoCollapseDelaySeconds.ToString()+' 秒';Save-Settings;Tick-WidgetChatBehavior})
    Add-SettingsPanel $auto.Panel
    $delay=New-SettingsSlider '焦点变化后收起' 0 60 1
    $script:settingsMenuUi.ChatBlurDelay=$delay.Slider;$script:settingsMenuUi.ChatBlurDelayText=$delay.Value;$delay.Slider.Value=$script:chatBlurDelaySeconds
    $delay.Slider.Add_ValueChanged({param($sender,$event)if($script:settingsMenuSync){return};$script:chatBlurDelaySeconds=[Math]::Round($sender.Value);$script:settingsMenuUi.ChatBlurDelayText.Text=$script:chatBlurDelaySeconds.ToString()+' 秒';Save-Settings;Tick-WidgetChatBehavior})
    Add-SettingsPanel $delay.Panel
    $idle=New-SettingsSlider '任务结束后隐藏' 0 60 1
    $script:settingsMenuUi.ChatIdleDelay=$idle.Slider;$script:settingsMenuUi.ChatIdleDelayText=$idle.Value;$idle.Slider.Value=$script:chatIdleDelaySeconds
    $idle.Slider.Add_ValueChanged({param($sender,$event)if($script:settingsMenuSync){return};$script:chatIdleDelaySeconds=[Math]::Round($sender.Value);$script:settingsMenuUi.ChatIdleDelayText.Text=$script:chatIdleDelaySeconds.ToString()+' 秒';Save-Settings;Tick-WidgetChatBehavior})
    Add-SettingsPanel $idle.Panel
  } -ReturnItem
  $script:settingsMenuUi.Quote=Add-SettingsAction '换一句台词' {if($script:collapsed){Show-Quota};Switch-Scene 'quote'} -ReturnItem
  $script:settingsMenuUi.Refresh=Add-SettingsAction '刷新额度' {Invoke-WidgetRefresh} -StayOpen -ReturnItem
  Add-SettingsAction '编辑我的语录' {Open-QuoteEditor}
  Add-SettingsDivider
  $script:settingsMenuUi.Display=Add-SettingsSubmenu '显示与位置' {
  $script:settingsMenuUi.Follow=Add-SettingsAction '仅在 Codex 窗口内' {Set-WidgetFollowHost $true;Update-WidgetSettingsMenu;Set-WidgetMenuBounds;Position-WidgetMenuToHost} -Checkable -ReturnItem
  $script:settingsMenuUi.Follow.Uid='radio'
  $script:settingsMenuUi.Desktop=Add-SettingsAction '整个桌面自由拖动' {Set-WidgetFollowHost $false;Update-WidgetSettingsMenu;Set-WidgetMenuBounds;Position-WidgetMenuToHost} -Checkable -ReturnItem
  $script:settingsMenuUi.Desktop.Uid='radio'
  $script:settingsMenuUi.TopmostDivider=Add-SettingsDivider -ReturnItem
  $script:settingsMenuUi.Topmost=Add-SettingsAction '始终置顶' {param($sender,$event)if($script:followHost){Update-WidgetSettingsMenu;return};$script:desktopTopmost=[bool]$sender.IsChecked;Save-Settings;Tick-Widget} -Checkable -ReturnItem
  Add-SettingsDivider
  $script:settingsMenuUi.Peek=Add-SettingsAction '切换应用时侧边探头' {param($sender,$event)$script:rolePeekEnabled=$sender.IsChecked;Save-Settings;Update-WidgetSettingsMenu;Tick-Widget} -Description '切出 ChatGPT 或 Codex 后缩小为 140 像素' -Checkable -ReturnItem
  $script:settingsMenuUi.PeekDock=Add-SettingsAction '缩小后自动贴边' {param($sender,$event)$script:rolePeekDock=$sender.IsChecked;Save-Settings;Update-WidgetSettingsMenu;Tick-Widget} -Description '与大角色保持同一高度，拖动可换边' -Checkable -ReturnItem
  $script:settingsMenuUi.PeekTransition=Add-SettingsAction '形态切换动画' {param($sender,$event)$script:roleTransitionEnabled=$sender.IsChecked;Save-Settings;Tick-Widget} -Description '离开时缩小，回来时沿原路展开' -Checkable -ReturnItem
  $script:settingsMenuUi.Idle=Add-SettingsAction '角色待机动作' {param($sender,$event)$script:roleIdleEnabled=$sender.IsChecked;Save-Settings;Tick-Widget} -Description '轻轻呼吸、眨眼和歪头，跟随系统动画设置' -Checkable -ReturnItem
  $peekDelay=New-SettingsSlider '切换应用后的等待时间' 0 60 1
  $script:settingsMenuUi.PeekDelay=$peekDelay.Slider;$script:settingsMenuUi.PeekDelayText=$peekDelay.Value;$peekDelay.Slider.Value=$script:rolePeekDelaySeconds
  $peekDelay.Slider.Add_ValueChanged({param($sender,$event)if($script:settingsMenuSync){return};$script:rolePeekDelaySeconds=[Math]::Round($sender.Value);$script:settingsMenuUi.PeekDelayText.Text=$script:rolePeekDelaySeconds.ToString()+' 秒';Save-Settings;Tick-Widget})
  Add-SettingsPanel $peekDelay.Panel
  $script:settingsMenuUi.PeekRight=Add-SettingsAction '趴在屏幕右侧' {Set-WidgetPeekSide 'right'} -Checkable -ReturnItem
  $script:settingsMenuUi.PeekLeft=Add-SettingsAction '趴在屏幕左侧' {Set-WidgetPeekSide 'left'} -Checkable -ReturnItem
  $script:settingsMenuUi.PeekRight.Uid='radio';$script:settingsMenuUi.PeekLeft.Uid='radio'
  Add-SettingsDivider
  Add-SettingsAction '恢复右下角位置' {if($script:followHost){$script:offsetRight=0;$script:offsetLeft=0;$script:offsetBottom=0;$script:anchor='right'}else{$script:desktopLeft=$null;$script:desktopTop=$null};$script:side='right';$script:lastPosition=$null;Set-Facing;Hide-Quota;Save-Settings;Tick-Widget} -StayOpen
  } -ReturnItem
  $script:settingsMenuUi.Appearance=Add-SettingsSubmenu '外观设置' {
  $presets=New-Object Windows.Controls.Primitives.UniformGrid;$presets.Columns=3;$presets.Margin=[Windows.Thickness]::new(0,1,0,2);$script:settingsMenuUi.SizeButtons=@()
  foreach($choice in @(@{label='小 · 80%';scale=0.8},@{label='标准 · 100%';scale=1.0},@{label='大 · 140%';scale=1.4})){
    $button=New-Object Windows.Controls.Button;$button.Content=$choice.label;$button.Tag=$choice.scale;$button.Margin=[Windows.Thickness]::new(0,0,5,0);$button.Style=$script:settingsMenuResources['SettingsPreset']
    $button.Add_Click({param($sender,$event)$script:sizeSlider.Value=[double]$sender.Tag;$event.Handled=$true})
    $presets.Children.Add($button)|Out-Null;$script:settingsMenuUi.SizeButtons+=,$button
  }
  Add-SettingsPanel $presets
  $size=New-SettingsSlider '挂件大小' 0.6 2.5 0.1
  $script:sizeSlider=$size.Slider;$script:settingsMenuUi.SizeText=$size.Value;$size.Slider.Value=$script:scale
  $size.Slider.Add_ValueChanged({param($sender,$event)if($script:settingsMenuSync){return};$script:scale=[Math]::Round($sender.Value,1);$script:settingsMenuUi.SizeText.Text=([Math]::Round($script:scale*100)).ToString()+'%';Update-WidgetSizePresets;Set-Appearance;Save-Settings})
  Add-SettingsPanel $size.Panel
  $script:settingsMenuUi.Hide=Add-SettingsAction '隐藏设置按钮' {param($sender,$event)$script:hideMenu=$sender.IsChecked;Set-MenuVisible $false;Save-Settings} -Description '仍可右键点角色打开设置' -Checkable -ReturnItem
  } -ReturnItem
  $script:settingsMenuUi.Colors=Add-SettingsSubmenu '配色效果' {
  $script:settingsMenuUi.ColorMixed=Add-SettingsAction '台词与颜色独立随机' {Set-WidgetColorMode 'mixed';Save-Settings;Update-WidgetSettingsMenu} -Description '先抽台词，再抽变色；每句都能触发' -Checkable -ReturnItem
  $script:settingsMenuUi.ColorOriginal=Add-SettingsAction '保持原色' {Set-WidgetColorMode 'original';Save-Settings;Update-WidgetSettingsMenu} -Checkable -ReturnItem
  $script:settingsMenuUi.ColorPause=Add-SettingsAction '暂停颜色流动' {param($sender,$event)$script:colorPaused=$sender.IsChecked;Update-WidgetColorScene;Save-Settings} -Checkable -ReturnItem
  Add-SettingsDivider
  $chance=New-SettingsSlider '全挂件变色概率' 0 30 0.5
  $script:settingsMenuUi.ColorChance=$chance.Slider;$script:settingsMenuUi.ColorChanceText=$chance.Value;$chance.Slider.Value=$script:colorChance
  $chance.Slider.Add_ValueChanged({param($sender,$event)if($script:settingsMenuSync){return};$script:colorChance=[Math]::Round($sender.Value,1);$script:settingsMenuUi.ColorChanceText.Text=$script:colorChance.ToString()+'%';Save-Settings})
  Add-SettingsPanel $chance.Panel
  $textChance=New-SettingsSlider '仅台词变色概率' 0 30 0.5
  $script:settingsMenuUi.ColorTextChance=$textChance.Slider;$script:settingsMenuUi.ColorTextChanceText=$textChance.Value;$textChance.Slider.Value=$script:colorTextChance
  $textChance.Slider.Add_ValueChanged({param($sender,$event)if($script:settingsMenuSync){return};$script:colorTextChance=[Math]::Round($sender.Value,1);$script:settingsMenuUi.ColorTextChanceText.Text=$script:colorTextChance.ToString()+'%';Save-Settings})
  Add-SettingsPanel $textChance.Panel
  Add-SettingsSection '其他效果' -Divider
  $script:settingsMenuUi.ColorLinked=Add-SettingsAction '每句都随内容变色' {Set-WidgetColorMode 'linked';Save-Settings;Update-WidgetSettingsMenu} -Checkable -ReturnItem
  $script:settingsMenuUi.ColorRainbow=Add-SettingsAction '一直流动彩虹' {Set-WidgetColorMode 'rainbow';Save-Settings;Update-WidgetSettingsMenu} -Checkable -ReturnItem
  $script:settingsMenuUi.ColorRare=Add-SettingsAction '只偶尔全变色' {Set-WidgetColorMode 'rare';Save-Settings;Update-WidgetSettingsMenu} -Checkable -ReturnItem
  $script:settingsMenuUi.ColorSurprise=Add-SettingsAction '偶尔变色＋指定台词' {Set-WidgetColorMode 'surprise';Save-Settings;Update-WidgetSettingsMenu} -Checkable -ReturnItem
  $script:settingsMenuUi.ColorSpecial=Add-SettingsAction '只在指定台词出现时变色' {Set-WidgetColorMode 'special';Save-Settings;Update-WidgetSettingsMenu} -Checkable -ReturnItem
  $script:settingsMenuUi.ColorTriggerList=Add-SettingsAction '编辑指定台词名单' {Open-ColorTriggerEditor} -Description '独立随机模式不使用此名单' -ReturnItem
  } -ReturnItem
  # Retain controls only for internal maintenance; the normal menu has no entry.
  $script:context.Items.Remove($script:settingsMenuUi.Colors)
  $script:settingsSubmenus=@($script:settingsSubmenus|Where-Object{$_-ne $script:settingsMenuUi.Colors})
  $script:settingsMenuUi.Audio=Add-SettingsSubmenu '声音与点击' {
  $script:settingsMenuUi.Sound=Add-SettingsAction '点击音效' {param($sender,$event)$script:soundOn=$sender.IsChecked;if(!$script:soundOn){Stop-WidgetAudio};$script:settingsMenuUi.Volume.IsEnabled=$script:soundOn;Save-Settings} -Checkable -StayOpen -ReturnItem
  $volume=New-SettingsSlider '音量' 0 1 0.1
  $script:settingsMenuUi.Volume=$volume.Slider;$script:settingsMenuUi.VolumeText=$volume.Value;$volume.Slider.Value=$script:soundVolume
  $volume.Slider.Add_ValueChanged({param($sender,$event)if($script:settingsMenuSync){return};$script:soundVolume=[Math]::Round($sender.Value,2);$script:settingsMenuUi.VolumeText.Text=([Math]::Round($sender.Value*100)).ToString()+'%';Set-WidgetAudioVolume;Save-Settings})
  Add-SettingsPanel $volume.Panel
  Add-SettingsDivider
  $script:settingsMenuUi.Tap=Add-SettingsAction '点角色也切换内容' {param($sender,$event)$script:bubbleTapAdvance=$sender.IsChecked;Save-Settings} -Description '开启后，连续点角色就能看下一句' -Checkable -ReturnItem
  } -ReturnItem
  Add-SettingsDivider
  $script:settingsMenuUi.Updates=Add-SettingsSubmenu '更新' {
    $script:settingsMenuUi.UpdateVersion=Add-SettingsAction '当前版本' {} -ReturnItem;$script:settingsMenuUi.UpdateVersion.IsEnabled=$false
    $script:settingsMenuUi.UpdateNow=Add-SettingsAction '检查并更新' {Start-WidgetUpdate 'manual'} -ReturnItem
    $script:settingsMenuUi.AutoUpdate=Add-SettingsAction '自动更新' {param($sender,$event)Set-WidgetAutomaticUpdate ([bool]$sender.IsChecked)} -Checkable -ReturnItem
    $status=New-SettingsText '' 12 '#927AAB';$status.TextWrapping=[Windows.TextWrapping]::Wrap
    $script:settingsMenuUi.UpdateStatus=Add-SettingsPanel $status -Passive -ReturnItem
  } -ReturnItem
  Add-SettingsDivider
  $exit=Add-SettingsAction '退出 GPT 娘' {Exit-WidgetForSession} -ReturnItem;$exit.Foreground=[Windows.Media.BrushConverter]::new().ConvertFromString('#A1788D')
  $script:context.Add_Opened({
    $script:settingsMenuUi.Refresh.Header=if($script:refreshRequestedAt){'正在刷新…'}else{'刷新额度'}
    $script:menuClickPoint=[GptNiangMenuPointer]::Cursor()
    Update-WidgetSettingsMenu;Set-WidgetMenuBounds;Position-WidgetMenuToHost
    [GptNiangMenuPointer]::Start();Update-WidgetMenuPointerTargets;$script:menuPointerTimer.Start()
  });Update-WidgetSettingsMenu;$script:window.ContextMenu=$script:context
}

function New-SettingsText([string]$Text,[double]$Size,[string]$Color){$t=New-Object Windows.Controls.TextBlock;$t.Text=$Text;$t.FontSize=$Size;$t.Foreground=[Windows.Media.BrushConverter]::new().ConvertFromString($Color);return $t}
function Add-SettingsPanel($Panel,[switch]$Passive,[switch]$ReturnItem){
  $item=New-Object Windows.Controls.MenuItem;$item.Header=$Panel;$item.StaysOpenOnClick=$true;$item.Padding=[Windows.Thickness]::new(10,0,10,0);$item.Style=$script:settingsMenuResources['SettingsItem']
  $item.MinHeight=0
  if($Passive){$item.IsHitTestVisible=$false;$item.Focusable=$false};$script:settingsMenuTarget.Items.Add($item)|Out-Null;if($ReturnItem){return $item}
}
function Add-SettingsDivider([switch]$ReturnItem){$line=New-Object Windows.Controls.Border;$line.Height=1;$line.Margin=[Windows.Thickness]::new(10,7,10,7);$line.Background=[Windows.Media.BrushConverter]::new().ConvertFromString('#EEE6F4');Add-SettingsPanel $line -Passive -ReturnItem:$ReturnItem}
function Add-SettingsSection([string]$Label,[switch]$Divider){if($Divider){Add-SettingsDivider};$t=New-SettingsText $Label 11.5 '#A28DAF';$t.FontWeight=[Windows.FontWeights]::SemiBold;$t.Margin=[Windows.Thickness]::new(10,3,0,3);Add-SettingsPanel $t -Passive}
function Add-SettingsAction{
  param([string]$Label,[scriptblock]$Action,[string]$Description,[switch]$Checkable,[switch]$StayOpen,[switch]$ReturnItem)
  $item=New-Object Windows.Controls.MenuItem;$item.Style=$script:settingsMenuResources['SettingsItem'];$item.IsCheckable=[bool]$Checkable;$item.StaysOpenOnClick=([bool]$StayOpen -or [bool]$Checkable)
  [Windows.Automation.AutomationProperties]::SetName($item,$Label)
  if($Description){$p=New-Object Windows.Controls.StackPanel;$main=New-SettingsText $Label 14.5 '#443552';$detail=New-SettingsText $Description 12 '#746185';$detail.TextWrapping='Wrap';$detail.Margin=[Windows.Thickness]::new(0,3,0,0);$p.Children.Add($main)|Out-Null;$p.Children.Add($detail)|Out-Null;$item.Header=$p}else{$item.Header=$Label}
  $item.Add_Click($Action);$script:settingsMenuTarget.Items.Add($item)|Out-Null;if($ReturnItem){return $item}
}
function Add-SettingsSubmenu {
  param([string]$Label,[scriptblock]$Content,[switch]$ReturnItem)
  $item=New-Object Windows.Controls.MenuItem;$item.Header=$Label;$item.Style=$script:settingsMenuResources['SettingsItem'];$item.Tag=[Windows.Controls.Primitives.PlacementMode]::Right
  $script:settingsMenuTarget.Items.Add($item)|Out-Null;$script:settingsSubmenus+=,$item
  $item.Add_SubmenuOpened({Update-WidgetMenuPointerTargets})
  $previous=$script:settingsMenuTarget;$script:settingsMenuTarget=$item
  try{& $Content}finally{$script:settingsMenuTarget=$previous}
  if($ReturnItem){return $item}
}
function New-SettingsSlider([string]$Label,[double]$Minimum,[double]$Maximum,[double]$Step){
  $panel=New-Object Windows.Controls.StackPanel;$panel.Margin=[Windows.Thickness]::new(0,6,0,2)
  $row=New-Object Windows.Controls.Grid;$row.ColumnDefinitions.Add((New-Object Windows.Controls.ColumnDefinition))|Out-Null;$right=New-Object Windows.Controls.ColumnDefinition;$right.Width=[Windows.GridLength]::Auto;$row.ColumnDefinitions.Add($right)|Out-Null
  $caption=New-SettingsText $Label 12 '#927AAB';$value=New-SettingsText '' 12 '#8764A9';$value.FontWeight=[Windows.FontWeights]::SemiBold;[Windows.Controls.Grid]::SetColumn($value,1);$row.Children.Add($caption)|Out-Null;$row.Children.Add($value)|Out-Null
  $slider=New-Object Windows.Controls.Slider;$slider.Minimum=$Minimum;$slider.Maximum=$Maximum;$slider.TickFrequency=$Step;$slider.SmallChange=$Step;$slider.LargeChange=$Step;$slider.IsSnapToTickEnabled=$true;$slider.Style=$script:settingsMenuResources['SettingsSlider'];$slider.Margin=[Windows.Thickness]::new(0,2,0,0)
  [Windows.Automation.AutomationProperties]::SetName($slider,$Label)
  $panel.Children.Add($row)|Out-Null;$panel.Children.Add($slider)|Out-Null;return @{Panel=$panel;Slider=$slider;Value=$value}
}
function Update-WidgetSizePresets{
  foreach($button in $script:settingsMenuUi.SizeButtons){$color=if([Math]::Abs([double]$button.Tag-$script:scale)-lt 0.05){'#E2D2EE'}else{'#F2ECF8'};$button.Background=[Windows.Media.BrushConverter]::new().ConvertFromString($color)}
}
function Update-WidgetSettingsMenu{
  if(!$script:context){return}
  $script:settingsMenuSync=$true
  try{
    Update-WidgetUpdateMenu
    if($script:settingsMenuUi.ChatTaskOnly){
      $script:settingsMenuUi.ChatTaskOnly.IsChecked=$script:chatTaskOnly;$script:settingsMenuUi.ChatBlur.IsChecked=$script:chatCollapseOnBlur;$script:settingsMenuUi.ChatMotion.IsChecked=$script:chatDotsMotion;$script:settingsMenuUi.ChatAttention.IsChecked=$script:chatAttentionBubble
      $script:settingsMenuUi.ChatBlurDelay.Value=$script:chatBlurDelaySeconds;$script:settingsMenuUi.ChatBlurDelayText.Text=$script:chatBlurDelaySeconds.ToString()+' 秒';$script:settingsMenuUi.ChatBlurDelay.IsEnabled=$script:chatCollapseOnBlur
      $script:settingsMenuUi.ChatIdleDelay.Value=$script:chatIdleDelaySeconds;$script:settingsMenuUi.ChatIdleDelayText.Text=$script:chatIdleDelaySeconds.ToString()+' 秒';$script:settingsMenuUi.ChatIdleDelay.IsEnabled=$script:chatTaskOnly
      $script:settingsMenuUi.ChatAutoCollapse.IsChecked=$script:chatAutoCollapse;$script:settingsMenuUi.ChatAutoCollapseDelay.Value=$script:chatAutoCollapseDelaySeconds;$script:settingsMenuUi.ChatAutoCollapseDelayText.Text=$script:chatAutoCollapseDelaySeconds.ToString()+' 秒';$script:settingsMenuUi.ChatAutoCollapseDelay.IsEnabled=$script:chatAutoCollapse
    }
    $script:settingsMenuUi.Bubble.Header=if(!$script:collapsed -and $script:bubbleMode-eq 'quota'){'收起额度气泡'}else{'查看额度'}
    $script:settingsMenuUi.Follow.IsChecked=$script:followHost;$script:settingsMenuUi.Desktop.IsChecked=!$script:followHost
    $script:settingsMenuUi.Peek.IsChecked=$script:rolePeekEnabled;$script:settingsMenuUi.PeekDelay.Value=$script:rolePeekDelaySeconds;$script:settingsMenuUi.PeekDelayText.Text=$script:rolePeekDelaySeconds.ToString()+' 秒';$script:settingsMenuUi.PeekDelay.IsEnabled=$script:rolePeekEnabled
    $script:settingsMenuUi.PeekDock.IsChecked=$script:rolePeekDock;$script:settingsMenuUi.PeekDock.IsEnabled=$script:rolePeekEnabled
    $script:settingsMenuUi.PeekTransition.IsChecked=$script:roleTransitionEnabled;$script:settingsMenuUi.PeekTransition.IsEnabled=$script:rolePeekEnabled
    $script:settingsMenuUi.Idle.IsChecked=$script:roleIdleEnabled
    $script:settingsMenuUi.PeekRight.IsChecked=$script:rolePeekSide-eq 'right';$script:settingsMenuUi.PeekLeft.IsChecked=$script:rolePeekSide-eq 'left'
    $script:settingsMenuUi.PeekRight.IsEnabled=$script:rolePeekEnabled;$script:settingsMenuUi.PeekLeft.IsEnabled=$script:rolePeekEnabled
    $script:settingsMenuUi.Topmost.IsChecked=$script:desktopTopmost;$script:settingsMenuUi.Topmost.IsEnabled=!$script:followHost
    $desktopVisibility=if($script:followHost){[Windows.Visibility]::Collapsed}else{[Windows.Visibility]::Visible}
    $script:settingsMenuUi.Topmost.Visibility=$desktopVisibility;$script:settingsMenuUi.TopmostDivider.Visibility=$desktopVisibility
    $script:settingsMenuUi.Tap.IsChecked=$script:bubbleTapAdvance;$script:settingsMenuUi.Sound.IsChecked=$script:soundOn;$script:settingsMenuUi.Hide.IsChecked=$script:hideMenu
    $script:settingsMenuUi.ColorLinked.IsChecked=$script:colorMode-eq 'linked';$script:settingsMenuUi.ColorRainbow.IsChecked=$script:colorMode-eq 'rainbow';$script:settingsMenuUi.ColorOriginal.IsChecked=$script:colorMode-eq 'original'
    $script:settingsMenuUi.ColorSurprise.IsChecked=$script:colorMode-eq 'surprise';$script:settingsMenuUi.ColorRare.IsChecked=$script:colorMode-eq 'rare';$script:settingsMenuUi.ColorSpecial.IsChecked=$script:colorMode-eq 'special'
    $script:settingsMenuUi.ColorMixed.IsChecked=$script:colorMode-eq 'mixed'
    $script:settingsMenuUi.ColorChance.Value=$script:colorChance;$script:settingsMenuUi.ColorChanceText.Text=$script:colorChance.ToString()+'%';$script:settingsMenuUi.ColorChance.IsEnabled=$script:colorMode-in @('rare','surprise','mixed')
    $script:settingsMenuUi.ColorTextChance.Value=$script:colorTextChance;$script:settingsMenuUi.ColorTextChanceText.Text=$script:colorTextChance.ToString()+'%';$script:settingsMenuUi.ColorTextChance.IsEnabled=$script:colorMode-eq 'mixed'
    $script:settingsMenuUi.ColorTriggerList.IsEnabled=$script:colorMode-in @('special','surprise')
    $script:settingsMenuUi.ColorPause.IsChecked=$script:colorPaused;$script:settingsMenuUi.ColorPause.IsEnabled=$script:colorMode-ne 'original'
    $script:settingsMenuUi.Volume.Value=$script:soundVolume;$script:settingsMenuUi.Volume.IsEnabled=$script:soundOn;$script:settingsMenuUi.VolumeText.Text=([Math]::Round($script:soundVolume*100)).ToString()+'%'
    $script:sizeSlider.Value=$script:scale;$script:settingsMenuUi.SizeText.Text=([Math]::Round($script:scale*100)).ToString()+'%';Update-WidgetSizePresets
  }finally{$script:settingsMenuSync=$false}
}

function Close-WidgetSettingsMenu {
  $script:menuPointerTimer.Stop();[GptNiangMenuPointer]::Stop();$script:menuClickPoint=$null
  foreach($submenu in $script:settingsSubmenus){$submenu.IsSubmenuOpen=$false}
  $script:context.IsOpen=$false
}

function Open-WidgetMenu {
  if(!$script:context){Initialize-WidgetSettingsMenu}
  Set-WidgetMenuBounds
  Update-WidgetSettingsMenu
  $script:context.IsOpen=$true
  Position-WidgetMenuToHost
}

function Set-WidgetMenuBounds {
  if(!$script:menuClickPoint){$script:menuClickPoint=[GptNiangMenuPointer]::Cursor()}
  $point=$script:menuClickPoint
  $frame=[Windows.Forms.Screen]::FromPoint([Drawing.Point]::new($point.X,$point.Y)).WorkingArea
  $source=[Windows.Interop.HwndSource]::FromVisual($script:context)
  $dpi=if($source){[GptNiangMenuPointer]::GetDpiForWindow($source.Handle)/96.0}else{1.0}
  if($dpi-le 0){$dpi=1.0}
  $script:context.Placement=[Windows.Controls.Primitives.PlacementMode]::MousePoint
  $script:context.Width=[Math]::Max(180,[Math]::Min(328,$frame.Width/$dpi-16))
  $script:context.MaxHeight=[Math]::Max(160,[Math]::Min(730,$frame.Height/$dpi-16))
  $script:context.Resources['SettingsSubmenuWidth']=[double][Math]::Max(180,[Math]::Min(300,$frame.Width/$dpi-16))
  $script:context.Resources['SettingsSubmenuMaxHeight']=[double][Math]::Max(160,[Math]::Min(600,$frame.Height/$dpi-16))
  $side=if($point.X-lt ($frame.Left+$frame.Width/2)){[Windows.Controls.Primitives.PlacementMode]::Right}else{[Windows.Controls.Primitives.PlacementMode]::Left}
  foreach($submenu in $script:settingsSubmenus){$submenu.Tag=$side}
}

function Position-WidgetMenuToHost {
  # The opening click is the stable anchor, including while hovering submenus.
  if(!$script:context.IsOpen -or !$script:menuClickPoint){return}
  $script:context.UpdateLayout()
  $source=[Windows.Interop.HwndSource]::FromVisual($script:context)
  if(!$source -or $source.Handle-eq [IntPtr]::Zero){return}
  $point=$script:menuClickPoint
  $frame=[Windows.Forms.Screen]::FromPoint([Drawing.Point]::new($point.X,$point.Y)).WorkingArea
  $menu=[GptNiangMenuPointer]::Frame($source.Handle)
  $dpi=[GptNiangMenuPointer]::GetDpiForWindow($source.Handle)/96.0
  $position=[GptNiangMenuPointer]::Position($point.X,$point.Y,($menu.Right-$menu.Left),($menu.Bottom-$menu.Top),$frame.Left,$frame.Top,$frame.Right,$frame.Bottom,[int][Math]::Round(8*$dpi))
  if($menu.Left-ne $position[0] -or $menu.Top-ne $position[1]){[GptNiangMenuPointer]::SetWindowPos($source.Handle,[IntPtr]::Zero,$position[0],$position[1],0,0,0x15)|Out-Null}
}
