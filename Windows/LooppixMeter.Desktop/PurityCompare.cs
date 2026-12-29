using Avalonia;
using Avalonia.Automation;
using Avalonia.Controls;
using Avalonia.Input;
using Avalonia.Interactivity;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Threading;
using Avalonia.VisualTree;
using LooppixMeter.Core;
namespace LooppixMeter.Desktop;
// The exits checked since the program started, at the end of the page, folded until asked for. Addresses are never shown here, not even masked.
sealed partial class MeterWindow {
    // While a name is being typed the page is not rebuilt: that would take the text box away together with unfinished
    // Chinese input. The rebuild waits until the name is done, and until a click that ended it has reached its button.
    string? renaming;TextBox? nameBox;bool clicking,waiting;
    internal bool Renaming=>renaming is not null;
    bool Hold(){if(!Renaming&&!clicking)return false;waiting=true;return true;}
    void WatchRenaming(){
        AddHandler(PointerPressedEvent,(_,_)=>clicking=Renaming,RoutingStrategies.Tunnel,true);
        AddHandler(PointerReleasedEvent,(_,_)=>{if(!clicking)return;clicking=false;CatchUp();},RoutingStrategies.Tunnel,true);
        Deactivated+=(_,_)=>LeaveRenaming();
    }
    void CatchUp()=>Dispatcher.UIThread.Post(()=>{if(!waiting||Renaming||clicking)return;Refresh();if(IsVisible)PositionAtTray();});
    // Also for hiding and leaving the page: what was typed counts, as when clicking elsewhere.
    void LeaveRenaming(){clicking=false;if(Renaming)EndRename(true);else if(waiting)CatchUp();}
    // An unknown place without a provider has no auto name in the core; never show even a masked address here.
    internal static string ShownName(PurityComparisonItem item)=>item.CustomName??(item.HasAutoName?item.DefaultName:I18n.T("compare.unknownLine"));
    internal void BeginRename(PurityComparisonItem item){
        if(Renaming)EndRename(true);
        renaming=item.Id;Rebuild();if(nameBox is not {} box)return;
        UpdateLayout();box.BringIntoView();box.Focus();box.SelectAll();
    }
    void EndRename(bool save){
        if(renaming is not {} id||nameBox is not {} box)return;
        var typed=box.Text??"";var ring=box.IsFocused;renaming=null;nameBox=null;waiting=true;
        // Unchanged text stays the automatic name instead of becoming the user's own.
        if(save&&M.PurityComparisons.FirstOrDefault(x=>x.Id==id) is {} item){
            var unchangedAuto=!item.HasCustomName&&(item.HasAutoName?typed==ShownName(item):typed=="");
            if(!unchangedAuto)M.RenamePurityComparison(id,typed);
        }
        // Finished by key: the keyboard goes back to the pencil. Otherwise it is wherever the user went.
        if(ring){focusKey="compare-rename-"+id;focusVisible=true;}
        CatchUp();
    }
    Control? Comparison(){
        var items=M.PurityComparisons;if(renaming is not null&&items.All(x=>x.Id!=renaming)){renaming=null;nameBox=null;}
        if(items.Count==0)return null;
        var secondary=Ui.Secondary(app.Dark);var open=M.CompareOpen;
        var all=new StackPanel{Spacing=6,Margin=new Thickness(0,4,0,2),Children={CompareToggle(items,open)}};AutomationProperties.SetAutomationId(all,"compare");
        // Folded away means not there at all, so Tab cannot get into it.
        if(!open)return all;
        var clear=Ui.Button(app,I18n.T("compare.clear"),()=>{M.ClearPurityComparisons();Refresh();FocusById("purity-check");if(IsVisible)PositionAtTray();},11,I18n.T("compare.clearHelp"));clear.Margin=Out(right:5);AutomationProperties.SetName(clear,I18n.T("compare.clearSpoken"));AutomationProperties.SetAutomationId(clear,"compare-clear");
        var rows=new StackPanel{Spacing=5};
        foreach(var item in items){if(rows.Children.Count>0)rows.Children.Add(new Border{Height=1,Background=Ui.Brush(app.Dark?"#3A3B3E":"#E5E5E7")});rows.Children.Add(CompareRow(item));}
        var card=Ui.Card(app,rows);card.Padding=new Thickness(12,6);
        all.Children.Add(Ui.Row(Ui.Text(app,I18n.T("compare.hint"),10.5,color:secondary),clear));all.Children.Add(card);all.Children.Add(Ui.Wrapped(app,I18n.T("compare.footnote"),10,secondary));
        return all;
    }
    // One line, all of it a button: how many exits there are, the best of them while folded, and which way it goes.
    Button CompareToggle(IReadOnlyList<PurityComparisonItem> items,bool open){
        var secondary=Ui.Secondary(app.Dark);var font=M.Prefs.FontScale;double Wide(Control c){c.Measure(Size.Infinity);return c.DesiredSize.Width;}
        var countText=I18n.Plural("compare.count",items.Count,("n",items.Count));
        var title=Ui.Text(app,I18n.T("compare.title"),12,true);var count=Ui.Text(app,countText,10.5,color:secondary);count.Margin=new Thickness(6,0,0,0);
        var way=new StackPanel{Orientation=Orientation.Horizontal,Spacing=5,Margin=new Thickness(10,0,0,0),Children={Ui.Text(app,I18n.T(open?"compare.hide":"compare.show"),11),Ui.Icon(app,open?Icons.Up:Icons.Down,9)}};
        var line=new Grid{ColumnDefinitions=new ColumnDefinitions("Auto,Auto,*,Auto")};void Put(Control c,int at){Grid.SetColumn(c,at);line.Children.Add(c);}Put(title,0);Put(count,1);Put(way,3);
        var b=Ui.Button(app,"",ToggleCompare);b.Height=36;b.Padding=new Thickness(12,0);b.CornerRadius=new CornerRadius(10);b.Background=Ui.Brush(app.Dark?"#252629":"#FFFFFF");b.HorizontalContentAlignment=HorizontalAlignment.Stretch;b.VerticalContentAlignment=VerticalAlignment.Center;b.Content=line;
        // Between equals, or with nothing scored, there is no best one to name; a single exit simply is the one.
        var best=items.FirstOrDefault(x=>x.IsCleanest)??(items.Count==1&&items[0].Score is not null?items[0]:null);var words="";
        if(best?.Score is {} score){
            var name=ShownName(best);var multi=items.Count>1;var label=multi?I18n.T("compare.bestPrefix"):"";words=I18n.F(multi?"compare.toggleBestWords":"compare.toggleOneWords",("name",name),("score",score));
            if(!open){
                var tag=Ui.Text(app,label+score,10.5,true,GradeColor(best.Grade,app.Dark));var who=Ui.Text(app,name,10.5,color:secondary);who.Margin=new Thickness(0,0,6,0);
                var room=Width-44-24-Wide(title)-Wide(count)-Wide(way)-Wide(tag)-10;var fits=Wide(who)<=room;
                // Fewer than three characters of a name say nothing; then the score stands alone.
                var pair=new StackPanel{Orientation=Orientation.Horizontal,HorizontalAlignment=HorizontalAlignment.Right};if(fits||room>=6+42*font){who.MaxWidth=Math.Max(0,room-6);pair.Children.Add(who);}pair.Children.Add(tag);Put(pair,2);
                ToolTip.SetTip(b,I18n.F(multi?"compare.toggleTipBest":"compare.toggleTipOne",("name",name),("score",score)));
            }
        }
        AutomationProperties.SetName(b,I18n.F(open?"compare.toggleSpokenOpen":"compare.toggleSpokenClosed",("count",countText),("words",words)));AutomationProperties.SetAutomationId(b,"compare-toggle");AutomationProperties.SetHeadingLevel(b,2);return b;
    }
    internal void ToggleCompare(){
        if(Renaming)EndRename(true);
        M.CompareOpen=!M.CompareOpen;Refresh();FocusById("compare-toggle");if(IsVisible)PositionAtTray();
        if(!M.CompareOpen)return;
        // The list opens below the fold: show as much of it as there is room for, its own line at the top at most.
        Dispatcher.UIThread.Post(()=>{
            if(!IsVisible||!M.CompareOpen||page?.Content is not Visual content)return;UpdateLayout();
            if(this.GetVisualDescendants().OfType<Control>().FirstOrDefault(c=>AutomationProperties.GetAutomationId(c)=="compare") is not {} all||all.TranslatePoint(default,content) is not {} top)return;
            var end=top.Y+all.Bounds.Height+8-page.Viewport.Height;
            page.Offset=new Vector(0,Math.Max(0,Math.Min(top.Y-8,Math.Max(page.Offset.Y,end))));
        },DispatcherPriority.Loaded);
    }
    // A line is two rows of text high; its two buttons stand at the right and use that whole height.
    const double ToolWidth=28,ToolHeight=32,ToolsWidth=2*ToolWidth-4;
    Control CompareRow(PurityComparisonItem item){
        var secondary=Ui.Secondary(app.Dark);var name=ShownName(item);var font=M.Prefs.FontScale;var editing=renaming==item.Id;
        var color=GradeColor(item.Grade,app.Dark);var grade=item.Score is null?PurityText.GradeTitle(PurityGrade.Unknown):PurityText.GradeTitle(item.Grade);
        // Line one: name, mark and result. The height is fixed, so that typing a name moves nothing.
        Control heading;
        if(editing){
            nameBox=new TextBox{Text=!item.HasCustomName&&!item.HasAutoName?"":name,PlaceholderText=I18n.T("compare.renamePlaceholder"),MaxLength=64,FontSize=12*font,Height=26,MinHeight=0,Padding=new Thickness(7,0),VerticalContentAlignment=VerticalAlignment.Center,Margin=new Thickness(0,0,8,0),ContextFlyout=null,SelectionForegroundBrush=Brushes.White};
            AutomationProperties.SetName(nameBox,I18n.T("compare.renameSpoken"));AutomationProperties.SetAutomationId(nameBox,"compare-name");
            nameBox.AddHandler(KeyDownEvent,(_,e)=>{if(e.Key is not (Key.Enter or Key.Escape))return;e.Handled=true;EndRename(e.Key==Key.Enter);},RoutingStrategies.Tunnel);
            nameBox.LostFocus+=(box,_)=>{if(ReferenceEquals(box,nameBox))EndRename(true);};
            heading=nameBox;
        }else{
            var label=Full(Ui.Text(app,name,12,true));label.Background=Brushes.Transparent;AutomationProperties.SetAutomationId(label,"compare-title-"+item.Id);
            var line=new Grid{ColumnDefinitions=new ColumnDefinitions("Auto,Auto")};line.Children.Add(label);
            if(item.IsCleanest){
                var tag=new Border{Background=Ui.Brush(app.Dark?"#173C2A":"#DDF1E5"),CornerRadius=new CornerRadius(8),Padding=new Thickness(7,1),Margin=new Thickness(6,0,0,0),VerticalAlignment=VerticalAlignment.Center,Child=Ui.Text(app,I18n.T("compare.bestTag"),10,true,app.Dark?"#5FD69C":"#0F6640")};
                Grid.SetColumn(tag,1);line.Children.Add(tag);
            }
            heading=line;
        }
        var result=item.Score is {} score?Ui.Baseline(26,5,Light(Ui.Text(app,score.ToString(),19)),Ui.Text(app,grade,12,true,color)):new StackPanel{Height=26,Children={Ui.Text(app,grade,11,true,secondary)}};
        if(item.Score is null)((Control)result.Children[0]).Height=26;
        var top=new Grid{ColumnDefinitions=new ColumnDefinitions("*,Auto"),Height=26};top.Children.Add(heading);result.Margin=new Thickness(8,0,0,0);Grid.SetColumn(result,1);top.Children.Add(result);
        if(!editing&&heading is Grid g){
            // The name takes what the mark and the result leave.
            result.Measure(Size.Infinity);var room=Width-44-24-ToolsWidth-result.DesiredSize.Width;if(g.Children.Count>1){g.Children[1].Measure(Size.Infinity);room-=g.Children[1].DesiredSize.Width;}
            ((Control)g.Children[0]).MaxWidth=Math.Max(40,room-2);
        }
        // Line two: place, sites and delay, which wrap between the parts when the text is large.
        var facts=new WrapPanel{ItemSpacing=9,LineSpacing=1};
        void Fact(TextBlock t,string? tip=null){t.Background=Brushes.Transparent;t.MaxWidth=Width-44-24-ToolsWidth;if(tip is not null)ToolTip.SetTip(t,tip);facts.Children.Add(t);}
        var place=item.RegionText??I18n.T("compare.unknownRegion");Fact(Ui.Text(app,place,10.5,color:secondary),place);
        if(item.Supported==false)Fact(Ui.Text(app,I18n.T("purity.siteStatus.unsupported"),10.5,true,GradeColor(PurityGrade.F,app.Dark)));
        var sites=I18n.F("compare.sites",("answered",item.AnsweredSites),("total",item.TotalSites));var sitesHelp=I18n.F("compare.sitesHelp",("total",item.TotalSites),("answered",item.AnsweredSites));Fact(Ui.Text(app,sites,10.5,color:secondary),sitesHelp);
        if(item.MedianLatencyMs is {} ms)Fact(Ui.Text(app,I18n.F("compare.latency",("ms",ms)),10.5,color:secondary),I18n.T("compare.latencyHelp"));
        var words=string.Join(I18n.T("compare.rowSpokenSep"),new[]{name,item.IsCleanest?I18n.T("compare.bestTag"):"",place,item.Supported==false?I18n.T("purity.siteStatus.unsupported"):"",sitesHelp,item.MedianLatencyMs is {} delay?I18n.F("compare.latency",("ms",delay)):"",item.Score is {} n?I18n.F("compare.rowScoreSpoken",("score",n),("grade",grade)):grade}.Where(x=>x!=""));
        Button Tool(string icon,string id,string help,Action action){var b=Ui.IconButton(app,icon,id,help,action);b.Width=ToolWidth;b.Height=ToolHeight;b.Padding=new Thickness(0);AutomationProperties.SetName(b,I18n.F("compare.toolSpoken",("action",help),("name",name)));b.Content=Ui.Icon(app,icon,12,secondary);return b;}
        var tools=new StackPanel{Orientation=Orientation.Horizontal,VerticalAlignment=VerticalAlignment.Center,Margin=new Thickness(3,0,-7,0),Children={
            editing?Tool(Icons.Check,"compare-rename-"+item.Id,I18n.T("compare.btnSave"),()=>{}):Tool(Icons.Pencil,"compare-rename-"+item.Id,I18n.T("compare.btnRename"),()=>BeginRename(item)),Tool(Icons.Cross,"compare-remove-"+item.Id,I18n.T("compare.btnRemove"),()=>RemoveCompared(item.Id))}};
        // While a name is typed the pencil is a tick; leaving the text box for it has already saved the name.
        // Read out as one sentence; the text box and the buttons speak for themselves.
        var row=new Grid{ColumnDefinitions=new ColumnDefinitions("*,Auto")};row.Children.Add(editing?Ui.Column(top,new Spoken(words,facts)):new Spoken(words,Ui.Column(top,facts)));
        Grid.SetColumn(tools,1);row.Children.Add(tools);return row;
    }
    static TextBlock Light(TextBlock t){t.FontWeight=FontWeight.Light;return t;}
    void RemoveCompared(string id){
        var ids=M.PurityComparisons.Select(x=>x.Id).ToList();var at=ids.IndexOf(id);ids.Remove(id);
        // The keyboard moves on to the next line.
        M.RemovePurityComparison(id);Refresh();FocusById(ids.Count==0?"purity-check":"compare-remove-"+ids[Math.Clamp(at,0,ids.Count-1)]);if(IsVisible)PositionAtTray();
    }
}
