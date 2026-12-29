using Avalonia;
using Avalonia.Controls;
using Avalonia.Input;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Controls.Primitives;
using Avalonia.Automation;
using Avalonia.VisualTree;
using LooppixMeter.Core;
namespace LooppixMeter.Desktop;
sealed partial class MeterWindow:Window {
    readonly MeterApp app;MeterController M=>app.Controller;bool tasks;
    // Without another usable tool the panel stays exactly the Codex panel it always was.
    // Both are what the panel was last drawn with. States change on other threads, so asking again could name another tool.
    QuotaToolStatus[] drawn=[];
    internal QuotaToolId Tool {get;private set;}=QuotaToolId.Codex;
    QuotaToolStatus[] Pages()=>drawn;
    internal bool TabsVisible=>drawn.Length>1;
    void LookUp(){do{Tool=M.ShownTool;drawn=M.Pages;}while(drawn.All(t=>t.Id!=Tool));}
    bool ToolBusy=>M.Tools.FirstOrDefault(t=>t.Id==Tool)?.Busy==true;
    // A manual read is also what lifts Claude's pause, so it is only ever for the tool the user sees. When that one is no
    // longer the page, because it is gone or another was picked, nothing is read and the panel catches up.
    void RefreshTool(QuotaToolId tool){
        if(tool!=Tool||M.ShownTool!=tool||M.Pages.All(t=>t.Id!=tool)){Refresh();if(IsVisible)PositionAtTray();return;}
        _=tool switch{QuotaToolId.Claude=>M.Claude.Refresh(manual:true),QuotaToolId.Antigravity=>M.Antigravity.Refresh(manual:true),_=>M.Service.Refresh(manual:true)};
    }
    internal void SelectTool(QuotaToolId tool){M.ChooseTool(tool);Refresh();if(IsVisible)PositionAtTray();}
    public MeterWindow(MeterApp app){this.app=app;Title=I18n.T("app.title");Width=340;SizeToContent=SizeToContent.Height;CanResize=false;ShowInTaskbar=false;Topmost=true;WindowDecorations=Avalonia.Controls.WindowDecorations.None;Background=Brushes.Transparent;Ui.Fit(this);
        var purity=M.Purity;purity.Progressed+=PurityProgressed;Closed+=(_,_)=>purity.Progressed-=PurityProgressed;WatchRenaming();
        Deactivated+=(_,_)=>Blurred();KeyDown+=(_,e)=>{if(e.Key==Key.Escape){e.Handled=true;if(purityPage)ClosePurity();else Hide();}else if(e.Key==Key.R&&e.KeyModifiers.HasFlag(KeyModifiers.Control)&&!purityPage)RefreshTool(Tool);else if(purityPage&&!Renaming&&!e.Handled)e.Handled=ScrollByKey(e.Key);};
        // Hiding the panel counts as leaving the page: the address is masked again next time; showing resumes countdown.
        PropertyChanged+=(_,e)=>{if(e.Property!=IsVisibleProperty)return;if(!IsVisible){LeaveRenaming();showAddress=false;countdown?.Stop();countdown=null;cooling?.Stop();cooling=null;}else if(purityPage&&purityCheckButton is not null){UpdateCheckButton(purityCheckButton);}else UpdateReadButtons();};}
    public void PositionAtTray(){var screen=Screens.ScreenFromPoint(Position)??Screens.Primary;if(screen is null)return;var area=screen.WorkingArea;var scale=screen.Scaling;var h=Height>0&&double.IsFinite(Height)?Height:520;if(Content is Control content){content.Measure(new Size(340,double.PositiveInfinity));h=content.DesiredSize.Height;}Position=new PixelPoint(area.Right-(int)(352*scale),Math.Max(area.Y+8,area.Bottom-(int)((h+12)*scale)));}
    // Off in the preview, so that the panel can be looked at beside other windows.
    internal bool HideOnBlur=!Program.Preview;
    // Set while settings take over: the panel covers the spot until they are drawn, although it has lost the focus.
    internal bool StayOpen;
    internal void Blurred(){if(HideOnBlur&&!StayOpen)Hide();}
    string? focusKey;bool focusVisible;
    static string? KeyOf(Control c)=>AutomationProperties.GetAutomationId(c) is {Length:>0} id?id:AutomationProperties.GetName(c);
    internal void FocusById(string key){focusKey=key;RestoreFocus();}
    void RestoreFocus(){if(focusKey is null||!IsVisible||FocusManager?.GetFocusedElement() is Control now&&now!=this&&now.IsEffectivelyEnabled&&this.GetVisualDescendants().Contains(now)&&KeyOf(now)==focusKey)return;UpdateLayout();this.GetVisualDescendants().OfType<Button>().FirstOrDefault(b=>KeyOf(b)==focusKey&&b.IsEffectivelyEnabled)?.Focus(focusVisible?NavigationMethod.Tab:NavigationMethod.Unspecified);}
    // Everything that reads the tool on show: ↻, and the button on the sign-in page. Both rest while a read runs and for the
    // rest of the 15 seconds after it began; only their state changes each second, never the page around them.
    readonly List<Button> readButtons=[];Avalonia.Threading.DispatcherTimer? cooling;
    internal bool CoolingActive=>cooling?.IsEnabled==true;
    // Clearly paler than a live button, still readable.
    internal static string Resting(bool dark)=>dark?"#8E9096":"#6B6D73";
    void UpdateReadButtons(){
        cooling?.Stop();cooling=null;if(purityPage||readButtons.Count==0)return;
        var busy=ToolBusy;var wait=M.RefreshWait(Tool);var ready=!busy&&wait<=0;
        var why=busy?I18n.F("panel.refresh.busy",("tool",Tool.DisplayName())):wait>0?I18n.Plural("panel.refresh.wait",wait,("n",wait)):null;
        foreach(var b in readButtons){
            b.IsEnabled=ready;((TextBlock)b.Content!).Foreground=Ui.Brush(ready?Ui.Ink(app.Dark):Resting(app.Dark));ToolTip.SetTip(b,why??I18n.F("panel.refresh.tip",("tool",Tool.DisplayName())));AutomationProperties.SetHelpText(b,why??"");
        }
        if(ready&&focusKey is "refresh" or "signed-in"&&FocusManager?.GetFocusedElement() is not Button)RestoreFocus();
        if(busy||wait<=0||!IsVisible)return;
        cooling=new(){Interval=TimeSpan.FromSeconds(1)};cooling.Tick+=(_,_)=>UpdateReadButtons();cooling.Start();
    }
    Button ReadButton(string text,string id,double size=11){
        var tool=Tool;var b=Ui.Button(app,text,()=>RefreshTool(tool),size);AutomationProperties.SetAutomationId(b,id);ToolTip.SetShowOnDisabled(b,true);b.Resources["ButtonBackgroundDisabled"]=Brushes.Transparent;readButtons.Add(b);return b;
    }
    public void Refresh(){if(!Hold())Rebuild();}
    void Rebuild(){
        waiting=false;readButtons.Clear();LookUp();
        // The tree is rebuilt below; remember which control had the keyboard so Tab users are not thrown back to the start.
        if(FocusManager?.GetFocusedElement() is Button focused&&this.GetVisualDescendants().Contains(focused)){focusKey=KeyOf(focused);focusVisible=((IPseudoClasses)focused.Classes).Contains(":focus-visible");}
        var p=M.Prefs;
        var hint=p.Background switch{"frosted"=>new[]{WindowTransparencyLevel.AcrylicBlur,WindowTransparencyLevel.Transparent,WindowTransparencyLevel.None},"translucent"=>new[]{WindowTransparencyLevel.Transparent,WindowTransparencyLevel.None},_=>new[]{WindowTransparencyLevel.None}};TransparencyLevelHint=hint;TransparencyBackgroundFallback=Ui.Brush(Ui.Surface(app.Dark));
        var alpha=p.Background switch{"solid"=>1d,"translucent"=>1-p.Transparency*(app.Dark?.0028:.002),_=>.94-p.Transparency*(app.Dark?.003:.002)};var bg=Color.Parse(Ui.Surface(app.Dark));var background=new SolidColorBrush(Color.FromArgb((byte)(255*alpha),bg.R,bg.G,bg.B));
        var root=new StackPanel();if(purityPage){root.Children.Add(PurityHeader());root.Children.Add(PurityBody());UpdateReadButtons();Present(root,background);return;}
        purityCheckButton=null;progressView=null;
        var brand=new StackPanel{Orientation=Orientation.Horizontal,Spacing=9,Children={Brand.Mark(Ui.Brush(Ui.Ink(app.Dark))),Ui.Column(Ui.Text(app,"L O O P P I X",10.5,true),Ui.Text(app,"Meter",10,color:Ui.Secondary(app.Dark)))}};
        var refresh=ReadButton("↻","refresh",15);AutomationProperties.SetName(refresh,I18n.F("panel.refresh.name",("tool",Tool.DisplayName())));refresh.Margin=Out(right:5);
        var shield=Ui.Button(app,"",OpenPurity,help:I18n.T("panel.network.help"));shield.Content=new StackPanel{Orientation=Orientation.Horizontal,Spacing=5,Children={Ui.Icon(app,Icons.Shield,14),Ui.Text(app,I18n.T("panel.network"),11)}};shield.Padding=new Thickness(7,2);shield.VerticalContentAlignment=VerticalAlignment.Center;shield.Background=Ui.Brush(app.Dark?"#2B2C30":"#ECECE9");AutomationProperties.SetName(shield,I18n.T("panel.network.help"));AutomationProperties.SetAutomationId(shield,"purity-open");
        var right=new StackPanel{Orientation=Orientation.Horizontal,Spacing=8,Children={shield,refresh}};if(!TabsVisible)right.Children.Insert(0,Ui.Text(app,"CODEX",9.5,true,color:Ui.Secondary(app.Dark)));
        brand.VerticalAlignment=VerticalAlignment.Center;right.VerticalAlignment=VerticalAlignment.Center;var header=Ui.Row(brand,right);header.Height=48;header.Margin=new Thickness(22,0);root.Children.Add(header);if(TabsVisible)root.Children.Add(Tabs());
        root.Children.Add(Body());
        var settings=SettingsButton();settings.Margin=Out(left:5);var about=Ui.Button(app,I18n.T("panel.about"),app.ShowAbout,10.5);AutomationProperties.SetAutomationId(about,"about-open");about.Margin=Out(right:5);var footer=Ui.Row(settings,about);footer.Height=38;footer.Margin=new Thickness(22,0);root.Children.Add(footer);
        UpdateReadButtons();Present(root,background);
    }
    // Buttons that are only a word: their padding goes beyond the edge, so that the word lines up with the cards.
    static Thickness Out(double left=0,double right=0)=>new(-left,0,-right,0);
    // A new version adds a small dot and nothing else, so the panel keeps its size and layout.
    Button SettingsButton(){
        var notice=app.UpdateNotice;var b=Ui.Button(app,I18n.T("panel.settings"),()=>app.ShowSettings(fromPanel:true),10.5);AutomationProperties.SetName(b,I18n.T("panel.settings.name"));AutomationProperties.SetAutomationId(b,"settings-open");if(notice is null)return b;
        var label=(Control)b.Content!;b.Content=null;var dot=Ui.Dot(Ui.Good(app.Dark));AutomationProperties.SetAutomationId(dot,"update-dot");
        b.Content=new StackPanel{Orientation=Orientation.Horizontal,Spacing=6,Children={label,dot}};AutomationProperties.SetName(b,I18n.T("panel.settings.nameUpdate"));ToolTip.SetTip(b,notice);return b;
    }
    // All tools get the height of the tallest one, shared out between the sections, so switching never moves the panel.
    // Claude has the least to show, so its limits stay below the headline and the room is left at the bottom.
    // Sign-in, missing and error pages carry different content and keep their own height.
    Control Body(){
        var (sections,reserve)=Sections(Tool);double Natural(List<Control> parts,double extra)=>parts.Sum(c=>{c.Measure(new Size(296,double.PositiveInfinity));return c.DesiredSize.Height;})+extra;
        var own=Natural(sections,0);var target=own+reserve;
        var pages=Pages();if(pages.First(t=>t.Id==Tool).State.IsQuota())foreach(var t in pages.Where(t=>t.Id!=Tool&&t.State.IsQuota())){var (other,otherReserve)=Sections(t.Id);target=Math.Max(target,Natural(other,otherReserve));}
        var body=new StackPanel{Margin=new Thickness(22,0,22,10)};var left=Math.Round(target-own);
        for(var i=0;i<sections.Count;i++){if(i>0){var share=Math.Round(left/(sections.Count-i));if(Tool==QuotaToolId.Claude&&i<sections.Count-1)share=Math.Min(share,14);left-=share;var m=sections[i].Margin;sections[i].Margin=new Thickness(m.Left,m.Top+share,m.Right,m.Bottom);}body.Children.Add(sections[i]);}
        return body;
    }
    (List<Control> Parts,double Reserve) Sections(QuotaToolId tool){
        var codex=tool==QuotaToolId.Codex;var claude=tool==QuotaToolId.Claude;var p=M.Prefs;var status=drawn.First(t=>t.Id==tool);var state=status.State;var snapshot=status.Snapshot;var color=Palette.Status(p,state,app.Dark);var secondary=Ui.Secondary(app.Dark);var parts=new List<Control>();double reserve=0;
        if(state.IsQuota()&&snapshot?.Tightest is {} quota){
            var chip=Ui.Card(app,Ui.Text(app,"●  "+state.Title(),11,true,Palette.Readable(color,app.Dark)),6);chip.HorizontalAlignment=HorizontalAlignment.Left;chip.Height=25;chip.Padding=new Thickness(6,0);
            var number=Ui.Text(app,quota.Percentage[..^1],62);Ui.Figure(number).FontWeight=FontWeight.Light;number.FontSize=Math.Min(74,62*p.FontScale);
            var focusLine=claude?I18n.F("panel.focus.claude",("title",ClaudeGroups.Title(quota)))
                :codex?I18n.F("panel.focus.codex",("label",quota.Label),("period",quota.Period))
                :I18n.F("panel.focus.agy",("group",AntigravityGroups.DisplayName(quota.Bucket)),("period",quota.Period));
            var hero=Ui.Column(chip,Ui.Baseline(72,5,number,Ui.Text(app,"%",25,color:secondary),Ui.Text(app,I18n.T("panel.left"),14,color:secondary)),Full(Ui.Text(app,focusLine,11,color:secondary)));hero.Height=118;parts.Add(hero);
        }else{
            var none=codex&&M.NothingFound;var looking=codex&&M.StillLooking;
            var empty=new StackPanel{MinHeight=144,Spacing=8,Children={Ui.Text(app,none?I18n.T("panel.empty.noneTitle"):looking?I18n.T("panel.empty.lookingTitle"):status.StatusTitle,22,true),new TextBlock{Text=none?MeterController.NothingFoundText:looking?I18n.T("panel.empty.lookingBody"):status.StatusDetail,TextWrapping=TextWrapping.Wrap,FontSize=12*p.FontScale,Foreground=Ui.Brush(secondary)}}};
            void Action(string text,string id,Action run){var b=Ui.Button(app,text,run);AutomationProperties.SetAutomationId(b,id);empty.Children.Add(b);}
            void Link(string text,string id,string url)=>Action(text,id,()=>Ui.OpenUrl(url));
            var claudeGuide=I18n.ClaudeSetupUrl();const string agyGuide="https://antigravity.google/docs/install/";
            if(!codex&&state==MeterState.Login)empty.Children.Add(ReadButton(status.Busy?I18n.T("panel.empty.rereading"):I18n.T("panel.empty.signedIn"),"signed-in"));
            if(looking){}
            else if(none){
                Action(I18n.T("panel.empty.openSettings"),"empty-settings",()=>app.ShowSettings(fromPanel:true,group:"Claude"));
                Link(I18n.T("panel.empty.guideClaude"),"guide-claude",claudeGuide);Link(I18n.T("panel.empty.guideAgy"),"guide-antigravity",agyGuide);Action(I18n.T("panel.empty.guideCodex"),"guide-codex",()=>_ =M.OpenCodex());
            }else if(claude){
                if(state==MeterState.Missing)Action(I18n.T("panel.empty.openSettings"),"empty-settings",()=>app.ShowSettings(fromPanel:true,group:"Claude"));
                if(state is MeterState.Missing or MeterState.Login)Link(I18n.T("panel.empty.installAndSignIn"),"guide-claude",claudeGuide);
            }else if(!codex){if(state is MeterState.Login or MeterState.UpdateRequired)Link(I18n.T("panel.empty.installAndSignIn"),"guide-antigravity",agyGuide);}else if(state is MeterState.Missing or MeterState.Login){if(state==MeterState.Missing)Action(I18n.T("panel.empty.openSettings"),"empty-settings",()=>app.ShowSettings(fromPanel:true,group:"Codex"));Action(I18n.T("panel.empty.openCodexGuide"),"guide-codex",()=>_ =M.OpenCodex());}foreach(var b in empty.Children.OfType<Button>())b.Margin=Out(left:5);parts.Add(empty);
        }
        if(claude){if(snapshot is not null&&snapshot.Windows.Count>0)parts.Add(ClaudeCard(snapshot,state.IsQuota()||state==MeterState.Incomplete));}
        else if(!codex){if(snapshot is not null&&snapshot.Windows.Count>0)parts.AddRange(Groups(snapshot,state.IsQuota()||state==MeterState.Incomplete));}
        else if(snapshot is not null&&snapshot.Windows.Count>0){var heading=Ui.Row(Ui.Text(app,state.IsQuota()?I18n.T("panel.limits.heading"):I18n.T("panel.limits.previous"),10,color:secondary),Ui.Text(app,I18n.T("panel.limits.remainingCol"),10,color:secondary));heading.Margin=new Thickness(0,8,0,6);heading.Height=18;
            var rows=new StackPanel{Spacing=12};foreach(var w in snapshot.Windows){rows.Children.Add(QuotaRow(w,w.Period+(w.Bucket=="codex"?"":" · "+w.Label),Ui.Reset(w.ResetsAt),state.IsQuota(),tool));}
            parts.Add(Ui.Column(heading,Ui.Card(app,new ScrollViewer{Content=rows,Height=Math.Min(3,snapshot.Windows.Count)*56-12,HorizontalScrollBarVisibility=ScrollBarVisibility.Disabled})));
            var count=Ui.Text(app,snapshot.Resets?.Count is {} n?n.ToString():"—",26,true);var reset=Ui.Button(app,"",()=>{});
            var resetRight=new StackPanel{Orientation=Orientation.Horizontal,Spacing=5,Children={count}};
            if(I18n.Current!=AppLanguage.En||snapshot.Resets?.Count is not null)resetRight.Children.Add(Ui.Text(app,I18n.T("panel.resets.unit"),11,color:secondary));
            resetRight.Children.Add(Ui.Text(app,"›",11,color:secondary));
            reset.Content=Ui.Row(Ui.Text(app,I18n.T("panel.resets.title"),11,color:secondary),resetRight);reset.HorizontalContentAlignment=HorizontalAlignment.Stretch;reset.Height=38;reset.Margin=new Thickness(0,6,0,0);
            AutomationProperties.SetName(reset,snapshot.Resets?.Count is {} left?I18n.Plural("panel.resets.spokenCount",left,("n",left)):I18n.T("panel.resets.spokenUnknown"));AutomationProperties.SetAutomationId(reset,"resets");var expirations=ResetText(snapshot.Resets);ToolTip.SetTip(reset,expirations);reset.Click+=(_,_)=>{var flyout=new Flyout{Content=new TextBlock{Text=expirations,FontSize=11*p.FontScale,TextWrapping=TextWrapping.Wrap,MaxWidth=280},Placement=PlacementMode.Top};flyout.ShowAt(reset);};parts.Add(reset);
        }
        var usage=claude?M.ClaudeUsage:null;
        if(usage!=null)parts.Add(ClaudeDistribution(usage));
        if(codex){var (distribution,spare)=Distribution();parts.Add(distribution);reserve=spare;}
        var update=Ui.Text(app,snapshot is null?I18n.T("panel.footer.noQuota"):I18n.F(state.IsQuota()||state==MeterState.Incomplete?"panel.footer.updatedAt":"panel.footer.lastUpdated",("time",snapshot.FetchedAt.ToLocalTime().ToString("HH:mm",System.Globalization.CultureInfo.InvariantCulture))),10,color:secondary);update.HorizontalAlignment=HorizontalAlignment.Right;
        var note=Ui.Text(app,codex?M.CodexUsageIncomplete(7)?I18n.T("panel.footer.partialUsage"):I18n.T("panel.footer.codexNote"):!claude?I18n.T("panel.footer.agyNote"):usage?.Incomplete==true?I18n.T("panel.footer.partialUsage"):I18n.T("panel.footer.claudeNote"),10,color:secondary);if(claude||codex)AutomationProperties.SetAutomationId(note,"token-note");
        // One line where both fit; at the larger sizes the time goes below.
        note.Measure(Size.Infinity);update.Measure(Size.Infinity);var together=note.DesiredSize.Width+10+update.DesiredSize.Width<=296;note.Height=update.Height=18;
        var line=together?(Control)Ui.Row(note,update):Ui.Column(note,update);
        if(claude&&state.IsQuota()&&snapshot?.Incomplete==true){var missing=Ui.Text(app,I18n.T("panel.footer.claudePartialLimits"),10,color:secondary);missing.Height=18;line=Ui.Column(missing,line);}
        line.Margin=new Thickness(0,6,0,0);parts.Add(line);
        return (parts,reserve);
    }
    void Present(Control root,IBrush background){
        var offset=purityPage&&page is not null?page.Offset:default;var scroll=new ScrollViewer{Content=root,HorizontalScrollBarVisibility=ScrollBarVisibility.Disabled};page=purityPage?scroll:null;
        Content=Ui.Frame(app,background,scroll);
        // A rebuild (the eye, a finished check) must not throw a scrolled reader back to the top.
        if(offset!=default){UpdateLayout();scroll.Offset=offset;}
        RestoreFocus();
    }
    Control Tabs(){
        // With three tools the long name gets the wider column, so that none is shortened at the largest text.
        var pages=Pages();var grid=new Grid();
        foreach(var tool in pages){
            grid.ColumnDefinitions.Add(new ColumnDefinition(new GridLength(pages.Length>2&&tool.Id==QuotaToolId.Antigravity?1.25:1,GridUnitType.Star)));
            var selected=tool.Id==Tool;var state=tool.State;var dot=Ui.Dot(Palette.Status(M.Prefs,state,app.Dark));
            var label=Ui.Text(app,tool.Name,11,selected,selected?Ui.Ink(app.Dark):Ui.Secondary(app.Dark));
            var b=Ui.Button(app,"",()=>SelectTool(tool.Id));b.Content=new StackPanel{Orientation=Orientation.Horizontal,Spacing=7,Children={dot,label}};b.HorizontalContentAlignment=HorizontalAlignment.Center;b.VerticalContentAlignment=VerticalAlignment.Center;b.CornerRadius=new CornerRadius(6);
            if(selected)b.Background=Ui.Brush(app.Dark?"#45474D":"#FFFFFF");
            var status=state.IsQuota()&&tool.Snapshot?.Tightest is {} w?I18n.F("panel.tab.lowest",("status",tool.StatusTitle),("percent",w.Percentage)):tool.StatusTitle;
            AutomationProperties.SetName(b,I18n.F(selected?"panel.tab.spokenSelected":"panel.tab.spoken",("name",tool.Name),("status",status)));AutomationProperties.SetAutomationId(b,"tool-"+tool.Id);ToolTip.SetTip(b,I18n.F("panel.tab.tip",("name",tool.Name),("status",status)));
            Grid.SetColumn(b,grid.Children.Count);grid.Children.Add(b);
        }
        return new Border{Background=Ui.Brush(app.Dark?"#252629":"#E6E6E3"),CornerRadius=new CornerRadius(8),Padding=new Thickness(2),Margin=new Thickness(22,0,22,10),Child=grid};
    }
    // Fixed height keeps the panel the same size at every font size; the largest text gives up a little line spacing.
    // The forecast shares the line with the reset time and takes no room when there is none.
    Control QuotaRow(QuotaWindow w,string title,string reset,bool live,QuotaToolId tool)=>new StackPanel{Height=44,Spacing=M.Prefs.FontScale>1.2?1:4,Children={Ui.Row(Full(Ui.Text(app,title,11,true)),Ui.Text(app,w.Percentage,11,true)),Ui.Bar(app,w.Remaining,live?Palette.Status(M.Prefs,States.FromRemaining(w.Remaining),app.Dark):"#888888"),ResetLine(Ui.Text(app,reset,10,color:Ui.Secondary(app.Dark)),w,live,tool)}};
    Control ResetLine(TextBlock reset,QuotaWindow w,bool live,QuotaToolId tool){reset.Measure(Size.Infinity);return Ui.Row(reset,Forecast(w,live,tool,RowWidth-reset.DesiredSize.Width));}
    // The narrowest card there is: 296 less a padding of 13 on both sides.
    const double RowWidth=270;
    // It only shows up when the limit runs out before its reset, so it always warns, whatever is left now.
    Control Forecast(QuotaWindow w,bool live,QuotaToolId tool,double room){
        if(!live||M.Estimate(tool,w.Id) is not {} e)return new Panel();var now=DateTimeOffset.Now;if(e.RunsOutAt<=now)return new Panel();
        var brief=QuotaNotice.RunsOut(e.RunsOutAt,now);var full=w.ResetsAt is null?brief:I18n.F("forecast.beforeReset",("brief",brief));
        var text=Ui.Text(app,full,10,color:Palette.Status(M.Prefs,MeterState.Yellow,app.Dark));text.Margin=new Thickness(8,0,0,0);
        text.Measure(Size.Infinity);if(text.DesiredSize.Width>room)text.Text=brief;AutomationProperties.SetName(text,full);
        AutomationProperties.SetAutomationId(text,"estimate-"+w.Id);ToolTip.SetTip(text,I18n.F("forecast.tooltip",("full",full)));return text;
    }
    // Names from outside may be too long for the line; the tooltip has them in full.
    static TextBlock Full(TextBlock t){ToolTip.SetTip(t,t.Text);return t;}
    Control ClaudeCard(Snapshot snapshot,bool live){
        var heading=Ui.Row(Ui.Text(app,I18n.T("panel.limits.heading"),10.5,true,Ui.Secondary(app.Dark)),Ui.Text(app,live?I18n.T("panel.limits.remainingCol"):I18n.T("panel.limits.previous"),10,color:Ui.Secondary(app.Dark)));heading.Height=19;heading.Margin=new Thickness(0,0,0,6);
        var list=ClaudeGroups.Arrange(snapshot);var roomy=list.Count<4;var rows=new StackPanel{Spacing=roomy?12:8};foreach(var w in list){if(roomy&&rows.Children.Count>0)rows.Children.Add(new Border{Height=1,Background=Ui.Brush(app.Dark?"#3A3B3E":"#E5E5E7")});rows.Children.Add(QuotaRow(w,ClaudeGroups.Title(w),Ui.Reset(w.ResetsAt),live,QuotaToolId.Claude));}
        var card=Ui.Column(heading,Ui.Card(app,rows,roomy?13:10));card.Margin=new Thickness(0,8,0,0);return card;
    }
    IEnumerable<Control> Groups(Snapshot snapshot,bool live){
        bool first=true;
        foreach(var (title,windows) in AntigravityGroups.Arrange(snapshot)){
            var heading=Ui.Row(Ui.Text(app,title,10.5,true,Ui.Secondary(app.Dark)),Ui.Text(app,!first?"":live?I18n.T("panel.limits.remainingCol"):I18n.T("panel.limits.previous"),10,color:Ui.Secondary(app.Dark)));heading.Height=19;heading.Margin=new Thickness(0,0,0,6);
            var rows=new StackPanel{Spacing=8};
            foreach(var w in windows)rows.Children.Add(QuotaRow(w,w.Period,w.ResetsAt is null?I18n.T("quota.reset.notStarted"):Ui.Reset(w.ResetsAt),live,QuotaToolId.Antigravity));
            var group=Ui.Column(heading,Ui.Card(app,rows));group.Margin=new Thickness(0,first?8:6,0,0);first=false;yield return group;
        }
    }
    static string ResetText(ResetCredits? credits)=>I18n.F("panel.resets.viewOnly",("dates",ResetDates(credits)));
    static string ResetDates(ResetCredits? credits){if(credits is null)return I18n.T("panel.resets.none");var text=credits.Count is {} n?I18n.Plural("panel.resets.availableCount",n,("n",n)):I18n.T("panel.resets.countUnknown");if(credits.Expirations.Count==0)return text+I18n.T("panel.resets.noExpiry");return text+string.Join("\n",credits.Expirations.Take(8).Select((d,i)=>I18n.F("panel.resets.item",("n",i+1),("when",d is not null?I18n.FormatMonthDayTime(d.Value):I18n.T("panel.resets.itemNoDate")),("suffix",d is not null?I18n.T(d<=DateTimeOffset.Now?"panel.resets.itemExpired":"panel.resets.itemExpires"):""))));}
    // Spare is the room the other list (projects or tasks) would need, so that switch does not move the panel either.
    (Control Section,double Spare) Distribution(){var recent=UsageSummary.Filter(M.Usage.Tasks,7,DateTimeOffset.Now).Where(x=>x.Tokens.Total>0).ToList();long total=recent.Sum(x=>x.Tokens.Total);List<UsagePart> Parts(bool byTask)=>UsageSummary.Compact(byTask?recent.OrderByDescending(x=>x.Tokens.Total).ThenBy(x=>x.Id,StringComparer.Ordinal).Select(x=>new UsagePart(x.Id,x.Title,x.Tokens.Total,x.Instruction?.DisplayText??I18n.T("panel.tokens.oldNoInstruction"))).ToList():UsageSummary.Projects(recent)).ToList();var parts=Parts(tasks);int Rows(int count)=>Math.Max(1,(count+1)/2);var rows=Rows(parts.Count);var spare=(Math.Max(rows,Rows(Parts(!tasks).Count))-rows)*18;
        var switches=Ui.Segments(app,24,10.5,8,("by-project",I18n.T("panel.tokens.byProject"),!tasks,()=>{tasks=false;Refresh();}),("by-task",I18n.T("panel.tokens.byTask"),tasks,()=>{tasks=true;Refresh();}));
        var section=new StackPanel{Margin=new Thickness(0,6,0,0),Children={Ui.Row(ToAnalysis(QuotaToolId.Codex),switches)}};
        section.Children.Add(Shares(parts,total,rows,M.IndexedAt is null?I18n.T("panel.tokens.indexing"):M.Usage.Files==0?I18n.T("panel.tokens.noFiles"):I18n.T("panel.tokens.noRecentTasks"),
            I18n.T("panel.tokens.codexHelp"),part=>app.ShowAnalysis(!tasks&&!part.Other?part.Id:null,tasks&&!part.Other?part.Id:null,QuotaToolId.Codex)));
        return (section,spare);
    }
    Button ToAnalysis(QuotaToolId tool){var b=Ui.Button(app,I18n.T("panel.tokens.heading"),()=>app.ShowAnalysis(tool:tool),11);b.Margin=Out(left:5);AutomationProperties.SetName(b,I18n.T("panel.tokens.headingSpoken"));AutomationProperties.SetAutomationId(b,"analysis-open");return b;}
    // Claude Code writes down projects and replies but no tasks, so there is nothing to switch to.
    Control ClaudeDistribution(ClaudeUsageState usage){
        var now=DateTimeOffset.Now;var gap=M.ClaudeUsageGap(usage,7,now);var parts=new List<UsagePart>();var secondary=Ui.Secondary(app.Dark);
        if(gap is null&&usage.Result is {} result)parts=UsageSummary.Compact(ClaudeUsageSummary.Projects(ClaudeUsageSummary.Filter(result.Rows,7,now)));
        var card=Shares(parts,parts.Sum(x=>x.Total),Math.Max(1,(parts.Count+1)/2),gap??"",I18n.T("panel.tokens.claudeHelp"),
            part=>app.ShowAnalysis(part.Other?null:part.Id,tool:QuotaToolId.Claude));
        var section=Ui.Column(Ui.Row(ToAnalysis(QuotaToolId.Claude),Ui.Text(app,I18n.T("panel.tokens.last7Days"),10,color:secondary)),card);section.Margin=new Thickness(0,6,0,0);return section;
    }
    // One bar for all, then up to four parts in two columns, for either tool.
    Control Shares(List<UsagePart> parts,long total,int rows,string nothing,string help,Action<UsagePart> open){
        var colors=Palette.Colors(M.Prefs,app.Dark);
        var grid=new Grid{RowDefinitions=new RowDefinitions(rows>1?"3,4,18,18":"3,4,18"),ColumnDefinitions=new ColumnDefinitions("*,*")};
        if(total>0){var bar=new Grid{Height=3,ClipToBounds=true};for(int i=0;i<parts.Count;i++){bar.ColumnDefinitions.Add(new ColumnDefinition(new GridLength(parts[i].Total,GridUnitType.Star)));var segment=new Border{Background=Ui.Brush(colors[i]),Margin=new Thickness(0,0,.5,0)};Grid.SetColumn(segment,i);bar.Children.Add(segment);}Grid.SetColumnSpan(bar,2);grid.Children.Add(bar);
            for(int i=0;i<parts.Count;i++){var index=i;var part=parts[i];var textColor=Palette.Readable(colors[i],app.Dark);var name=Ui.Text(app,part.Title,10.5);var marker=new Border{Width=6,Height=6,Background=Ui.Brush(colors[i]),CornerRadius=new CornerRadius(1.5),VerticalAlignment=VerticalAlignment.Center};var label=new Grid{ColumnDefinitions=new ColumnDefinitions(I18n.Current==AppLanguage.ZhHans?"6,4,*,0,Auto":"6,4,*,4,Auto")};label.Children.Add(marker);Grid.SetColumn(name,2);label.Children.Add(name);var share=Ui.Text(app,UsageSummary.Percentage(part.Total,total),12,true,textColor);Grid.SetColumn(share,4);label.Children.Add(share);
                var b=Ui.Button(app,"",()=>open(part));Avalonia.Automation.AutomationProperties.SetName(b,I18n.F("panel.tokens.shareSpoken",("title",part.Title),("percent",UsageSummary.Percentage(part.Total,total))));AutomationProperties.SetAutomationId(b,"share-"+part.Id);b.Content=label;b.Height=18;b.Padding=new Thickness(0);b.HorizontalContentAlignment=HorizontalAlignment.Stretch;b.Margin=new Thickness(index%2==0?0:7,0,index%2==0?7:0,0);ToolTip.SetTip(b,I18n.F("panel.tokens.shareTip",("title",part.Title),("help",part.Help),("tokens",part.Total.ToString("N0",System.Globalization.CultureInfo.InvariantCulture))));Grid.SetColumn(b,i%2);Grid.SetRow(b,i/2+2);grid.Children.Add(b);}
        }else{var empty=Ui.Text(app,nothing,10.5,color:Ui.Secondary(app.Dark));Grid.SetColumnSpan(empty,2);Grid.SetRowSpan(empty,3);grid.Children.Add(empty);}
        var card=Ui.Card(app,grid,8);card.Padding=new Thickness(8,6);card.Height=19+18*rows;ToolTip.SetTip(card,help);return card;
    }
}
