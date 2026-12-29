using Avalonia;
using Avalonia.Controls;
using Avalonia.Input;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.VisualTree;
using LooppixMeter.Core;
namespace LooppixMeter.Desktop;
sealed class AnalysisWindow:Window {
    internal ScrollViewer? RankScroll {get;private set;}
    readonly MeterApp app;int days=7;string? project,detail;bool conversations,resetScroll;QuotaToolId tool=QuotaToolId.Codex;
    internal QuotaToolId Tool=>tool;
    public AnalysisWindow(MeterApp app){this.app=app;Title=I18n.T("app.title.analysis");Width=740;Height=600;CanResize=false;WindowStartupLocation=WindowStartupLocation.CenterScreen;Ui.Fit(this);KeyDown+=(_,e)=>{if(e.Key==Key.Escape){if(detail is not null)CloseDetail();else Close();}if(e.Key==Key.W&&e.KeyModifiers.HasFlag(KeyModifiers.Control))Close();};}
    public void Select(string? project,string? task,QuotaToolId tool=QuotaToolId.Codex){this.tool=tool;source=Source();resetScroll=true;days=7;conversations=false;this.project=project;detail=task;Refresh();}
    // The window is rebuilt with every change; the keyboard stays where it was, by the id of the control. An open list of
    // ranges is left alone until it is closed, so that new records do not shut it under the user's hand.
    ComboBox? range;bool waiting;string? focusNext;
    void CloseDetail(){focusNext="usage-rank-"+detail;detail=null;Refresh();}
    public void Refresh(){
        if(range?.IsDropDownOpen==true){waiting=true;return;}
        waiting=false;var held=FocusManager?.GetFocusedElement() as Control;var ring=held is not null&&((IPseudoClasses)held.Classes).Contains(":focus-visible");
        static string? Id(Control? c)=>c is null?null:Avalonia.Automation.AutomationProperties.GetAutomationId(c);
        var keys=new[]{Id(held),held is null?null:focusNext};focusNext=null;Rebuild();
        if(held is null||!IsVisible)return;UpdateLayout();
        foreach(var key in keys)if(!string.IsNullOrEmpty(key)&&this.GetVisualDescendants().OfType<Control>().FirstOrDefault(c=>Id(c)==key&&c.IsEffectivelyEnabled) is {} next){next.Focus(ring?NavigationMethod.Tab:NavigationMethod.Unspecified);return;}
    }
    void Switch(QuotaToolId next){if(next==tool)return;tool=next;project=detail=null;resetScroll=true;Refresh();}
    // Same look as the tabs in the panel, in the same order.
    Control Tools()=>Ui.Segments(app,30,11,12,new[]{QuotaToolId.Claude,QuotaToolId.Codex}.Select(id=>("usage-"+id,id.DisplayName(),id==tool,(Action)(()=>Switch(id)))).ToArray());
    // Another records folder is another set of projects, even where a name occurs in both. Within one folder a project stays
    // chosen as long as it has records at all. Whether it has can only be said while every file can be read.
    string? source;
    string Source(){var p=app.Controller.Prefs;return tool+"|"+(tool==QuotaToolId.Claude?ClaudeUsageIndex.ConfigDirectory(p.ClaudeConfigDir):p.CodexHome);}
    void CheckProject(ClaudeUsageState claude){
        var now=Source();var changed=source is not null&&!source.Equals(now,StringComparison.OrdinalIgnoreCase);source=now;
        if(changed||project is not null&&Gone(project,claude)){project=detail=null;resetScroll=true;}
    }
    bool Gone(string project,ClaudeUsageState claude){
        var m=app.Controller;
        if(tool!=QuotaToolId.Claude)return m.IndexedAt is not null&&m.Usage.Unreadable==0&&!m.Usage.Tasks.Any(x=>x.Project==project);
        return claude is {Busy:false,Result:{Unreadable:0} r}&&(r.Rows.Count>0||!r.Incomplete)&&!r.Rows.Any(x=>x.Project.Equals(project,StringComparison.OrdinalIgnoreCase));
    }
    static string NothingThen=>I18n.T("analysis.nothingThen");
    // Orca's introduction is no title for a conversation; the task it was started with is.
    string Conversation(string id){
        var m=app.Controller;
        if(!m.Titles.TryGetValue(id,out var title))return I18n.T("analysis.unnamedConversation");
        return OrcaTask.IsUnknown(title)?m.Usage.Tasks.Where(x=>x.Conversation==id).MinBy(x=>x.Started)?.Title??OrcaTask.UnknownTitle:Instruction.ShowRedacted(title);
    }
    // One look at the records of Claude for the whole page: they may change at any moment on another thread.
    void Rebuild(){var claude=app.Controller.ClaudeUsage;CheckProject(claude);var previousOffset=resetScroll?Vector.Zero:RankScroll?.Offset??Vector.Zero;resetScroll=false;var m=app.Controller;Background=Ui.Brush(Ui.Surface(app.Dark));var recent=UsageSummary.Filter(m.Usage.Tasks,days,DateTimeOffset.Now);var all=recent.Sum(x=>x.Tokens.Total);var selected=recent.Where(x=>project is null||x.Project==project).ToList();var total=selected.Sum(x=>x.Tokens.Total);
        var root=new Grid{RowDefinitions=new RowDefinitions("78,*,Auto")};
        var filter=new ComboBox{ItemsSource=new[]{I18n.T("analysis.range.today"),I18n.T("analysis.range.7d"),I18n.T("analysis.range.30d"),I18n.T("analysis.range.all")},SelectedIndex=days switch{1=>0,30=>2,0=>3,_=>1},MinWidth=112,Height=30,MinHeight=0,FontSize=11*m.Prefs.FontScale};
        filter.SelectionChanged+=(_,_)=>{var next=new[]{1,7,30,0}[Math.Max(0,filter.SelectedIndex)];if(next==days)return;resetScroll=true;days=next;detail=null;Refresh();};
        filter.DropDownClosed+=(_,_)=>Avalonia.Threading.Dispatcher.UIThread.Post(()=>{if(waiting)Refresh();});range=filter;
        Avalonia.Automation.AutomationProperties.SetName(filter,I18n.T("analysis.range.name"));Avalonia.Automation.AutomationProperties.SetAutomationId(filter,"usage-range");
        var share=Ui.Outlined(app,I18n.T("analysis.shareWeekly"),"weekly-open",()=>app.ShowWeekly(),I18n.T("analysis.shareWeeklyTip"));share.VerticalAlignment=filter.VerticalAlignment=VerticalAlignment.Top;
        var heading=Ui.Row(Ui.Column(Ui.Text(app,I18n.T("analysis.heading"),20,true),Ui.Text(app,tool==QuotaToolId.Claude?I18n.T("analysis.sub.claude"):conversations?I18n.T("analysis.sub.conversations"):I18n.T("analysis.sub.tasks"),11,color:Ui.Secondary(app.Dark))),new StackPanel{Orientation=Orientation.Horizontal,Spacing=8,Children={Tools(),share,filter}});heading.Margin=new Thickness(22,16);root.Children.Add(heading);
        if(tool==QuotaToolId.Claude){Claude(root,previousOffset,claude);Content=root;return;}
        var split=new Grid{ColumnDefinitions=new ColumnDefinitions("200,*")};Grid.SetRow(split,1);root.Children.Add(split);
        var projects=new StackPanel{Spacing=8,Margin=new Thickness(12,10)};projects.Children.Add(Ui.Text(app,I18n.T("analysis.projectsHeading"),11,true,color:Ui.Secondary(app.Dark)));
        var allButton=ProjectButton(I18n.T("analysis.allProjects"),null,recent.Count==0?null:all,null,I18n.T("analysis.codexByCwd"));projects.Children.Add(allButton);
        // Right below, where it can be seen without scrolling.
        if(project is not null&&recent.All(x=>x.Project!=project))projects.Children.Add(ProjectButton(UsageSummary.ProjectName(project),project,null,null,NothingThen));
        foreach(var part in UsageSummary.Projects(recent)){var cnt=recent.Count(x=>x.Project==part.Id);projects.Children.Add(ProjectButton(part.Title,part.Id,part.Total,UsageSummary.Percentage(part.Total,all),I18n.Plural("analysis.taskCount",cnt,("n",cnt))));}
        split.Children.Add(new ScrollViewer{Content=projects,Background=Ui.Brush(app.Dark?"#242528":"#EEEEF0")});
        var right=new Grid{RowDefinitions=new RowDefinitions("76,22,*,Auto")};Grid.SetColumn(right,1);split.Children.Add(right);
        void Mode(bool by){conversations=by;resetScroll=true;detail=null;Refresh();}
        var modes=Ui.Segments(app,28,11,10,("usage-by-task",I18n.T("analysis.mode.task"),!conversations,()=>Mode(false)),("usage-by-conversation",I18n.T("analysis.mode.conversation"),conversations,()=>Mode(true)));
        var summary=Ui.Row(Ui.Column(Ui.Text(app,project is null?I18n.T("analysis.allProjects"):UsageSummary.ProjectName(project),17,true),Ui.Text(app,selected.Count==0?"":I18n.Plural("analysis.codexSummary",selected.Count,("tokens",total.ToString("N0",System.Globalization.CultureInfo.InvariantCulture)),("n",selected.Count)),11,color:Ui.Secondary(app.Dark))),modes);summary.Margin=new Thickness(20,12);right.Children.Add(summary);
        var denominator=Ui.Row(Ui.Text(app,I18n.T("analysis.sortByUsage"),10,color:Ui.Secondary(app.Dark)),Ui.Text(app,project is null?I18n.T("analysis.shareOfAll"):I18n.T("analysis.shareOfProject"),10,color:Ui.Secondary(app.Dark)));denominator.Margin=new Thickness(20,0,20,4);Grid.SetRow(denominator,1);right.Children.Add(denominator);
        denominator.IsVisible=selected.Count>0;
        var ranks=new List<(string Id,string Title,string Detail,Tokens Tokens,Instruction? Instruction,bool Partial)>();
        if(conversations){foreach(var group in selected.GroupBy(x=>x.Conversation)){var tokens=group.Aggregate(new Tokens(),(a,b)=>a+b.Tokens);var cnt=group.Count();ranks.Add((group.Key,Conversation(group.Key),I18n.Plural("analysis.taskCount",cnt,("n",cnt))+" · "+UsageSummary.ProjectName(group.First().Project),tokens,null,group.Any(x=>x.Partial)));}}
        else foreach(var t in selected)ranks.Add((t.Id,t.Title,Conversation(t.Conversation)+" · "+I18n.FormatMonthDayTime(t.Completed)+" · "+UsageSummary.ProjectName(t.Project),t.Tokens,t.Instruction,t.Partial));
        ranks=ranks.OrderByDescending(x=>x.Tokens.Total).ThenBy(x=>x.Id,StringComparer.Ordinal).ToList();var items=new StackPanel{Spacing=8,Margin=new Thickness(8,0,8,8)};var colors=Palette.Colors(m.Prefs,app.Dark);
        foreach(var (rank,index) in ranks.Select((r,i)=>(r,i))){var top=Ui.Row(Ui.Text(app,$"{index+1:00}   {rank.Title}",13,true),Ui.Text(app,rank.Partial&&rank.Tokens.Total==0?"—":UsageSummary.Percentage(rank.Tokens.Total,total),16,true));
            var card=new StackPanel{Spacing=7,Children={top,Ui.Text(app,rank.Detail+(rank.Partial?I18n.T("analysis.partialTag"):""),10.5,color:Ui.Secondary(app.Dark)),Ui.Row(Ui.Text(app,I18n.F("analysis.tokensCount",("tokens",rank.Tokens.Total.ToString("N0",System.Globalization.CultureInfo.InvariantCulture))),10.5,color:Ui.Secondary(app.Dark)),Ui.Text(app,I18n.F("analysis.cachedShare",("percent",UsageSummary.Share(rank.Tokens.Cached,rank.Tokens.Total).ToString("F0",System.Globalization.CultureInfo.InvariantCulture))),10.5,color:Ui.Secondary(app.Dark))),Ui.Bar(app,UsageSummary.Share(rank.Tokens.Total,total),colors[Math.Min(3,index)])}};
            var row=new Button{Content=card,Padding=new Thickness(10),Margin=new Thickness(0),HorizontalContentAlignment=HorizontalAlignment.Stretch,Background=Ui.Brush(app.Dark?"#232427":"#FFFFFF"),CornerRadius=new CornerRadius(8),BorderThickness=new Thickness(0)};
            Avalonia.Automation.AutomationProperties.SetName(row,I18n.F("analysis.rankSpoken",("title",rank.Title),("percent",UsageSummary.Percentage(rank.Tokens.Total,total))));Avalonia.Automation.AutomationProperties.SetAutomationId(row,"usage-rank-"+rank.Id);row.HorizontalAlignment=HorizontalAlignment.Stretch;var id=rank.Id;row.Click+=(_,_)=>{detail=detail==id?null:id;Refresh();};ToolTip.SetTip(row,rank.Title+"\n"+(rank.Instruction?.DisplayText??I18n.T("analysis.rankTipFallback")));items.Children.Add(row);
        }
        if(ranks.Count==0){items.Margin=new Thickness(20,0,8,8);items.Children.Add(Ui.Text(app,m.IndexedAt is null?I18n.T("panel.tokens.indexing"):m.Usage.Files==0?I18n.T("panel.tokens.noFiles"):project is not null?NothingThen:I18n.T("analysis.empty.noRecent"),13));}var scroller=new ScrollViewer{Content=items};RankScroll=scroller;scroller.AttachedToVisualTree+=(_,_)=>Avalonia.Threading.Dispatcher.UIThread.Post(()=>scroller.Offset=previousOffset,Avalonia.Threading.DispatcherPriority.Loaded);Grid.SetRow(scroller,2);right.Children.Add(scroller);
        if(detail is not null&&ranks.Any(x=>x.Id==detail)){var r=ranks.First(x=>x.Id==detail);var close=Ui.Button(app,I18n.T("common.close"),CloseDetail);close.Margin=new Thickness(0,0,-5,0);Avalonia.Automation.AutomationProperties.SetAutomationId(close,"usage-detail-close");var block=new StackPanel{Spacing=7,Children={Ui.Row(Ui.Text(app,conversations?I18n.T("analysis.detail.conversation"):I18n.T("analysis.detail.prompt"),10.5,true),close),Ui.Text(app,I18n.F("analysis.detail.tokens",("input",r.Tokens.Input.ToString("N0",System.Globalization.CultureInfo.InvariantCulture)),("output",r.Tokens.Output.ToString("N0",System.Globalization.CultureInfo.InvariantCulture)),("cached",r.Tokens.Cached.ToString("N0",System.Globalization.CultureInfo.InvariantCulture))),10,color:Ui.Secondary(app.Dark)),new ScrollViewer{Height=78,Content=new SelectableTextBlock{Text=r.Instruction is {} instruction?instruction.DisplayText+(instruction.Truncated?I18n.T("analysis.detail.truncated"):""):(conversations?I18n.T("analysis.detail.switchToTask"):I18n.T("analysis.detail.noPrompt")),TextWrapping=TextWrapping.Wrap,FontSize=11*m.Prefs.FontScale,Foreground=Ui.Brush(Ui.Ink(app.Dark))}}}};var detailCard=new Border{Padding=new Thickness(20,8),Height=142,Child=block};Grid.SetRow(detailCard,3);right.Children.Add(detailCard);}
        var footer=new StackPanel{Spacing=6,Margin=new Thickness(22,8),Children={Ui.Row(Ui.Text(app,m.IndexedAt is {} date?I18n.F("analysis.footer.updatedAt",("time",date.ToLocalTime().ToString("HH:mm:ss",System.Globalization.CultureInfo.InvariantCulture))):I18n.T("analysis.footer.indexing"),10.5,color:Ui.Secondary(app.Dark)),Ui.Text(app,m.Usage.Active>0?I18n.Plural("analysis.footer.activeTasks",m.Usage.Active,("n",m.Usage.Active)):I18n.T("analysis.footer.autoCount"),10.5,color:Ui.Secondary(app.Dark))),Ui.Text(app,I18n.T("analysis.footer.codexNote"),10.5,color:Ui.Secondary(app.Dark))}};
        if(selected.Any(x=>x.Partial)||m.Usage.Unreadable>0||m.Usage.Skipped>0)footer.Children.Add(Ui.Text(app,I18n.T("analysis.footer.codexPartial"),10.5,color:Ui.Secondary(app.Dark)));footer.MinHeight=60;Grid.SetRow(footer,2);root.Children.Add(footer);Content=root;
    }
    // Projects on the left as for Codex; on the right the days, newest first, because Claude Code writes down no tasks.
    void Claude(Grid root,Vector offset,ClaudeUsageState usage){
        var m=app.Controller;var now=DateTimeOffset.Now;var secondary=Ui.Secondary(app.Dark);var gap=m.ClaudeUsageGap(usage,days,now);
        var recent=ClaudeUsageSummary.Filter(usage.Result?.Rows??[],days,now).ToList();var all=ClaudeUsageSummary.Sum(recent).Total;
        bool Same(string a)=>project is null||a.Equals(project,StringComparison.OrdinalIgnoreCase);
        var selected=recent.Where(x=>Same(x.Project)).ToList();var total=ClaudeUsageSummary.Sum(selected);
        if(project is not null&&total.Total==0&&m.Claude.Enabled&&usage.Result is {Messages:>0})gap=NothingThen;
        static string Replies(IEnumerable<ClaudeProjectDay> rows){var cnt=rows.Sum(x=>x.Messages);return I18n.Plural("analysis.replies",cnt,("n",cnt.ToString("N0",System.Globalization.CultureInfo.InvariantCulture)));}
        var split=new Grid{ColumnDefinitions=new ColumnDefinitions("200,*")};Grid.SetRow(split,1);root.Children.Add(split);
        var projects=new StackPanel{Spacing=8,Margin=new Thickness(12,10)};projects.Children.Add(Ui.Text(app,I18n.T("analysis.projectsHeading"),11,true,color:secondary));
        projects.Children.Add(ProjectButton(I18n.T("analysis.allProjects"),null,all>0?all:null,null,I18n.T("analysis.claudeByCwd")));
        var parts=ClaudeUsageSummary.Projects(recent);
        if(project is not null&&!parts.Any(x=>Same(x.Id)))projects.Children.Add(ProjectButton(UsageSummary.ProjectName(project),project,null,null,NothingThen));
        foreach(var part in parts)projects.Children.Add(ProjectButton(part.Title,part.Id,part.Total,UsageSummary.Percentage(part.Total,all),Replies(recent.Where(x=>x.Project.Equals(part.Id,StringComparison.OrdinalIgnoreCase)))));
        split.Children.Add(new ScrollViewer{Content=projects,Background=Ui.Brush(app.Dark?"#242528":"#EEEEF0")});
        var right=new Grid{RowDefinitions=new RowDefinitions("76,22,*")};Grid.SetColumn(right,1);split.Children.Add(right);
        var summary=Ui.Column(Ui.Text(app,project is null?I18n.T("analysis.allProjects"):parts.FirstOrDefault(x=>Same(x.Id))?.Title??UsageSummary.ProjectName(project),17,true),Ui.Text(app,gap is not null?"":I18n.F("analysis.claudeSummary",("tokens",total.Total.ToString("N0",System.Globalization.CultureInfo.InvariantCulture)),("replies",Replies(selected)),("percent",total.CachedShare.ToString("F0",System.Globalization.CultureInfo.InvariantCulture))),11,color:secondary));summary.Margin=new Thickness(20,12);right.Children.Add(summary);
        var items=new StackPanel{Spacing=8,Margin=new Thickness(8,0,8,8)};
        if(gap is not null){
            items.Children.Add(Ui.Text(app,gap,13));
            if(!m.Claude.Enabled){var open=Ui.Outlined(app,I18n.T("panel.empty.openSettings"),"usage-settings",()=>app.ShowSettings(group:"Claude"));open.HorizontalAlignment=HorizontalAlignment.Left;items.Children.Add(open);}
            items.Margin=new Thickness(20,0,8,8);
        }else{
            var order=Ui.Row(Ui.Text(app,I18n.T("analysis.sortByDate"),10,color:secondary),Ui.Text(app,project is null?I18n.T("analysis.shareOfAll"):I18n.T("analysis.shareOfProject"),10,color:secondary));order.Margin=new Thickness(20,0,20,4);Grid.SetRow(order,1);right.Children.Add(order);
            var color=Palette.Colors(m.Prefs,app.Dark)[0];
            foreach(var day in selected.GroupBy(x=>x.Day).OrderByDescending(g=>g.Key)){
                var sum=ClaudeUsageSummary.Sum(day);var date=Date(day.Key,DateOnly.FromDateTime(now.LocalDateTime));var percent=UsageSummary.Percentage(sum.Total,total.Total);var cached=I18n.F("analysis.cachedShare",("percent",sum.CachedShare.ToString("F0",System.Globalization.CultureInfo.InvariantCulture)));var replies=Replies(day);var tokensText=sum.Total.ToString("N0",System.Globalization.CultureInfo.InvariantCulture);
                var card=new StackPanel{Spacing=7,Children={Ui.Row(Ui.Text(app,date,13,true),Ui.Text(app,percent,16,true)),
                    Ui.Row(Ui.Text(app,I18n.F("analysis.tokensCount",("tokens",tokensText))+" · "+replies,10.5,color:secondary),Ui.Text(app,cached,10.5,color:secondary)),Ui.Bar(app,UsageSummary.Share(sum.Total,total.Total),color)}};
                items.Children.Add(new Border{Padding=new Thickness(10),CornerRadius=new CornerRadius(8),Background=Ui.Brush(app.Dark?"#232427":"#FFFFFF"),Child=new Spoken(I18n.F("analysis.claudeDaySpoken",("date",date),("percent",percent),("tokens",tokensText),("replies",replies),("cached",cached)),card)});
            }
        }
        // The days are nothing to press, so the list itself takes the keyboard for scrolling.
        var scroller=new ScrollViewer{Content=items,Focusable=true,IsTabStop=true};Avalonia.Automation.AutomationProperties.SetName(scroller,I18n.T("analysis.claudeDaysListName"));Avalonia.Automation.AutomationProperties.SetAutomationId(scroller,"usage-days");RankScroll=scroller;
        scroller.AttachedToVisualTree+=(_,_)=>Avalonia.Threading.Dispatcher.UIThread.Post(()=>scroller.Offset=offset,Avalonia.Threading.DispatcherPriority.Loaded);Grid.SetRow(scroller,2);right.Children.Add(scroller);
        var footer=new StackPanel{Spacing=6,Margin=new Thickness(22,8),Children={
            Ui.Row(Ui.Text(app,usage.IndexedAt is {} at?I18n.F("analysis.footer.updatedAt",("time",at.ToLocalTime().ToString("HH:mm:ss",System.Globalization.CultureInfo.InvariantCulture))):"",10.5,color:secondary),Ui.Text(app,I18n.T("analysis.footer.claudeExcludes"),10.5,color:secondary)),
            Ui.Text(app,I18n.T("analysis.footer.claudeNote"),10.5,color:secondary)}};
        if(usage.Incomplete)footer.Children.Add(Ui.Text(app,I18n.T("analysis.footer.claudePartial"),10.5,color:secondary));footer.MinHeight=60;Grid.SetRow(footer,2);root.Children.Add(footer);
    }
    internal static string Date(DateOnly day,DateOnly today)=>I18n.FormatDayHeading(day,today);
    Button ProjectButton(string name,string? id,long? tokens,string? share,string about){var tokensStr=tokens is null?null:I18n.F("analysis.tokensCount",("tokens",tokens.Value.ToString("N0",System.Globalization.CultureInfo.InvariantCulture)));var c=Ui.Column(Ui.Row(Ui.Text(app,name,12,true),Ui.Text(app,share??"",10.5)),Ui.Text(app,about,10.5,color:Ui.Secondary(app.Dark)),Ui.Text(app,tokensStr??"",10.5,color:Ui.Secondary(app.Dark)));if(tokens is null)c.Children.RemoveAt(2);c.Spacing=6;var b=new Button{Content=c,HorizontalAlignment=HorizontalAlignment.Stretch,Padding=new Thickness(4,10),HorizontalContentAlignment=HorizontalAlignment.Stretch,Background=(id is null?project is null:id.Equals(project,tool==QuotaToolId.Claude?StringComparison.OrdinalIgnoreCase:StringComparison.Ordinal))?Ui.Brush(app.Dark?"#3B3D42":"#D9DBDF"):Brushes.Transparent,BorderThickness=new Thickness(0)};b.Click+=(_,_)=>{project=id;resetScroll=true;detail=null;Refresh();};if(id is not null)ToolTip.SetTip(b,name+"\n"+id);Avalonia.Automation.AutomationProperties.SetName(b,string.Join(I18n.T("analysis.projectSpokenSep"),new[]{name,share,about,tokensStr}.Where(x=>x is not null)));Avalonia.Automation.AutomationProperties.SetAutomationId(b,"usage-project-"+id);return b;}
}
