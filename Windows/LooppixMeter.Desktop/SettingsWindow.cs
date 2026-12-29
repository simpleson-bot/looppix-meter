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
    public SettingsWindow(MeterApp app){this.app=app;Title=I18n.T("app.title.settings");Width=FullSize.Width;Height=FullSize.Height;CanResize=false;WindowStartupLocation=WindowStartupLocation.CenterScreen;
        // No title bar. The taskbar button stays, so a covered window can be found again; file dialogs must not make it vanish.
        WindowDecorations=Avalonia.Controls.WindowDecorations.None;TransparencyLevelHint=[WindowTransparencyLevel.Transparent];Background=Brushes.Transparent;drag=BeginMoveDrag;
        Ui.Fit(this);KeyDown+=(_,e)=>{if(e.Key!=Key.Escape)return;e.Handled=true;app.LeaveSettings();};WatchUpdates();Build();}
    internal Action<PointerPressedEventArgs> drag;
    internal static readonly Size FullSize=new(420,620);
    // The arrow and Esc always lead to the panel. Only coming from the panel, it is found as it was left.
    internal bool FromPanel;
    public void RefreshColors(){if(root is not null)Build();}
    enum KeyErrorKind { None, Empty, Save, Clear }
    TextBlock? agyStatus,keyStatus,keyNotice,saveStatus;TextBox? keyInput;Button? keyClear;KeyErrorKind keyError;CheckBox? agyOn;bool syncing;
    // Less-used choices, folded away until asked for or until the program they point to cannot be found.
    sealed record Fold(Button Toggle,Control Content,string Group);
    Fold? codexMore,agyMore,claudeMore;TextBlock? codexStatus;ScrollViewer? scroll;bool codexTrouble,agyTrouble,claudeTrouble;readonly HashSet<string> open=[];
    bool CodexTrouble{get{var c=app.Controller;return c.Service.State==MeterState.Missing||P.RecordsPath is not null&&c.IndexedAt is not null&&c.Usage.Files==0;}}
    bool AgyTrouble{get{var agy=app.Controller.Antigravity;return agy.State==MeterState.Missing||!agy.Enabled&&P.AntigravityEnabled is null&&P.AntigravityPath is not null;}}
    internal bool IsOpen(string group)=>open.Contains(group);
    internal void SetOpen(string group,bool value){if(value)open.Add(group);else open.Remove(group);foreach(var f in new[]{codexMore,agyMore,claudeMore})if(f?.Group==group){f.Content.IsVisible=value;Ui.SetDisclosure(app,f.Toggle,I18n.T("settings.advanced"),I18n.F("settings.advancedSpoken",("group",group)),value);}}
    // Opens once when trouble starts; after that the user may fold it again.
    void OpenOnTrouble(){var (codex,agy,claude)=(CodexTrouble,AgyTrouble,ClaudeTrouble);if(codex&&!codexTrouble)SetOpen("Codex",true);if(agy&&!agyTrouble)SetOpen("Antigravity",true);if(claude&&!claudeTrouble)SetOpen("Claude",true);(codexTrouble,agyTrouble,claudeTrouble)=(codex,agy,claude);}
    Fold More(string group,params Control[] children){
        var content=Stack(8,children);var toggle=Ui.Disclosure(app,"more-"+group,()=>SetOpen(group,!open.Contains(group)));return new(toggle,content,group);
    }
    static StackPanel Stack(double spacing,params Control[] children){var s=new StackPanel{Spacing=spacing};s.Children.AddRange(children);return s;}
    static Grid Pair(Control a,Control b){var g=new Grid{ColumnDefinitions=new ColumnDefinitions("*,8,*")};a.HorizontalAlignment=b.HorizontalAlignment=HorizontalAlignment.Stretch;Grid.SetColumn(b,2);g.Children.Add(a);g.Children.Add(b);return g;}
    TextBlock Note(string text)=>Ui.Wrapped(app,text,11,Ui.Secondary(app.Dark));
    string CodexStatus{get{var codex=app.Controller.Tools.First(t=>t.Id==QuotaToolId.Codex);return I18n.F("settings.claude.statusPlain",("title",codex.StatusTitle))+(codex.State==MeterState.Missing?I18n.T("settings.codex.statusMissingSuffix"):"")+(P.RecordsPath is not null&&app.Controller.IndexedAt is not null&&app.Controller.Usage.Files==0?I18n.T("settings.codex.statusNoRecordsSuffix"):"");}}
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
        if(c.AntigravityUnfound&&c.AntigravitySearching)return I18n.T("settings.agy.statusSearching");
        if(c.AntigravityUnfound||agy.State==MeterState.Missing)return I18n.T(P.AntigravityPath is null?"settings.agy.statusNotFoundAuto":"settings.agy.statusNotFoundChosen");
        return I18n.F("settings.claude.statusPlain",("title",agy.StatusTitle));
    }}
    string KeyStatus=>app.Controller.PurityKeyState switch {PurityKeyState.Ready=>I18n.T("settings.purity.keySaved"),PurityKeyState.Unreadable=>I18n.T("settings.purity.keyUnreadable"),_=>I18n.T("settings.purity.keyMissing")};
    void ShowKeyStatus(){
        var state=app.Controller.PurityKeyState;
        if(keyStatus is not null)keyStatus.Text=KeyStatus;
        if(keyClear is not null)keyClear.IsEnabled=app.Controller.CanClearPurityKey;
        var err=keyError switch{KeyErrorKind.Empty=>I18n.T("settings.purity.keyEmptyError"),KeyErrorKind.Save=>I18n.T("settings.purity.keySaveError"),KeyErrorKind.Clear=>I18n.T("settings.purity.keyClearError"),_=>null};
        var notice=err??(state==PurityKeyState.Unreadable?I18n.T("settings.purity.keyUnreadableNotice"):null);
        if(keyNotice is not null){keyNotice.Text=notice??"";keyNotice.IsVisible=notice is not null;}
    }
    Control Section(string id,string title,params Control[] children){
        var heading=Ui.Text(app,title,12,true,Ui.Secondary(app.Dark));heading.Margin=new Thickness(2,0,0,0);AutomationProperties.SetHeadingLevel(heading,2);
        var card=Ui.Card(app,Stack(8,children),12);card.ClipToBounds=false;AutomationProperties.SetAutomationId(card,"group-"+id);return Stack(6,heading,card);
    }
    Control CodexSection(){
        codexStatus=Note(CodexStatus);
        var pick=Ui.Outlined(app,I18n.T("settings.codex.pick"),"codex-pick",async()=>{var items=await StorageProvider.OpenFilePickerAsync(new(){Title=I18n.T("settings.codex.pickTitle"),AllowMultiple=false,FileTypeFilter=[new FilePickerFileType(I18n.T("settings.codex.pickFilter")){Patterns=["*.exe"]}]});if(items.Count>0){P.CodexPath=items[0].TryGetLocalPath();Save();app.Controller.Service.Reconnect();}},I18n.T("settings.codex.pickTip"));
        var auto=Ui.Outlined(app,I18n.T("settings.claude.auto"),"codex-auto",()=>{P.CodexPath=null;Save();app.Controller.Service.Reconnect();},I18n.T("settings.codex.autoTip"));
        var records=Ui.Outlined(app,I18n.T("settings.codex.recordsPick"),"records-pick",async()=>{var items=await StorageProvider.OpenFolderPickerAsync(new(){Title=I18n.T("settings.codex.recordsPickTitle"),AllowMultiple=false});if(items.Count>0){P.RecordsPath=items[0].TryGetLocalPath();app.Controller.ChangeRecordsHome();}},I18n.T("settings.codex.recordsPickTip"));
        var standard=Ui.Outlined(app,I18n.T("settings.codex.recordsAuto"),"records-auto",()=>{P.RecordsPath=null;app.Controller.ChangeRecordsHome();},I18n.T("settings.codex.recordsAutoTip"));
        codexMore=More("Codex",Note(I18n.T("settings.codex.program")),Pair(pick,auto),Note(I18n.T("settings.codex.recordsLabel")),Pair(records,standard));
        return Section("Codex","Codex",codexStatus,Pair(Ui.Outlined(app,I18n.T("settings.codex.guide"),"codex-guide",()=>Ui.OpenUrl("https://learn.chatgpt.com/docs/app/windows")),codexMore.Toggle),codexMore.Content);
    }
    static Button Wide(Button b){b.HorizontalAlignment=HorizontalAlignment.Stretch;return b;}
    Control AntigravitySection(){
        var on=new CheckBox{Content=I18n.T("settings.agy.enable"),IsChecked=app.Controller.Antigravity.Enabled,FontSize=12*P.FontScale};on.IsCheckedChanged+=(_,_)=>{if(!syncing)app.Controller.SetAntigravityEnabled(on.IsChecked==true);};agyOn=on;
        agyStatus=Ui.Wrapped(app,AgyStatus,11,Ui.Secondary(app.Dark));
        var pick=Ui.Outlined(app,I18n.T("settings.agy.pick"),"agy-pick",async()=>{var items=await StorageProvider.OpenFilePickerAsync(new(){Title=I18n.T("settings.agy.pickTitle"),AllowMultiple=false,FileTypeFilter=[new FilePickerFileType(I18n.T("settings.agy.program")){Patterns=["agy.exe"]}]});if(items.Count>0&&items[0].TryGetLocalPath() is {} path)app.Controller.SetAntigravityPath(path);},I18n.T("settings.agy.pickTip"));
        var auto=Ui.Outlined(app,I18n.T("settings.claude.auto"),"agy-auto",()=>app.Controller.SetAntigravityPath(null),I18n.T("settings.agy.autoTip"));
        AutomationProperties.SetAutomationId(on,"agy-on");agyMore=More("Antigravity",Note(I18n.T("settings.agy.program")),Pair(pick,auto));
        return Section("Antigravity","Antigravity",on,agyStatus,agyMore.Toggle,agyMore.Content);
    }
    Control PuritySection(){
        keyInput=new TextBox{PasswordChar='●',MaxLength=128,FontSize=12*P.FontScale};AutomationProperties.SetName(keyInput,I18n.T("settings.purity.keyInputName"));AutomationProperties.SetAutomationId(keyInput,"key-input");
        keyStatus=Ui.Text(app,KeyStatus,11,true);
        keyNotice=Ui.Wrapped(app,"",11,Palette.Readable("#F24A4F",app.Dark,app.Dark?"#252629":"#FFFFFF"));
        var save=Ui.ActionButton(app,I18n.T("common.save"),"key-save",()=>{if(string.IsNullOrWhiteSpace(keyInput.Text)){keyError=KeyErrorKind.Empty;ShowKeyStatus();return;}try{app.Controller.SavePurityKey(keyInput.Text);keyInput.Text="";keyError=KeyErrorKind.None;ShowKeyStatus();}catch{keyError=KeyErrorKind.Save;ShowKeyStatus();}},primary:true);
        keyClear=Ui.ActionButton(app,I18n.T("common.clear"),"key-clear",()=>{try{app.Controller.ClearPurityKey();keyInput.Text="";keyError=KeyErrorKind.None;ShowKeyStatus();}catch{keyError=KeyErrorKind.Clear;ShowKeyStatus();}},primary:false);
        save.MinWidth=keyClear.MinWidth=76;
        var status=Ui.Row(Ui.Text(app,I18n.T("settings.purity.keyLabel"),11),keyStatus);
        ShowKeyStatus();
        return Section("purity",I18n.T("settings.group.purity"),
            Ui.Wrapped(app,I18n.T("settings.purity.intro"),11,Ui.Secondary(app.Dark)),
            status,keyNotice,keyInput,new StackPanel{Orientation=Orientation.Horizontal,Spacing=8,Children={save,keyClear}},
            Wide(Ui.Outlined(app,I18n.T("settings.purity.register"),"key-guide",()=>Ui.OpenUrl("https://proxycheck.io/"))));
    }
    void Save()=>app.Controller.Save();
    void Build(){
        // Rebuilding must not throw the user back to the top, drop the keyboard position or lose a half-typed key.
        var offset=scroll?.Offset??default;var typed=keyInput?.Text;var focused=FocusManager?.GetFocusedElement() as Control;var focusId=focused is null?null:AutomationProperties.GetAutomationId(focused);var ring=focused is not null&&((IPseudoClasses)focused.Classes).Contains(":focus-visible");
        var body=new StackPanel{Spacing=14,Margin=new Thickness(20,2,20,18)};
        // Outside the scrolling part, so the way back is always in view.
        var header=new Border{Background=Brushes.Transparent,Child=Ui.BackHeader(app,I18n.T("settings.heading"),Ui.IconButton(app,Icons.Back,"settings-back",I18n.T("settings.back.help"),app.LeaveSettings),14)};DockPanel.SetDock(header,Dock.Top);AutomationProperties.SetAutomationId(header,"settings-top");
        // The strip beside the arrow moves the window; the arrow handles its own clicks.
        header.PointerPressed+=(_,e)=>{if(e.GetCurrentPoint(header).Properties.IsLeftButtonPressed)drag(e);};
        saveStatus=Ui.Wrapped(app,app.Controller.SaveError??"",11,Palette.Readable("#F24A4F",app.Dark,Ui.Surface(app.Dark)));saveStatus.IsVisible=app.Controller.SaveError is not null;saveStatus.Margin=new Thickness(22,10);DockPanel.SetDock(saveStatus,Dock.Bottom);
        var show=new CheckBox{Content=I18n.T("settings.general.trayPercent"),IsChecked=P.ShowPercentage,FontSize=12*P.FontScale};show.IsCheckedChanged+=(_,_)=>{P.ShowPercentage=show.IsChecked==true;Save();};ToolTip.SetTip(show,I18n.T("settings.general.trayPercentTip"));
        var login=new CheckBox{Content=I18n.T("settings.general.loginStart"),IsChecked=Startup.Enabled,FontSize=12*P.FontScale,IsEnabled=OperatingSystem.IsWindows()&&!Program.Preview};login.IsCheckedChanged+=(_,_)=>{try{Startup.Set(login.IsChecked==true);}catch{Ui.Dialog(app,()=>I18n.T("settings.general.startupErrorTitle"),Ui.Text(app,I18n.T("settings.general.startupErrorBody"),12),()=>I18n.T("settings.general.startupErrorBody")).Show();login.IsChecked=Startup.Enabled;}};ToolTip.SetTip(login,I18n.T("settings.general.loginStartTip"));
        AutomationProperties.SetAutomationId(show,"tray-percent");AutomationProperties.SetAutomationId(login,"login-start");
        body.Children.Add(UpdateHint());body.Children.Add(Section("general",I18n.T("settings.group.general"),new StackPanel{Margin=new Thickness(0,-4),Children={show,login}}));
        body.Children.Add(Section("appearance",I18n.T("settings.group.appearance"),Appearance()));
        body.Children.Add(AlertSection());body.Children.Add(ClaudeSection());body.Children.Add(AntigravitySection());body.Children.Add(CodexSection());body.Children.Add(PuritySection());body.Children.Add(UpdateSection());
        body.Children.Add(Wide(Ui.Outlined(app,I18n.T("settings.quit"),"app-exit",app.Exit)));
        body.Children.Add(Ui.Wrapped(app,I18n.F("win.settings.footer",("version",MeterVersion.Name)),10,Ui.Secondary(app.Dark)));
        if(!string.IsNullOrEmpty(typed))keyInput!.Text=typed;
        foreach(var f in new[]{codexMore!,agyMore!,claudeMore!})SetOpen(f.Group,open.Contains(f.Group));OpenOnTrouble();
        scroll=new ScrollViewer{Content=body,HorizontalScrollBarVisibility=Avalonia.Controls.Primitives.ScrollBarVisibility.Disabled};
        TransparencyBackgroundFallback=Ui.Brush(Ui.Surface(app.Dark));root=Ui.Frame(app,Ui.Brush(Ui.Surface(app.Dark)),new DockPanel{Children={header,saveStatus,scroll}});Content=root;
        if(!IsVisible)return;UpdateLayout();scroll.Offset=offset;
        if(!string.IsNullOrEmpty(focusId))root.GetVisualDescendants().OfType<Control>().FirstOrDefault(c=>AutomationProperties.GetAutomationId(c)==focusId)?.Focus(ring?NavigationMethod.Tab:NavigationMethod.Unspecified);
    }
    Control[] Appearance(){
        var rows=new List<Control>();var dark=app.Dark;
        var langs=new[]{"system","zh-Hans","zh-Hant","en"};
        rows.Add(Setting(I18n.T("settings.appearance.language"),Combo("language",I18n.T("settings.appearance.language"),[I18n.T("settings.appearance.languageSystem"),"简体中文","繁體中文","English"],Array.IndexOf(langs,P.Language),i=>{var next=langs[i];if(next==P.Language)return;P.Language=next;Save();app.ApplyLanguage();if(app.Settings!=this){Ui.ApplyFont(this);Title=I18n.T("app.title.settings");Build();}})));
        var sizes=new[]{"small","standard","large","extraLarge"};rows.Add(Setting(I18n.T("settings.appearance.fontSize"),Combo("font-size",I18n.T("settings.appearance.fontSize"),[I18n.T("settings.appearance.fontSize.small"),I18n.T("settings.appearance.fontSize.standard"),I18n.T("settings.appearance.fontSize.large"),I18n.T("settings.appearance.fontSize.extraLarge")],Array.IndexOf(sizes,P.FontSize),i=>{P.FontSize=sizes[i];Save();Build();})));
        var themes=new[]{"system","light","dark"};rows.Add(Setting(I18n.T("settings.appearance.theme"),Combo("theme",I18n.T("settings.appearance.theme"),[I18n.T("settings.appearance.theme.system"),I18n.T("settings.appearance.theme.light"),I18n.T("settings.appearance.theme.dark")],Array.IndexOf(themes,P.Theme),i=>{P.Theme=themes[i];Save();Build();})));
        var accent=new StackPanel{Orientation=Orientation.Horizontal,Spacing=4};var presets=new[]{(I18n.T("settings.appearance.accent.green"),"#199A61"),(I18n.T("settings.appearance.accent.blue"),"#3478F6"),(I18n.T("settings.appearance.accent.teal"),"#00A6B0"),(I18n.T("settings.appearance.accent.purple"),"#9B69E8")};var known=false;
        void PickAccent(string hex){P.Accent=hex;Save();Build();}
        void EditAccent()=>ColorEditor(I18n.T("settings.appearance.accent"),P.Accent,PickAccent);
        for(var i=0;i<presets.Length;i++){var (name,hex)=presets[i];var selected=string.Equals(P.Accent,hex,StringComparison.OrdinalIgnoreCase);known|=selected;accent.Children.Add(Ui.Swatch(app,name,"accent-"+i,hex,selected,()=>PickAccent(hex)));}
        if(!known)accent.Children.Add(Ui.Swatch(app,I18n.F("settings.appearance.accent.own",("hex",P.Accent)),"accent-own",P.Accent,true,EditAccent));
        var own=Ui.Outlined(app,I18n.T("settings.appearance.accent.pick"),"accent-pick",EditAccent,I18n.T("settings.appearance.accent.pickTip"));own.Height=28;own.Margin=new Thickness(4,0,0,0);accent.Children.Add(own);rows.Add(Setting(I18n.T("settings.appearance.accent"),accent));
        var palettes=new[]{"green","colorful","custom"};rows.Add(Setting(I18n.T("settings.appearance.palette"),Combo("palette",I18n.T("settings.appearance.palette"),[I18n.T("settings.appearance.palette.green"),I18n.T("settings.appearance.palette.colorful"),I18n.T("settings.appearance.palette.custom")],Array.IndexOf(palettes,P.UsagePalette),i=>{P.UsagePalette=palettes[i];Save();Build();})));
        var chips=new StackPanel{Orientation=Orientation.Horizontal,Spacing=6};
        for(var i=0;i<4;i++){var index=i;chips.Children.Add(Ui.ColorChip(app,(i+1).ToString(),I18n.F("settings.appearance.tokenColorName",("n",i+1)),"token-color-"+(i+1),Palette.Colors(P,dark)[i],()=>ColorEditor(I18n.F("settings.appearance.tokenColorTitle",("n",index+1)),Palette.Colors(P,app.Dark)[index],hex=>{Palette.Edit(P,index,hex,app.Dark);Save();Build();})));}
        var restore=Ui.Outlined(app,I18n.T("settings.appearance.paletteReset"),"palette-reset",()=>{P.UsagePalette="green";P.CustomColors=Palette.GreenLight.ToArray();Save();Build();});restore.Height=28;restore.Margin=new Thickness(2,0,0,0);chips.Children.Add(restore);rows.Add(Setting(I18n.T("settings.appearance.tokenColors"),chips));
        var backgrounds=new[]{"solid","translucent","frosted"};rows.Add(Setting(I18n.T("settings.appearance.background"),Combo("background",I18n.T("settings.appearance.background"),[I18n.T("settings.appearance.background.solid"),I18n.T("settings.appearance.background.translucent"),I18n.T("settings.appearance.background.frosted")],Array.IndexOf(backgrounds,P.Background),i=>{P.Background=backgrounds[i];Save();Build();})));
        var value=Ui.Text(app,Math.Round(P.Transparency)+"%",12,true);var slider=new Slider{Minimum=0,Maximum=100,Value=P.Transparency,IsEnabled=P.Background!="solid"};slider.Resources["SliderPreContentMargin"]=slider.Resources["SliderPostContentMargin"]=new GridLength(4);SliderColors(slider);slider.ValueChanged+=(_,_)=>{P.Transparency=slider.Value;value.Text=Math.Round(P.Transparency)+"%";Save();};ToolTip.SetTip(slider,I18n.T("settings.appearance.transparencyTip"));AutomationProperties.SetName(slider,I18n.T("settings.appearance.transparency"));AutomationProperties.SetAutomationId(slider,"transparency");
        rows.Add(Stack(2,Ui.Row(Ui.Text(app,I18n.T("settings.appearance.transparency"),11),value),slider,Ui.Row(Ui.Text(app,I18n.T("settings.appearance.moreSolid"),10,color:Ui.Secondary(dark)),Ui.Text(app,I18n.T("settings.appearance.moreClear"),10,color:Ui.Secondary(dark)))));
        rows.Add(Ui.Wrapped(app,I18n.T("settings.appearance.transparencyNote"),10,Ui.Secondary(dark)));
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
    internal Window CreateColorEditor(string title,string initial,Action<string> apply){var input=new TextBox{Text=initial,PlaceholderText="#199A61",MaxLength=7};AutomationProperties.SetAutomationId(input,"color-hex");var picker=new ColorView{Color=Color.Parse(initial),IsAlphaEnabled=false};picker.ColorChanged+=(_,_)=>input.Text=$"#{picker.Color.R:X2}{picker.Color.G:X2}{picker.Color.B:X2}";input.TextChanged+=(_,_)=>{if(Palette.Valid(input.Text))picker.Color=Color.Parse(input.Text!);};var error=Ui.Text(app,I18n.T("settings.colorEditor.hint"),11,color:Ui.Secondary(app.Dark));Window? w=null;var save=Ui.Button(app,I18n.T("common.apply"),()=>{var hex=input.Text?.Trim();if(!Palette.Valid(hex)){error.Text=I18n.T("settings.colorEditor.invalid");return;}apply(hex!.ToUpperInvariant());w?.Close();});AutomationProperties.SetAutomationId(save,"color-apply");var preset=new StackPanel{Orientation=Orientation.Horizontal,Spacing=8};var swatches=new[]{"#199A61","#3478F6","#2B8A60","#54B985","#8DD5AA","#CDEBD7"};for(var i=0;i<swatches.Length;i++){var hex=swatches[i];var b=Ui.Button(app," ",()=>input.Text=hex);b.Width=28;b.Background=Ui.Brush(hex);ToolTip.SetTip(b,hex);AutomationProperties.SetName(b,hex);AutomationProperties.SetAutomationId(b,"color-preset-"+i);preset.Children.Add(b);}w=new Window{Title=title,Width=400,SizeToContent=SizeToContent.Height,CanResize=false,WindowStartupLocation=WindowStartupLocation.CenterOwner,Background=Ui.Brush(Ui.Surface(app.Dark)),Content=new StackPanel{Margin=new Thickness(20),Spacing=14,Children={Ui.Text(app,title,16,true),picker,preset,input,error,save}}};w.ActualThemeVariantChanged+=(_,_)=>{w.Background=Ui.Brush(Ui.Surface(app.Dark));error.Foreground=Ui.Brush(Ui.Secondary(app.Dark));if(w.Content is StackPanel content&&content.Children.FirstOrDefault() is TextBlock header)header.Foreground=Ui.Brush(Ui.Ink(app.Dark));};w.KeyDown+=(_,e)=>{if(e.Key==Key.Escape)w.Close();};Ui.Fit(w);return w;}
}
static class Startup {
    const string Key=@"Software\Microsoft\Windows\CurrentVersion\Run";
    internal static bool Matches(object? value,string? executable)=>
        !string.IsNullOrEmpty(executable)&&value is string command&&string.Equals(command,"\""+executable+"\"",StringComparison.OrdinalIgnoreCase);
    public static bool Enabled{get{if(!OperatingSystem.IsWindows()||Program.Preview)return false;using var key=Registry.CurrentUser.OpenSubKey(Key);return Matches(key?.GetValue("LooppixMeter"),Environment.ProcessPath);}}
    public static void Set(bool enabled){if(!OperatingSystem.IsWindows()||Program.Preview)return;using var key=Registry.CurrentUser.CreateSubKey(Key);if(enabled)key.SetValue("LooppixMeter","\""+Environment.ProcessPath+"\"");else key.DeleteValue("LooppixMeter",false);}
}
