using Avalonia;
using Avalonia.Automation;
using Avalonia.Controls;
using Avalonia.Input;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Platform.Storage;
using Avalonia.VisualTree;
using LooppixMeter.Core;
using Microsoft.Win32;
namespace LooppixMeter.Desktop;
sealed partial class SettingsWindow:Window {
    readonly MeterApp app;Preferences P=>app.Controller.Prefs;Border root=null!;
    public SettingsWindow(MeterApp app){this.app=app;Title="Looppix Meter · 设置";Width=FullSize.Width;Height=FullSize.Height;CanResize=false;WindowStartupLocation=WindowStartupLocation.CenterScreen;
        // No title bar. The taskbar button stays, so a covered window can be found again; file dialogs must not make it vanish.
        WindowDecorations=Avalonia.Controls.WindowDecorations.None;TransparencyLevelHint=[WindowTransparencyLevel.Transparent];Background=Brushes.Transparent;drag=BeginMoveDrag;
        Ui.Fit(this);KeyDown+=(_,e)=>{if(e.Key!=Key.Escape)return;e.Handled=true;app.LeaveSettings();};WatchUpdates();Build();}
    internal Action<PointerPressedEventArgs> drag;
    internal static readonly Size FullSize=new(420,620);
    // The arrow and Esc always lead to the panel. Only coming from the panel, it is found as it was left.
    internal bool FromPanel;
    public void RefreshColors(){if(root is not null)Build();}
    TextBlock? agyStatus,keyStatus,keyNotice,saveStatus;TextBox? keyInput;Button? keyClear;string? keyError;CheckBox? agyOn;bool syncing;
    // Less-used choices, folded away until asked for or until the program they point to cannot be found.
    sealed record Fold(Button Toggle,Control Content,string Group);
    Fold? codexMore,agyMore,claudeMore;TextBlock? codexStatus;ScrollViewer? scroll;bool codexTrouble,agyTrouble,claudeTrouble;readonly HashSet<string> open=[];
    bool CodexTrouble{get{var c=app.Controller;return c.Service.State==MeterState.Missing||P.RecordsPath is not null&&c.IndexedAt is not null&&c.Usage.Files==0;}}
    bool AgyTrouble{get{var agy=app.Controller.Antigravity;return agy.State==MeterState.Missing||!agy.Enabled&&P.AntigravityEnabled is null&&P.AntigravityPath is not null;}}
    internal bool IsOpen(string group)=>open.Contains(group);
    internal void SetOpen(string group,bool value){if(value)open.Add(group);else open.Remove(group);foreach(var f in new[]{codexMore,agyMore,claudeMore})if(f?.Group==group){f.Content.IsVisible=value;Ui.SetDisclosure(app,f.Toggle,"高级",group+" 高级选项",value);}}
    // Opens once when trouble starts; after that the user may fold it again.
    void OpenOnTrouble(){var (codex,agy,claude)=(CodexTrouble,AgyTrouble,ClaudeTrouble);if(codex&&!codexTrouble)SetOpen("Codex",true);if(agy&&!agyTrouble)SetOpen("Antigravity",true);if(claude&&!claudeTrouble)SetOpen("Claude",true);(codexTrouble,agyTrouble,claudeTrouble)=(codex,agy,claude);}
    Fold More(string group,params Control[] children){
        var content=Stack(8,children);var toggle=Ui.Disclosure(app,"more-"+group,()=>SetOpen(group,!open.Contains(group)));return new(toggle,content,group);
    }
    static StackPanel Stack(double spacing,params Control[] children){var s=new StackPanel{Spacing=spacing};s.Children.AddRange(children);return s;}
    static Grid Pair(Control a,Control b){var g=new Grid{ColumnDefinitions=new ColumnDefinitions("*,8,*")};a.HorizontalAlignment=b.HorizontalAlignment=HorizontalAlignment.Stretch;Grid.SetColumn(b,2);g.Children.Add(a);g.Children.Add(b);return g;}
    TextBlock Note(string text)=>Ui.Wrapped(app,text,11,Ui.Secondary(app.Dark));
    string CodexStatus{get{var codex=app.Controller.Tools.First(t=>t.Id==QuotaToolId.Codex);return "当前状态："+codex.StatusTitle+(codex.State==MeterState.Missing?"。已安装的话，请在下面选择 codex.exe。":"")+(P.RecordsPath is not null&&app.Controller.IndexedAt is not null&&app.Controller.Usage.Files==0?"。所选目录里没有找到任务记录。":"");}}
    public void RefreshStatus(){
        if(codexStatus is not null)codexStatus.Text=CodexStatus;
        OpenOnTrouble();
        if(agyStatus is not null)agyStatus.Text=AgyStatus;
        // Showing the real state is not a choice by the user, so it must not save anything.
        if(agyOn is not null){syncing=true;try{agyOn.IsChecked=app.Controller.Antigravity.Enabled;}finally{syncing=false;}}
        if(saveStatus is not null){saveStatus.Text=app.Controller.SaveError??"";saveStatus.IsVisible=app.Controller.SaveError is not null;}
        ShowAlerts();ShowClaude();ShowKeyStatus();ShowUpdates();
    }
    // Opened to choose a program: its folded choices are open and in view, the keyboard on the arrow that folds them.
    internal void FocusGroup(string group){
        SetOpen(group,true);
        Avalonia.Threading.Dispatcher.UIThread.Post(()=>{
            if(!IsVisible||scroll is null||root.GetVisualDescendants().OfType<Control>().FirstOrDefault(c=>AutomationProperties.GetAutomationId(c)=="group-"+group) is not {} card)return;
            UpdateLayout();(group=="Codex"?codexMore:group=="Claude"?claudeMore:agyMore)?.Toggle.Focus();
            if(card.TranslatePoint(default,(Visual)scroll.Content!) is {} at)scroll.Offset=new Vector(0,Math.Min(Math.Max(0,at.Y-36),Math.Max(0,scroll.Extent.Height-scroll.Viewport.Height)));
        },Avalonia.Threading.DispatcherPriority.Loaded);
    }
    // Without a target, settings start at their top, also when they were left open further down.
    internal void ToTop()=>Avalonia.Threading.Dispatcher.UIThread.Post(()=>{if(scroll is not null)scroll.Offset=default;},Avalonia.Threading.DispatcherPriority.Loaded);
    public void FocusKey()=>Avalonia.Threading.Dispatcher.UIThread.Post(()=>{keyInput?.BringIntoView();keyInput?.Focus();},Avalonia.Threading.DispatcherPriority.Loaded);
    string AgyStatus{get{
        // Not found and switched off by the user are two things, as for Claude.
        var c=app.Controller;var agy=c.Antigravity.Status;
        if(c.AntigravityUnfound&&c.AntigravitySearching)return "当前状态：正在查找 Antigravity";
        if(c.AntigravityUnfound||agy.State==MeterState.Missing)return "当前状态：没有找到 Antigravity。"+(P.AntigravityPath is null?"已安装的话，请在“高级”里选择 agy.exe。":"请在“高级”里重新选择。");
        return "当前状态："+agy.StatusTitle;
    }}
    string KeyStatus=>app.Controller.PurityKeyState switch {PurityKeyState.Ready=>"已保存",PurityKeyState.Unreadable=>"无法读取",_=>"未填写"};
    void ShowKeyStatus(){
        var state=app.Controller.PurityKeyState;
        if(keyStatus is not null)keyStatus.Text=KeyStatus;
        if(keyClear is not null)keyClear.IsEnabled=app.Controller.CanClearPurityKey;
        var notice=keyError??(state==PurityKeyState.Unreadable?"密钥读不出来，请清除后重填":null);
        if(keyNotice is not null){keyNotice.Text=notice??"";keyNotice.IsVisible=notice is not null;}
    }
    Control Section(string id,string title,params Control[] children){
        var heading=Ui.Text(app,title,12,true,Ui.Secondary(app.Dark));heading.Margin=new Thickness(2,0,0,0);AutomationProperties.SetHeadingLevel(heading,2);
        var card=Ui.Card(app,Stack(8,children),12);card.ClipToBounds=false;AutomationProperties.SetAutomationId(card,"group-"+id);return Stack(6,heading,card);
    }
    Control CodexSection(){
        codexStatus=Note(CodexStatus);
        var pick=Ui.Outlined(app,"选择 codex.exe…","codex-pick",async()=>{var items=await StorageProvider.OpenFilePickerAsync(new(){Title="选择 Codex CLI 可执行文件（codex.exe）",AllowMultiple=false,FileTypeFilter=[new FilePickerFileType("Codex 可执行文件"){Patterns=["*.exe"]}]});if(items.Count>0){P.CodexPath=items[0].TryGetLocalPath();Save();app.Controller.Service.Reconnect();}},"手动选择 Codex 程序");
        var auto=Ui.Outlined(app,"恢复自动查找","codex-auto",()=>{P.CodexPath=null;Save();app.Controller.Service.Reconnect();},"让软件自己查找 Codex 程序");
        var records=Ui.Outlined(app,"选择目录…","records-pick",async()=>{var items=await StorageProvider.OpenFolderPickerAsync(new(){Title="选择本机 Codex 记录目录（通常为用户目录下 .codex）",AllowMultiple=false});if(items.Count>0){P.RecordsPath=items[0].TryGetLocalPath();app.Controller.ChangeRecordsHome();}},"手动选择任务记录目录");
        var standard=Ui.Outlined(app,"恢复默认目录","records-auto",()=>{P.RecordsPath=null;app.Controller.ChangeRecordsHome();},"改回默认的任务记录目录");
        codexMore=More("Codex",Note("Codex 程序"),Pair(pick,auto),Note("任务记录目录（用于统计 Token）"),Pair(records,standard));
        return Section("Codex","Codex",codexStatus,Pair(Ui.Outlined(app,"安装与登录指引 ↗","codex-guide",()=>Ui.OpenUrl("https://learn.chatgpt.com/docs/app/windows")),codexMore.Toggle),codexMore.Content);
    }
    static Button Wide(Button b){b.HorizontalAlignment=HorizontalAlignment.Stretch;return b;}
    Control AntigravitySection(){
        var on=new CheckBox{Content="读取 Antigravity 额度",IsChecked=app.Controller.Antigravity.Enabled,FontSize=12*P.FontScale};on.IsCheckedChanged+=(_,_)=>{if(!syncing)app.Controller.SetAntigravityEnabled(on.IsChecked==true);};agyOn=on;
        agyStatus=Ui.Wrapped(app,AgyStatus,11,Ui.Secondary(app.Dark));
        var pick=Ui.Outlined(app,"选择 agy.exe…","agy-pick",async()=>{var items=await StorageProvider.OpenFilePickerAsync(new(){Title="选择 Antigravity 命令行程序（agy.exe）",AllowMultiple=false,FileTypeFilter=[new FilePickerFileType("Antigravity 命令行程序"){Patterns=["agy.exe"]}]});if(items.Count>0&&items[0].TryGetLocalPath() is {} path)app.Controller.SetAntigravityPath(path);},"手动选择 Antigravity 命令行程序");
        var auto=Ui.Outlined(app,"恢复自动查找","agy-auto",()=>app.Controller.SetAntigravityPath(null),"让软件自己查找 Antigravity");
        AutomationProperties.SetAutomationId(on,"agy-on");agyMore=More("Antigravity",Note("Antigravity 命令行程序"),Pair(pick,auto));
        return Section("Antigravity","Antigravity",on,agyStatus,agyMore.Toggle,agyMore.Content);
    }
    Control PuritySection(){
        keyInput=new TextBox{PasswordChar='●',MaxLength=128,FontSize=12*P.FontScale};AutomationProperties.SetName(keyInput,"proxycheck 密钥");AutomationProperties.SetAutomationId(keyInput,"key-input");
        keyStatus=Ui.Text(app,KeyStatus,11,true);
        keyNotice=Ui.Wrapped(app,"",11,Palette.Readable("#F24A4F",app.Dark,app.Dark?"#252629":"#FFFFFF"));
        var save=Ui.ActionButton(app,"保存","key-save",()=>{if(string.IsNullOrWhiteSpace(keyInput.Text)){keyError="请先填写密钥";ShowKeyStatus();return;}try{app.Controller.SavePurityKey(keyInput.Text);keyInput.Text="";keyError=null;ShowKeyStatus();}catch{keyError="没能保存，请重试";ShowKeyStatus();}},primary:true);
        keyClear=Ui.ActionButton(app,"清除","key-clear",()=>{try{app.Controller.ClearPurityKey();keyInput.Text="";keyError=null;ShowKeyStatus();}catch{keyError="没能清除，请重试";ShowKeyStatus();}},primary:false);
        save.MinWidth=keyClear.MinWidth=76;
        var status=Ui.Row(Ui.Text(app,"proxycheck 密钥（可不填）",11),keyStatus);
        ShowKeyStatus();
        return Section("purity","网络纯净度",
            Ui.Wrapped(app,"不填也能检测，但 proxycheck.io 可能拒绝 VPN 或代理地址，这时会显示“无法判断”。密钥加密后只存在这台电脑，检测时才发给它。",11,Ui.Secondary(app.Dark)),
            status,keyNotice,keyInput,new StackPanel{Orientation=Orientation.Horizontal,Spacing=8,Children={save,keyClear}},
            Wide(Ui.Outlined(app,"去 proxycheck.io 免费注册 ↗","key-guide",()=>Ui.OpenUrl("https://proxycheck.io/"))));
    }
    void Save()=>app.Controller.Save();
    void Build(){
        // Rebuilding must not throw the user back to the top, drop the keyboard position or lose a half-typed key.
        var offset=scroll?.Offset??default;var typed=keyInput?.Text;var focused=FocusManager?.GetFocusedElement() as Control;var focusId=focused is null?null:AutomationProperties.GetAutomationId(focused);var ring=focused is not null&&((IPseudoClasses)focused.Classes).Contains(":focus-visible");
        var body=new StackPanel{Spacing=14,Margin=new Thickness(20,2,20,18)};
        // Outside the scrolling part, so the way back is always in view.
        var header=new Border{Background=Brushes.Transparent,Child=Ui.BackHeader(app,"设置",Ui.IconButton(app,Icons.Back,"settings-back","返回面板（Esc）",app.LeaveSettings),14)};DockPanel.SetDock(header,Dock.Top);AutomationProperties.SetAutomationId(header,"settings-top");
        // The strip beside the arrow moves the window; the arrow handles its own clicks.
        header.PointerPressed+=(_,e)=>{if(e.GetCurrentPoint(header).Properties.IsLeftButtonPressed)drag(e);};
        saveStatus=Ui.Wrapped(app,app.Controller.SaveError??"",11,Palette.Readable("#F24A4F",app.Dark,Ui.Surface(app.Dark)));saveStatus.IsVisible=app.Controller.SaveError is not null;saveStatus.Margin=new Thickness(22,10);DockPanel.SetDock(saveStatus,Dock.Bottom);
        var show=new CheckBox{Content="托盘显示百分比",IsChecked=P.ShowPercentage,FontSize=12*P.FontScale};show.IsCheckedChanged+=(_,_)=>{P.ShowPercentage=show.IsChecked==true;Save();};ToolTip.SetTip(show,"在托盘图标上一直显示剩余百分比");
        var login=new CheckBox{Content="登录时启动",IsChecked=Startup.Enabled,FontSize=12*P.FontScale,IsEnabled=OperatingSystem.IsWindows()&&!Program.Preview};login.IsCheckedChanged+=(_,_)=>{try{Startup.Set(login.IsChecked==true);}catch{Ui.Dialog(app,"设置提示",Ui.Text(app,"启动项未能保存，请检查系统权限。",12)).Show();login.IsChecked=Startup.Enabled;}};ToolTip.SetTip(login,"登录 Windows 后自动启动");
        AutomationProperties.SetAutomationId(show,"tray-percent");AutomationProperties.SetAutomationId(login,"login-start");
        body.Children.Add(UpdateHint());body.Children.Add(Section("general","常用",new StackPanel{Margin=new Thickness(0,-4),Children={show,login}}));
        body.Children.Add(Section("appearance","外观",Appearance()));
        body.Children.Add(AlertSection());body.Children.Add(ClaudeSection());body.Children.Add(AntigravitySection());body.Children.Add(CodexSection());body.Children.Add(PuritySection());body.Children.Add(UpdateSection());
        body.Children.Add(Wide(Ui.Outlined(app,"退出 Looppix Meter","app-exit",app.Exit)));
        body.Children.Add(Ui.Wrapped(app,MeterVersion.Name+" Windows 测试版 · 非 OpenAI、Anthropic、Google 官方产品",10,Ui.Secondary(app.Dark)));
        if(!string.IsNullOrEmpty(typed))keyInput!.Text=typed;
        foreach(var f in new[]{codexMore!,agyMore!,claudeMore!})SetOpen(f.Group,open.Contains(f.Group));OpenOnTrouble();
        scroll=new ScrollViewer{Content=body,HorizontalScrollBarVisibility=Avalonia.Controls.Primitives.ScrollBarVisibility.Disabled};
        TransparencyBackgroundFallback=Ui.Brush(Ui.Surface(app.Dark));root=Ui.Frame(app,Ui.Brush(Ui.Surface(app.Dark)),new DockPanel{Children={header,saveStatus,scroll}});Content=root;
        if(!IsVisible)return;UpdateLayout();scroll.Offset=offset;
        if(!string.IsNullOrEmpty(focusId))root.GetVisualDescendants().OfType<Control>().FirstOrDefault(c=>AutomationProperties.GetAutomationId(c)==focusId)?.Focus(ring?NavigationMethod.Tab:NavigationMethod.Unspecified);
    }
    Control[] Appearance(){
        var rows=new List<Control>();var dark=app.Dark;
        var sizes=new[]{"small","standard","large","extraLarge"};rows.Add(Setting("文字大小",Combo("font-size","文字大小",["小","标准","大","更大"],Array.IndexOf(sizes,P.FontSize),i=>{P.FontSize=sizes[i];Save();Build();})));
        var themes=new[]{"system","light","dark"};rows.Add(Setting("深浅模式",Combo("theme","深浅模式",["跟随系统","浅色","深色"],Array.IndexOf(themes,P.Theme),i=>{P.Theme=themes[i];Save();Build();})));
        var accent=new StackPanel{Orientation=Orientation.Horizontal,Spacing=4};var presets=new[]{("绿","#199A61"),("蓝","#3478F6"),("青","#00A6B0"),("紫","#9B69E8")};var known=false;
        void PickAccent(string hex){P.Accent=hex;Save();Build();}
        void EditAccent()=>ColorEditor("额度充足时的颜色",P.Accent,PickAccent);
        for(var i=0;i<presets.Length;i++){var (name,hex)=presets[i];var selected=string.Equals(P.Accent,hex,StringComparison.OrdinalIgnoreCase);known|=selected;accent.Children.Add(Ui.Swatch(app,name,"accent-"+i,hex,selected,()=>PickAccent(hex)));}
        if(!known)accent.Children.Add(Ui.Swatch(app,"自选颜色 "+P.Accent,"accent-own",P.Accent,true,EditAccent));
        var own=Ui.Outlined(app,"自选…","accent-pick",EditAccent,"自己选一种颜色");own.Height=28;own.Margin=new Thickness(4,0,0,0);accent.Children.Add(own);rows.Add(Setting("额度充足时的颜色",accent));
        var palettes=new[]{"green","colorful","custom"};rows.Add(Setting("Token 分布配色",Combo("palette","Token 分布配色",["层次绿","彩色对比","自定义"],Array.IndexOf(palettes,P.UsagePalette),i=>{P.UsagePalette=palettes[i];Save();Build();})));
        var chips=new StackPanel{Orientation=Orientation.Horizontal,Spacing=6};
        for(var i=0;i<4;i++){var index=i;chips.Children.Add(Ui.ColorChip(app,(i+1).ToString(),"调整第"+(i+1)+"项颜色","token-color-"+(i+1),Palette.Colors(P,dark)[i],()=>ColorEditor("Token 分布 · 第"+(index+1)+"项颜色",Palette.Colors(P,app.Dark)[index],hex=>{Palette.Edit(P,index,hex,app.Dark);Save();Build();})));}
        var restore=Ui.Outlined(app,"恢复绿色","palette-reset",()=>{P.UsagePalette="green";P.CustomColors=Palette.GreenLight.ToArray();Save();Build();});restore.Height=28;restore.Margin=new Thickness(2,0,0,0);chips.Children.Add(restore);rows.Add(Setting("逐项调色",chips));
        var backgrounds=new[]{"solid","translucent","frosted"};rows.Add(Setting("背景效果",Combo("background","背景效果",["纯色","半透明","透明磨砂"],Array.IndexOf(backgrounds,P.Background),i=>{P.Background=backgrounds[i];Save();Build();})));
        var value=Ui.Text(app,Math.Round(P.Transparency)+"%",12,true);var slider=new Slider{Minimum=0,Maximum=100,Value=P.Transparency,IsEnabled=P.Background!="solid"};slider.Resources["SliderPreContentMargin"]=slider.Resources["SliderPostContentMargin"]=new GridLength(4);SliderColors(slider);slider.ValueChanged+=(_,_)=>{P.Transparency=slider.Value;value.Text=Math.Round(P.Transparency)+"%";Save();};ToolTip.SetTip(slider,"越高越通透；只改变背景，不影响文字和图表颜色。");AutomationProperties.SetName(slider,"背景透明度");AutomationProperties.SetAutomationId(slider,"transparency");
        rows.Add(Stack(2,Ui.Row(Ui.Text(app,"背景透明度",11),value),slider,Ui.Row(Ui.Text(app,"更厚实",10,color:Ui.Secondary(dark)),Ui.Text(app,"更通透",10,color:Ui.Secondary(dark)))));
        rows.Add(Ui.Wrapped(app,"系统关闭透明效果时，会显示纯色。",10,Ui.Secondary(dark)));
        return rows.ToArray();
    }
    // The theme's own colours fade into the box, most of all when a solid background disables the slider.
    // Every state keeps at least 3:1 against the box; grey means disabled, green means adjustable.
    void SliderColors(Slider slider){
        var grey=Ui.Brush(app.Dark?"#8E9096":"#74767C");
        var (normal,hover,pressed)=app.Dark?("#3DB37C","#5FC795","#8ADAB3"):("#157F50","#0F6640","#0A4A2E");
        foreach(var state in new[]{"","PointerOver","Pressed","Disabled"}){
            var active=state=="Disabled"?grey:Ui.Brush(state switch{"PointerOver"=>hover,"Pressed"=>pressed,_=>normal});
            slider.Resources["SliderTrackFill"+state]=grey;slider.Resources["SliderTrackValueFill"+state]=active;slider.Resources["SliderThumbBackground"+state]=active;
        }
    }
    Control Setting(string label,Control control)=>Ui.Row(Ui.Text(app,label,11),control);
    ComboBox Combo(string id,string name,string[] labels,int selected,Action<int> change){var c=new ComboBox{ItemsSource=labels,SelectedIndex=Math.Max(0,selected),MinWidth=150,MinHeight=28,Padding=new Thickness(10,3,0,3),FontSize=11*P.FontScale};AutomationProperties.SetName(c,name);AutomationProperties.SetAutomationId(c,id);c.SelectionChanged+=(_,_)=>{if(c.SelectedIndex>=0)change(c.SelectedIndex);};return c;}
    void ColorEditor(string title,string initial,Action<string> apply){_=CreateColorEditor(title,initial,apply).ShowDialog(this);}
    internal Window CreateColorEditor(string title,string initial,Action<string> apply){var input=new TextBox{Text=initial,PlaceholderText="#199A61",MaxLength=7};AutomationProperties.SetAutomationId(input,"color-hex");var picker=new ColorView{Color=Color.Parse(initial),IsAlphaEnabled=false};picker.ColorChanged+=(_,_)=>input.Text=$"#{picker.Color.R:X2}{picker.Color.G:X2}{picker.Color.B:X2}";input.TextChanged+=(_,_)=>{if(Palette.Valid(input.Text))picker.Color=Color.Parse(input.Text!);};var error=Ui.Text(app,"拖动选择颜色，或输入十六进制颜色",11,color:Ui.Secondary(app.Dark));Window? w=null;var save=Ui.Button(app,"应用",()=>{var hex=input.Text?.Trim();if(!Palette.Valid(hex)){error.Text="格式应为 #199A61";return;}apply(hex!.ToUpperInvariant());w?.Close();});AutomationProperties.SetAutomationId(save,"color-apply");var preset=new StackPanel{Orientation=Orientation.Horizontal,Spacing=8};var swatches=new[]{"#199A61","#3478F6","#2B8A60","#54B985","#8DD5AA","#CDEBD7"};for(var i=0;i<swatches.Length;i++){var hex=swatches[i];var b=Ui.Button(app," ",()=>input.Text=hex);b.Width=28;b.Background=Ui.Brush(hex);ToolTip.SetTip(b,hex);AutomationProperties.SetName(b,hex);AutomationProperties.SetAutomationId(b,"color-preset-"+i);preset.Children.Add(b);}w=new Window{Title=title,Width=400,SizeToContent=SizeToContent.Height,CanResize=false,WindowStartupLocation=WindowStartupLocation.CenterOwner,Background=Ui.Brush(Ui.Surface(app.Dark)),Content=new StackPanel{Margin=new Thickness(20),Spacing=14,Children={Ui.Text(app,title,16,true),picker,preset,input,error,save}}};w.ActualThemeVariantChanged+=(_,_)=>{w.Background=Ui.Brush(Ui.Surface(app.Dark));error.Foreground=Ui.Brush(Ui.Secondary(app.Dark));if(w.Content is StackPanel content&&content.Children.FirstOrDefault() is TextBlock header)header.Foreground=Ui.Brush(Ui.Ink(app.Dark));};w.KeyDown+=(_,e)=>{if(e.Key==Key.Escape)w.Close();};Ui.Fit(w);return w;}
}
static class Startup {
    const string Key=@"Software\Microsoft\Windows\CurrentVersion\Run";
    internal static bool Matches(object? value,string? executable)=>
        !string.IsNullOrEmpty(executable)&&value is string command&&string.Equals(command,"\""+executable+"\"",StringComparison.OrdinalIgnoreCase);
    public static bool Enabled{get{if(!OperatingSystem.IsWindows()||Program.Preview)return false;using var key=Registry.CurrentUser.OpenSubKey(Key);return Matches(key?.GetValue("LooppixMeter"),Environment.ProcessPath);}}
    public static void Set(bool enabled){if(!OperatingSystem.IsWindows()||Program.Preview)return;using var key=Registry.CurrentUser.CreateSubKey(Key);if(enabled)key.SetValue("LooppixMeter","\""+Environment.ProcessPath+"\"");else key.DeleteValue("LooppixMeter",false);}
}
