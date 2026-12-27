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
    // Without a usable second tool the panel stays exactly the Codex panel it always was.
    internal bool TabsVisible=>M.Antigravity.Enabled&&M.Antigravity.State!=MeterState.Missing;
    internal QuotaToolId Tool=>TabsVisible&&M.Prefs.SelectedTool=="antigravity"?QuotaToolId.Antigravity:QuotaToolId.Codex;
    bool Codex=>Tool==QuotaToolId.Codex;
    bool ToolBusy=>Codex?M.Service.Busy:M.Antigravity.Busy;
    Task RefreshTool()=>Codex?M.Service.Refresh(manual:true):M.Antigravity.Refresh(manual:true);
    internal void SelectTool(QuotaToolId tool){M.Prefs.SelectedTool=tool==QuotaToolId.Antigravity?"antigravity":"codex";M.Save();Refresh();if(IsVisible)PositionAtTray();}
    public MeterWindow(MeterApp app){this.app=app;Title="Looppix Meter";Width=340;SizeToContent=SizeToContent.Height;CanResize=false;ShowInTaskbar=false;Topmost=true;WindowDecorations=Avalonia.Controls.WindowDecorations.None;Background=Brushes.Transparent;Ui.Fit(this);
        var purity=M.Purity;purity.Progressed+=PurityProgressed;Closed+=(_,_)=>purity.Progressed-=PurityProgressed;
        Deactivated+=(_,_)=>Blurred();KeyDown+=(_,e)=>{if(e.Key==Key.Escape){e.Handled=true;if(purityPage)ClosePurity();else Hide();}else if(e.Key==Key.R&&e.KeyModifiers.HasFlag(KeyModifiers.Control)&&!purityPage)_ =RefreshTool();else if(purityPage&&!e.Handled)e.Handled=ScrollByKey(e.Key);};
        // Hiding the panel counts as leaving the page: the address is masked again next time; showing resumes countdown.
        PropertyChanged+=(_,e)=>{if(e.Property!=IsVisibleProperty)return;if(!IsVisible){showAddress=false;countdown?.Stop();countdown=null;}else if(purityPage&&purityCheckButton is not null){UpdateCheckButton(purityCheckButton);}};}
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
    public void Refresh(){
        // The tree is rebuilt below; remember which control had the keyboard so Tab users are not thrown back to the start.
        if(FocusManager?.GetFocusedElement() is Button focused&&this.GetVisualDescendants().Contains(focused)){focusKey=KeyOf(focused);focusVisible=((IPseudoClasses)focused.Classes).Contains(":focus-visible");}
        var p=M.Prefs;
        var hint=p.Background switch{"frosted"=>new[]{WindowTransparencyLevel.AcrylicBlur,WindowTransparencyLevel.Transparent,WindowTransparencyLevel.None},"translucent"=>new[]{WindowTransparencyLevel.Transparent,WindowTransparencyLevel.None},_=>new[]{WindowTransparencyLevel.None}};TransparencyLevelHint=hint;TransparencyBackgroundFallback=Ui.Brush(Ui.Surface(app.Dark));
        var alpha=p.Background switch{"solid"=>1d,"translucent"=>1-p.Transparency*(app.Dark?.0028:.002),_=>.94-p.Transparency*(app.Dark?.003:.002)};var bg=Color.Parse(Ui.Surface(app.Dark));var background=new SolidColorBrush(Color.FromArgb((byte)(255*alpha),bg.R,bg.G,bg.B));
        var root=new StackPanel();if(purityPage){root.Children.Add(PurityHeader());root.Children.Add(PurityBody());Present(root,background);return;}
        purityCheckButton=null;progressView=null;
        var brand=new StackPanel{Orientation=Orientation.Horizontal,Spacing=9,Children={Brand.Mark(Ui.Brush(Ui.Ink(app.Dark))),Ui.Column(Ui.Text(app,"L O O P P I X",10.5,true),Ui.Text(app,"Meter",10,color:Ui.Secondary(app.Dark)))}};
        var refresh=Ui.Button(app,"↻",()=>_ =RefreshTool(),15,"刷新 "+Tool.DisplayName()+" 额度（最短间隔 15 秒）");refresh.IsEnabled=!ToolBusy;AutomationProperties.SetName(refresh,"刷新额度");AutomationProperties.SetAutomationId(refresh,"refresh");
        var shield=Ui.Button(app,"",OpenPurity,help:"网络纯净度");shield.Content=new StackPanel{Orientation=Orientation.Horizontal,Spacing=5,Children={Ui.Icon(app,Icons.Shield,14),Ui.Text(app,"网络",11)}};shield.Padding=new Thickness(7,2);shield.VerticalContentAlignment=VerticalAlignment.Center;shield.Background=Ui.Brush(app.Dark?"#2B2C30":"#ECECE9");AutomationProperties.SetName(shield,"网络纯净度");AutomationProperties.SetAutomationId(shield,"purity-open");
        var right=new StackPanel{Orientation=Orientation.Horizontal,Spacing=8,Children={shield,refresh}};if(!TabsVisible)right.Children.Insert(0,Ui.Text(app,"CODEX",9.5,true,color:Ui.Secondary(app.Dark)));
        brand.VerticalAlignment=VerticalAlignment.Center;right.VerticalAlignment=VerticalAlignment.Center;var header=Ui.Row(brand,right);header.Height=48;header.Margin=new Thickness(22,0);root.Children.Add(header);if(TabsVisible)root.Children.Add(Tabs());
        root.Children.Add(Body());
        var footer=Ui.Row(SettingsButton(),Ui.Button(app,"关于",app.ShowAbout,10.5));footer.Height=38;footer.Margin=new Thickness(22,0);root.Children.Add(footer);
        Present(root,background);
    }
    // A new version adds a small dot and nothing else, so the panel keeps its size and layout.
    Button SettingsButton(){
        var notice=app.UpdateNotice;var b=Ui.Button(app,"☷ 设置",()=>{if(notice is null)app.ShowSettings(fromPanel:true);else app.ShowUpdate(fromPanel:true);},10.5);AutomationProperties.SetAutomationId(b,"settings-open");if(notice is null)return b;
        var label=(Control)b.Content!;b.Content=null;var dot=Ui.Dot(Ui.Good(app.Dark));AutomationProperties.SetAutomationId(dot,"update-dot");
        b.Content=new StackPanel{Orientation=Orientation.Horizontal,Spacing=6,Children={label,dot}};AutomationProperties.SetName(b,"设置，有新版本");ToolTip.SetTip(b,notice);return b;
    }
    // Both tools get the height of the taller one, shared out between the sections, so switching never moves the panel.
    // Sign-in, missing and error pages carry different content and keep their own height.
    Control Body(){
        var (sections,reserve)=Sections(Tool);double Natural(List<Control> parts,double extra)=>parts.Sum(c=>{c.Measure(new Size(296,double.PositiveInfinity));return c.DesiredSize.Height;})+extra;
        var own=Natural(sections,0);var target=own+reserve;
        if(TabsVisible&&M.Service.State.IsQuota()&&M.Antigravity.State.IsQuota()){var (other,otherReserve)=Sections(Codex?QuotaToolId.Antigravity:QuotaToolId.Codex);target=Math.Max(target,Natural(other,otherReserve));}
        var body=new StackPanel{Margin=new Thickness(22,0,22,10)};var left=Math.Round(target-own);
        for(var i=0;i<sections.Count;i++){if(i>0){var share=Math.Round(left/(sections.Count-i));left-=share;var m=sections[i].Margin;sections[i].Margin=new Thickness(m.Left,m.Top+share,m.Right,m.Bottom);}body.Children.Add(sections[i]);}
        return body;
    }
    (List<Control> Parts,double Reserve) Sections(QuotaToolId tool){
        var codex=tool==QuotaToolId.Codex;var p=M.Prefs;var state=codex?M.Service.State:M.Antigravity.State;var snapshot=codex?M.Service.Snapshot:M.Antigravity.Snapshot;var color=Palette.Status(p,state,app.Dark);var secondary=Ui.Secondary(app.Dark);var parts=new List<Control>();double reserve=0;
        if(state.IsQuota()&&snapshot?.Tightest is {} quota){
            var chip=Ui.Card(app,Ui.Text(app,"●  "+state.Title(),11,true,Palette.Readable(color,app.Dark)),6);chip.HorizontalAlignment=HorizontalAlignment.Left;chip.Height=25;chip.Padding=new Thickness(6,0);
            var number=Ui.Text(app,quota.Percentage[..^1],62);number.FontWeight=FontWeight.Light;number.FontSize=Math.Min(74,62*p.FontScale);
            var hero=Ui.Column(chip,Ui.Baseline(72,5,number,Ui.Text(app,"%",25,color:secondary),Ui.Text(app,"剩余",14,color:secondary)),Ui.Text(app,(codex?"当前关注 · "+quota.Label:AntigravityGroups.DisplayName(quota.Bucket))+" · "+quota.Period,11,color:secondary));hero.Height=118;parts.Add(hero);
        }else{
            var empty=new StackPanel{Height=144,Spacing=8,Children={Ui.Text(app,state.Title(tool),22,true),new TextBlock{Text=state.Detail(tool),TextWrapping=TextWrapping.Wrap,FontSize=12*p.FontScale,Foreground=Ui.Brush(secondary)}}};
            if(!codex){if(state is MeterState.Login or MeterState.UpdateRequired)empty.Children.Add(Ui.Button(app,"安装与登录说明 ↗",()=>Ui.OpenUrl("https://antigravity.google/docs/install/")));}else if(state is MeterState.Missing or MeterState.Login)empty.Children.Add(Ui.Button(app,"打开 Codex／安装指引 ↗",()=>_ =M.OpenCodex()));parts.Add(empty);
        }
        if(!codex){if(snapshot is not null&&snapshot.Windows.Count>0)parts.AddRange(Groups(snapshot,state.IsQuota()||state==MeterState.Incomplete));}
        else if(snapshot is not null&&snapshot.Windows.Count>0){var heading=Ui.Row(Ui.Text(app,state.IsQuota()?"额度明细":"上次读取 · 仅供参考",10,color:secondary),Ui.Text(app,"剩余",10,color:secondary));heading.Margin=new Thickness(0,8,0,6);heading.Height=18;
            var rows=new StackPanel{Spacing=12};foreach(var w in snapshot.Windows){rows.Children.Add(QuotaRow(w,w.Period+(w.Bucket=="codex"?"":" · "+w.Label),Ui.Reset(w.ResetsAt),state.IsQuota()));}
            parts.Add(Ui.Column(heading,Ui.Card(app,new ScrollViewer{Content=rows,Height=Math.Min(3,snapshot.Windows.Count)*56-12,HorizontalScrollBarVisibility=ScrollBarVisibility.Disabled})));
            var count=Ui.Text(app,snapshot.Resets?.Count is {} n?n.ToString():"—",26,true);var reset=Ui.Button(app,"",()=>{});reset.Content=Ui.Row(Ui.Text(app,"重置机会",11,color:secondary),new StackPanel{Orientation=Orientation.Horizontal,Spacing=5,Children={count,Ui.Text(app,"次",11,color:secondary)}});reset.HorizontalContentAlignment=HorizontalAlignment.Stretch;reset.Height=38;reset.Margin=new Thickness(0,6,0,0);
            AutomationProperties.SetName(reset,"重置机会");var expirations=ResetText(snapshot.Resets);ToolTip.SetTip(reset,expirations);reset.Click+=(_,_)=>{var flyout=new Flyout{Content=new TextBlock{Text=expirations,FontSize=11*p.FontScale,TextWrapping=TextWrapping.Wrap,MaxWidth=280},Placement=PlacementMode.Top};flyout.ShowAt(reset);};parts.Add(reset);
        }
        if(codex){var (distribution,spare)=Distribution();parts.Add(distribution);reserve=spare;}
        var update=snapshot is null?"尚未获取额度":(state.IsQuota()||state==MeterState.Incomplete?"更新于 ":"上次更新 ")+snapshot.FetchedAt.ToLocalTime().ToString("HH:mm");var status=Ui.Row(Ui.Text(app,codex?"用量 · 近 7 天":"只读额度，不统计 Token",10,color:secondary),Ui.Text(app,update,10,color:secondary));status.Height=18;status.Margin=new Thickness(0,6,0,0);parts.Add(status);
        return (parts,reserve);
    }
    void Present(Control root,IBrush background){
        var offset=purityPage&&page is not null?page.Offset:default;var scroll=new ScrollViewer{Content=root,HorizontalScrollBarVisibility=ScrollBarVisibility.Disabled};page=purityPage?scroll:null;
        Content=new Border{Background=background,CornerRadius=new CornerRadius(14),BorderBrush=Ui.Brush(app.Dark?"#55565A":"#CCCCCF"),BorderThickness=new Thickness(.5),Child=scroll,ClipToBounds=true};
        // A rebuild (the eye, a finished check) must not throw a scrolled reader back to the top.
        if(offset!=default){UpdateLayout();scroll.Offset=offset;}
        RestoreFocus();
    }
    Control Tabs(){
        var grid=new Grid{ColumnDefinitions=new ColumnDefinitions("*,*")};
        foreach(var tool in M.Tools.Where(t=>t.Id!=QuotaToolId.Claude)){
            var selected=tool.Id==Tool;var state=tool.State;var dot=Ui.Dot(Palette.Status(M.Prefs,state,app.Dark));
            var label=Ui.Text(app,tool.Name,11,selected,selected?Ui.Ink(app.Dark):Ui.Secondary(app.Dark));
            var b=Ui.Button(app,"",()=>SelectTool(tool.Id));b.Content=new StackPanel{Orientation=Orientation.Horizontal,Spacing=7,Children={dot,label}};b.HorizontalContentAlignment=HorizontalAlignment.Center;b.VerticalContentAlignment=VerticalAlignment.Center;b.CornerRadius=new CornerRadius(6);
            if(selected)b.Background=Ui.Brush(app.Dark?"#45474D":"#FFFFFF");
            var status=state.IsQuota()&&tool.Snapshot?.Tightest is {} w?tool.StatusTitle+"，最低剩余 "+w.Percentage:tool.StatusTitle;
            AutomationProperties.SetName(b,tool.Name+"，"+status+(selected?"，已选中":""));AutomationProperties.SetAutomationId(b,"tool-"+tool.Id);ToolTip.SetTip(b,tool.Name+"："+status);
            Grid.SetColumn(b,tool.Id==QuotaToolId.Codex?0:1);grid.Children.Add(b);
        }
        return new Border{Background=Ui.Brush(app.Dark?"#252629":"#E6E6E3"),CornerRadius=new CornerRadius(8),Padding=new Thickness(2),Margin=new Thickness(22,0,22,10),Child=grid};
    }
    // Fixed height keeps the panel the same size at every font size; the largest text gives up a little line spacing.
    Control QuotaRow(QuotaWindow w,string title,string reset,bool live)=>new StackPanel{Height=44,Spacing=M.Prefs.FontScale>1.2?1:4,Children={Ui.Row(Ui.Text(app,title,11,true),Ui.Text(app,w.Percentage,11,true)),Ui.Bar(app,w.Remaining,live?Palette.Status(M.Prefs,States.FromRemaining(w.Remaining),app.Dark):"#888888"),Ui.Text(app,reset,10,color:Ui.Secondary(app.Dark))}};
    IEnumerable<Control> Groups(Snapshot snapshot,bool live){
        bool first=true;
        foreach(var (title,windows) in AntigravityGroups.Arrange(snapshot)){
            var heading=Ui.Row(Ui.Text(app,title,10.5,true,Ui.Secondary(app.Dark)),Ui.Text(app,!first?"":live?"剩余":"上次读取 · 仅供参考",10,color:Ui.Secondary(app.Dark)));heading.Height=19;heading.Margin=new Thickness(0,0,0,6);
            var rows=new StackPanel{Spacing=8};
            foreach(var w in windows)rows.Children.Add(QuotaRow(w,w.Period,w.ResetsAt is null?"尚未开始计时":Ui.Reset(w.ResetsAt),live));
            var group=Ui.Column(heading,Ui.Card(app,rows));group.Margin=new Thickness(0,first?8:6,0,0);first=false;yield return group;
        }
    }
    string ResetText(ResetCredits? credits){if(credits is null)return "当前账号暂未提供重置机会信息。";var text=credits.Count is {} n?$"可用 {n} 次\n":"可用次数未提供\n";if(credits.Expirations.Count==0)return text+"到期时间未提供。";return text+string.Join("\n",credits.Expirations.Take(8).Select((d,i)=>$"第{i+1}次 · "+(d?.ToLocalTime().ToString("M月d日 HH:mm")??"到期时间未提供")+(d is not null?(d<=DateTimeOffset.Now?" 已到期，请刷新核对":" 到期"):"")));}
    // Spare is the room the other list (projects or tasks) would need, so that switch does not move the panel either.
    (Control Section,double Spare) Distribution(){var recent=UsageSummary.Filter(M.Usage.Tasks,7,DateTimeOffset.Now).Where(x=>x.Tokens.Total>0).ToList();long total=recent.Sum(x=>x.Tokens.Total);List<UsagePart> Parts(bool byTask)=>UsageSummary.Compact(byTask?recent.OrderByDescending(x=>x.Tokens.Total).ThenBy(x=>x.Id,StringComparer.Ordinal).Select(x=>new UsagePart(x.Id,x.Title,x.Tokens.Total,x.Instruction?.Text??"这条旧记录没有可靠关联的指令。")).ToList():UsageSummary.Projects(recent)).ToList();var parts=Parts(tasks);int Rows(int count)=>Math.Max(1,(count+1)/2);var rows=Rows(parts.Count);var spare=(Math.Max(rows,Rows(Parts(!tasks).Count))-rows)*18;var colors=Palette.Colors(M.Prefs,app.Dark);
        var switches=new StackPanel{Orientation=Orientation.Horizontal,Children={Ui.Button(app,tasks?"项目":"✓ 项目",()=>{tasks=false;Refresh();},10.5),Ui.Button(app,tasks?"✓ 任务":"任务",()=>{tasks=true;Refresh();},10.5)}};
        var section=new StackPanel{Margin=new Thickness(0,6,0,0),Children={Ui.Row(Ui.Button(app,"Token 分布 ›",()=>app.ShowAnalysis(),11),switches)}};
        var grid=new Grid{RowDefinitions=new RowDefinitions(rows>1?"3,4,18,18":"3,4,18"),ColumnDefinitions=new ColumnDefinitions("*,*")};
        if(total>0){var bar=new Grid{Height=3,ClipToBounds=true};for(int i=0;i<parts.Count;i++){bar.ColumnDefinitions.Add(new ColumnDefinition(new GridLength(parts[i].Total,GridUnitType.Star)));var segment=new Border{Background=Ui.Brush(colors[i]),Margin=new Thickness(0,0,.5,0)};Grid.SetColumn(segment,i);bar.Children.Add(segment);}Grid.SetColumnSpan(bar,2);grid.Children.Add(bar);
            for(int i=0;i<parts.Count;i++){var index=i;var part=parts[i];var textColor=Palette.Readable(colors[i],app.Dark);var name=Ui.Text(app,part.Title,10.5);var marker=new Border{Width=6,Height=6,Background=Ui.Brush(colors[i]),CornerRadius=new CornerRadius(1.5),VerticalAlignment=VerticalAlignment.Center};var label=new Grid{ColumnDefinitions=new ColumnDefinitions("6,4,*,Auto")};label.Children.Add(marker);Grid.SetColumn(name,2);label.Children.Add(name);var share=Ui.Text(app,UsageSummary.Percentage(part.Total,total),12,true,textColor);Grid.SetColumn(share,3);label.Children.Add(share);
                var b=Ui.Button(app,"",()=>app.ShowAnalysis(!tasks&&!part.Other?part.Id:null,tasks&&!part.Other?part.Id:null));Avalonia.Automation.AutomationProperties.SetName(b,part.Title+"，"+UsageSummary.Percentage(part.Total,total));b.Content=label;b.Height=18;b.Padding=new Thickness(0);b.HorizontalContentAlignment=HorizontalAlignment.Stretch;b.Margin=new Thickness(index%2==0?0:7,0,index%2==0?7:0,0);ToolTip.SetTip(b,part.Title+"\n"+part.Help+"\n"+part.Total.ToString("N0")+" Token\n近 7 天 · 本机 Token，非会员额度扣减");Grid.SetColumn(b,i%2);Grid.SetRow(b,i/2+2);grid.Children.Add(b);}
        }else{var empty=Ui.Text(app,M.IndexedAt is null?"正在整理本机任务记录…":M.Usage.Files==0?"暂未找到可读取的任务记录":"近 7 天暂无已结算用量",10.5,color:Ui.Secondary(app.Dark));Grid.SetColumnSpan(empty,2);Grid.SetRowSpan(empty,3);grid.Children.Add(empty);}
        var card=Ui.Card(app,grid,8);card.Padding=new Thickness(8,6);card.Height=19+18*rows;ToolTip.SetTip(card,"近 7 天 · 本机输入＋输出 Token（含缓存），不等于会员额度扣减。");section.Children.Add(card);return (section,spare);
    }
}
