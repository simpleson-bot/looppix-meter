using Avalonia;
using Avalonia.Automation;
using Avalonia.Controls;
using Avalonia.Input;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Threading;
using Avalonia.VisualTree;
using LooppixMeter.Core;
using System.Globalization;
namespace LooppixMeter.Desktop;
// Network purity lives inside the same 340-point panel. Nothing here sends a request except the check button.
sealed partial class MeterWindow {
    bool purityPage,showAddress;
    // The full address is shown only for the result whose eye was pressed, never for the next one.
    PurityResult? addressOwner;
    DispatcherTimer? countdown;
    Button? purityCheckButton;
    ScrollViewer? page;
    // The texts of a running check, updated in place: no rebuild, so focus and scroll position are never touched.
    (TextBlock Headline,TextBlock Count,Spoken Title,(Spoken Row,TextBlock Delay,TextBlock Place)[] Rows)? progressView;
    internal bool PurityOpen=>purityPage;
    internal bool AddressVisible=>showAddress;
    internal bool CountdownActive=>countdown?.IsEnabled==true;
    internal void OpenPurity(){purityPage=true;showAddress=false;page=null;Refresh();if(IsVisible){PositionAtTray();FocusById("purity-check");}}
    internal void ClosePurity(){LeaveRenaming();purityPage=false;showAddress=false;purityCheckButton=null;countdown?.Stop();countdown=null;Refresh();if(IsVisible){PositionAtTray();FocusById("purity-open");}}
    // Back from settings: the keyboard returns to the button that led there.
    internal void FocusSettingsEntry()=>FocusById(!purityPage?"settings-open":this.GetVisualDescendants().OfType<Button>().Any(b=>KeyOf(b)=="purity-settings")?"purity-settings":"purity-check");
    internal void ToggleAddress(){showAddress=!showAddress;addressOwner=M.Purity.Result;Refresh();}
    // The cards below the button hold nothing to tab to, so a small screen needs the keys.
    bool ScrollByKey(Key key){
        if(page is null)return false;
        var step=page.Viewport.Height*.85;var y=page.Offset.Y;
        double? to=key switch{Key.Down=>y+40,Key.Up=>y-40,Key.PageDown=>y+step,Key.PageUp=>y-step,Key.Home=>0,Key.End=>double.MaxValue,_=>null};
        if(to is null)return false;
        page.Offset=new Vector(0,Math.Clamp(to.Value,0,Math.Max(0,page.Extent.Height-page.Viewport.Height)));return true;
    }

    void PurityProgressed()=>Dispatcher.UIThread.Post(ShowProgress);
    // Reads the present state instead of what was posted, so a late call cannot bring back old progress.
    void ShowProgress(){
        if(!purityPage||progressView is not {} view||M.Purity.Progress is not {} steps)return;
        // Only the headline is a live region. It changes once, so a screen reader is not interrupted by every site.
        var title=PurityText.CheckingTitle(steps);if(view.Headline.Text!=title)view.Headline.Text=title;
        var done=steps.Count(s=>s.State!=PurityStepState.Waiting);view.Count.Text=$"{done} / {steps.Count} 已完成";view.Title.Words=$"6 个 AI 网站，已完成 {done} 个";
        for(var i=0;i<steps.Count;i++){
            var step=steps[i];var (row,delay,place)=view.Rows[i];row.Words=PurityText.StepSpoken(step);
            delay.Text=step.State switch{PurityStepState.Waiting=>"",PurityStepState.Silent=>"—",_=>step.LatencyMs+" ms"};
            place.Text=PurityText.StepValue(step);place.Foreground=Ui.Brush(step.State switch{PurityStepState.Waiting=>Ui.Secondary(app.Dark),PurityStepState.Silent=>GradeColor(PurityGrade.B,app.Dark),_=>Ui.Ink(app.Dark)});
        }
        // A very long country name can add a line; keep the panel on the tray then.
        if(IsVisible){var before=Bounds.Height;UpdateLayout();if(Math.Abs(Bounds.Height-before)>.5)PositionAtTray();}
    }
    Control Progress(TextBlock headline,IReadOnlyList<PurityStep> steps){
        var rows=new StackPanel{Spacing=7};Grid.SetIsSharedSizeScope(rows,true);
        var count=Ui.Text(app,"",11,color:Ui.Secondary(app.Dark));count.HorizontalAlignment=HorizontalAlignment.Right;AutomationProperties.SetAutomationId(count,"purity-progress");
        var title=new Spoken("",Pair(Ui.Text(app,"6 个 AI 网站",11,true),count));rows.Children.Add(title);
        var views=steps.Select(s=>SiteRow(s.Name,"","",Ui.Ink(app.Dark))).ToArray();foreach(var view in views)rows.Children.Add(view.Row);
        progressView=(headline,count,title,views);ShowProgress();return Ui.Card(app,rows);
    }
    (Spoken Row,TextBlock Delay,TextBlock Place) SiteRow(string name,string delayText,string placeText,string color){
        var row=new Grid{ColumnDefinitions=[new(GridLength.Star),new(GridLength.Auto){SharedSizeGroup="ms"},new(new GridLength(10)),new(GridLength.Auto){SharedSizeGroup="place"}]};
        var label=Ui.Text(app,name,11);label.VerticalAlignment=VerticalAlignment.Top;row.Children.Add(label);
        var delay=Ui.Text(app,delayText,11,color:Ui.Secondary(app.Dark));delay.VerticalAlignment=VerticalAlignment.Top;delay.HorizontalAlignment=HorizontalAlignment.Right;Grid.SetColumn(delay,1);row.Children.Add(delay);
        // A few country names are very long; they wrap instead of pushing the site name out.
        var place=Ui.Wrapped(app,placeText,11,color);place.MaxWidth=80*M.Prefs.FontScale;place.FontWeight=FontWeight.SemiBold;place.TextAlignment=TextAlignment.Right;place.HorizontalAlignment=HorizontalAlignment.Right;Grid.SetColumn(place,3);row.Children.Add(place);
        return (new Spoken("",row),delay,place);
    }

    Control PurityHeader()=>Ui.BackHeader(app,"网络纯净度",Ui.IconButton(app,Icons.Back,"purity-back","返回额度页（Esc）",ClosePurity),16);

    Control PurityBody(){
        var purity=M.Purity;var state=purity.State;var result=purity.Result;var previous=purity.ResultIsPrevious;var current=result is not null&&!previous;
        if(!ReferenceEquals(addressOwner,result))showAddress=false;
        var ink=Ui.Ink(app.Dark);var secondary=Ui.Secondary(app.Dark);var body=new StackPanel{Spacing=8,Margin=new Thickness(22,2,22,16)};
        // A Ready state restored after a network change or wake still describes the old route, so it needs its own headline.
        var stale=state==PurityState.Ready&&previous;TextBlock? headline=null;progressView=null;
        if(current&&result!.Score is {} score)body.Children.Add(Verdict(result,score));
        else{
            headline=Ui.Text(app,stale?"需要重新检测":purity.StatusTitle,20,true);AutomationProperties.SetLiveSetting(headline,AutomationLiveSetting.Polite);body.Children.Add(headline);
        }
        var explain=Ui.Wrapped(app,stale?"下面是上次结果，网络可能已经变化。":purity.StatusDetail,12,current?ink:secondary);if(current)explain.FontWeight=FontWeight.SemiBold;
        body.Children.Add(current&&state==PurityState.Ready?new Spoken(PurityText.ResultSpoken(result!),explain):explain);

        var actions=new StackPanel{Spacing=8,Margin=new Thickness(0,4,0,0)};
        void Recheck(){showAddress=false;_ =M.CheckPurityAsync();}
        var needsKey=state is PurityState.NeedsKey or PurityState.InvalidKey or PurityState.QuotaExhausted or PurityState.KeyUnreadable;
        if(needsKey)actions.Children.Add(Ui.FilledAction(app,"去设置填写密钥","purity-settings",()=>app.ShowSettings(focusKey:true,fromPanel:true)));
        var check=needsKey?Ui.ActionButton(app,"检测","purity-check",Recheck,primary:false):Ui.FilledAction(app,"检测","purity-check",Recheck);
        actions.Children.Add(check);body.Children.Add(actions);
        purityCheckButton=check;
        UpdateCheckButton(check);

        // While a check runs only its own progress is shown; an older result comes back if the check is stopped.
        if(state==PurityState.Checking){if(purity.Progress is {} steps&&headline is not null)body.Children.Add(Progress(headline,steps));Compare();return body;}
        // The comparison comes last, only the disclaimer is below it, in every state.
        void Compare(){if(Comparison() is {} compared)body.Children.Add(compared);}
        if(result is null){Compare();return body;}
        if(previous){var heading=Ui.Row(Ui.Text(app,"上次结果",12,true),Ui.Text(app,When(result.CheckedAt),10.5,color:secondary));heading.Margin=new Thickness(0,6,0,0);body.Children.Add(heading);}
        // Without any exit there is nothing to say about the line.
        if(previous||result.ExitCount>0)body.Children.Add(Ui.Card(app,Facts(result,previous)));
        if(result.Sites.Count>0)body.Children.Add(Ui.Card(app,Sites(result,previous)));
        var fine=result.Provider is {} provider?"运营商 "+provider:"";
        if(!previous)fine=(fine==""?"":fine+" · ")+"检测于 "+When(result.CheckedAt);
        if(fine!="")body.Children.Add(Ui.Wrapped(app,fine,10,secondary));
        Compare();
        body.Children.Add(Ui.Wrapped(app,"结果仅供参考，不代表 AI 平台的判断。城市只供参考，不影响打分。检测会访问上面 6 个 AI 相关网站，并把出口地址发给 proxycheck.io 查询。",10,secondary));
        return body;
    }

    // Grade on the left, number on the right, both on one baseline, with the six steps below.
    Control Verdict(PurityResult result,int score){
        var secondary=Ui.Secondary(app.Dark);var color=GradeColor(result.Grade,app.Dark);var title=PurityText.GradeTitle(result.Grade);
        var grade=Ui.Text(app,title,44,true,color);grade.FontWeight=FontWeight.Bold;AutomationProperties.SetAutomationId(grade,"purity-grade");
        var number=Ui.Text(app,score.ToString(),30,true,color);number.HorizontalAlignment=HorizontalAlignment.Right;AutomationProperties.SetAutomationId(number,"purity-score");
        double Below(TextBlock t){t.Measure(Size.Infinity);return t.DesiredSize.Height-t.TextLayout.Baseline;}
        var gap=Below(grade)-Below(number);grade.VerticalAlignment=number.VerticalAlignment=VerticalAlignment.Bottom;number.Margin=new Thickness(0,0,0,gap);
        var note=Ui.Text(app,$"满分 {PurityEvaluator.FullScore}，越高越干净",10,color:secondary);note.HorizontalAlignment=HorizontalAlignment.Right;
        var top=new Grid{ColumnDefinitions=new ColumnDefinitions("*,Auto"),RowDefinitions=new RowDefinitions("Auto,Auto"),Margin=new Thickness(0,-6,0,0)};
        void Put(Control c,int row,int column){Grid.SetRow(c,row);Grid.SetColumn(c,column);top.Children.Add(c);}
        Put(grade,0,0);Put(number,0,1);Put(Ui.Text(app,"纯净等级",10,color:secondary),1,0);Put(note,1,1);
        var steps=new Grid{ColumnDefinitions=new ColumnDefinitions("*,3,*,3,*,3,*,3,*,3,*"),Margin=new Thickness(0,10,0,0)};AutomationProperties.SetAutomationId(steps,"purity-steps");
        for(var i=0;i<GradeSteps.Length;i++){
            var step=GradeSteps[i];var on=step==result.Grade;
            var bar=new Border{Height=5,CornerRadius=new CornerRadius(2.5),Background=Ui.Brush(GradeColor(step,app.Dark)),Opacity=on?1:.28,Margin=new Thickness(0,0,0,3)};
            var label=Ui.Text(app,PurityText.GradeTitle(step),10,on,on?Ui.Ink(app.Dark):secondary);if(on)label.FontWeight=FontWeight.Bold;label.HorizontalAlignment=HorizontalAlignment.Center;
            var cell=Ui.Column(bar,label);Grid.SetColumn(cell,i*2);steps.Children.Add(cell);
        }
        var spoken=new Spoken($"纯净等级 {title}。{PurityText.ScoreSpoken(score)}",Ui.Column(top,steps));AutomationProperties.SetLiveSetting(spoken,AutomationLiveSetting.Polite);return spoken;
    }

    internal static readonly PurityGrade[] GradeSteps=[PurityGrade.F,PurityGrade.D,PurityGrade.C,PurityGrade.B,PurityGrade.A,PurityGrade.APlus];
    // Fixed colours: the user's own quota colours never change what a grade looks like.
    internal static string GradeColor(PurityGrade grade,bool dark)=>grade switch {
        PurityGrade.APlus=>dark?"#2FA56F":"#137A4B",
        PurityGrade.A=>dark?"#7CB84A":"#4B7F1F",
        PurityGrade.B=>dark?"#D3B62A":"#7D6700",
        PurityGrade.C=>dark?"#F59A23":"#A35A00",
        PurityGrade.D=>dark?"#FF7A33":"#C24A00",
        PurityGrade.F=>dark?"#FF6B70":"#C9303A",
        _=>Ui.Secondary(dark)
    };
    static string When(DateTimeOffset time)=>time.ToLocalTime().ToString("M月d日 HH:mm");

    // Old values stay grey, so they never look like a fresh judgement.
    Control Facts(PurityResult r,bool previous){
        var rows=new StackPanel{Spacing=7};
        string? Mark(bool bad,PurityGrade grade)=>previous?Ui.Secondary(app.Dark):bad?GradeColor(grade,app.Dark):null;
        void Add(string label,string value,bool bad=false,PurityGrade grade=PurityGrade.C)=>rows.Children.Add(new Spoken(label+"，"+value,Fact(label,value,Mark(bad,grade))));
        if(previous){Add("参考等级",PurityText.GradeTitle(r.Grade));if(r.Score is {} score)Add("纯净度",score.ToString());Add("当时情况",PurityText.ResultDetail(r));}
        if(r.ExitCount==0)return rows;
        Add("线路类型",PurityText.Line(r),r.ExitCount>1||r.Datacenter,r.ExitCount>1?PurityGrade.B:PurityGrade.C);
        rows.Children.Add(new Spoken("出口地区，"+PurityText.Region(r),RegionFact(r,Mark(r.Supported==false,PurityGrade.F))));
        Add("VPN / 代理",PurityText.VpnProxy(r),r.VpnOrProxy==true);
        Add("Tor / 滥用记录",PurityText.TorAbuse(r),r.Tor==true||r.Compromised==true,PurityGrade.F);
        // Only when there is one: a missing record says nothing.
        if(r.Attacked)Add("攻击记录","最近有",true,PurityGrade.B);
        Add("WARP",PurityText.WarpState(r),r.Warp==true,PurityGrade.B);
        if(r.Ip is null)Add("出口地址",PurityText.NotFound);else rows.Children.Add(AddressRow(r,Mark(false,default)));
        return rows;
    }
    Control Sites(PurityResult r,bool previous){
        var secondary=Ui.Secondary(app.Dark);var rows=new StackPanel{Spacing=7};Grid.SetIsSharedSizeScope(rows,true);
        string Tone(PurityGrade grade)=>previous?secondary:GradeColor(grade,app.Dark);
        var summary=PurityText.SiteSummary(r);
        var title=Ui.Text(app,previous?"6 个 AI 网站 · 上次":"6 个 AI 网站",11,true);
        var total=Ui.Wrapped(app,summary,11,Tone(r.AllSitesConsistent?PurityGrade.APlus:r.ExitCount==0?PurityGrade.F:PurityGrade.B));total.FontWeight=FontWeight.SemiBold;total.TextAlignment=TextAlignment.Right;AutomationProperties.SetAutomationId(total,"purity-summary");
        rows.Children.Add(new Spoken(title.Text+"，"+summary,Pair(title,total)));
        foreach(var site in r.Sites){
            var color=site.Status switch{PuritySiteStatus.UnsupportedRegion=>Tone(PurityGrade.F),PuritySiteStatus.DifferentExit or PuritySiteStatus.Silent=>Tone(PurityGrade.B),_=>previous?secondary:Ui.Ink(app.Dark)};
            var row=SiteRow(site.Name,site.LatencyMs is {} ms?ms+" ms":"—",PurityText.SiteValue(site),color).Row;row.Words=(previous?"上次，":"")+PurityText.SiteSpoken(site);rows.Children.Add(row);
        }
        return rows;
    }

    Grid Fact(string label,string value,string? color){
        var name=Ui.Text(app,label,11,color:Ui.Secondary(app.Dark));name.VerticalAlignment=VerticalAlignment.Top;
        var text=Ui.Wrapped(app,value,11,color??Ui.Ink(app.Dark));text.FontWeight=FontWeight.SemiBold;text.TextAlignment=TextAlignment.Right;
        return Pair(name,text);
    }
    // The country and whether it is supported always stay readable. Only a very long place is shortened, to two lines;
    // the tooltip and the screen reader keep the whole name.
    Control RegionFact(PurityResult r,string? color){
        var full=PurityText.Region(r);var pair=Fact("出口地区",full,color);var text=(TextBlock)pair.Children[1];AutomationProperties.SetAutomationId(text,"purity-region");
        if(PurityText.Place(r) is not {} place)return pair;
        // Page margins, card padding, the gap in Pair and a little slack.
        pair.Children[0].Measure(Size.Infinity);var room=new Size(Width-44-20-14-4-pair.Children[0].DesiredSize.Width,double.PositiveInfinity);
        bool Fits(){text.Measure(room);return text.TextLayout.TextLines.Count<=2;}
        var ends=StringInfo.ParseCombiningCharacters(place);
        for(var n=ends.Length-1;n>0&&!Fits();n--)text.Text=PurityText.Region(r,place[..ends[n]].TrimEnd(' ','…')+"…");
        if(text.Text!=full){text.Background=Brushes.Transparent;ToolTip.SetTip(text,full);}
        return pair;
    }
    Control AddressRow(PurityResult result,string? color){
        var name=Ui.Text(app,"出口地址",11,color:Ui.Secondary(app.Dark));
        var text=Ui.Wrapped(app,showAddress?result.Ip!:result.MaskedIp.Replace("*","•••"),11,color??Ui.Ink(app.Dark));text.MaxWidth=165;text.FontWeight=FontWeight.SemiBold;
        var eye=Ui.IconButton(app,showAddress?Icons.EyeOff:Icons.Eye,"purity-eye",showAddress?"隐藏完整地址":"显示完整地址",ToggleAddress);eye.Height=20;eye.VerticalAlignment=VerticalAlignment.Center;eye.Width=26;eye.Padding=new Thickness(0);eye.Margin=new Thickness(0,-2,-5,-2);
        var spoken=new Spoken(showAddress?result.Ip!:"已隐藏，开头是 "+result.MaskedIp.Replace("*","").TrimEnd('.',':'),text);
        var right=new StackPanel{Orientation=Orientation.Horizontal,Spacing=4,HorizontalAlignment=HorizontalAlignment.Right,Children={spoken,eye}};
        return Pair(name,right);
    }
    static Grid Pair(Control name,Control value){var g=new Grid{ColumnDefinitions=new ColumnDefinitions("Auto,14,*")};g.Children.Add(name);Grid.SetColumn(value,2);g.Children.Add(value);return g;}

    // Only the label changes each second, so keyboard focus and scroll position stay put.
    void UpdateCheckButton(Button button){
        var purity=M.Purity;var wait=(int)Math.Ceiling(purity.RetryAfter.TotalSeconds);
        var text=purity.Busy?"检测中…":wait>0?wait+" 秒后可再次检测":purity.State==PurityState.Idle?"检测":"重新检测";
        button.IsEnabled=!purity.Busy&&wait<=0;AutomationProperties.SetName(button,text);if(button.Content is TextBlock label)label.Text=text;
        countdown?.Stop();countdown=null;if(purity.Busy||wait<=0||!IsVisible)return;
        countdown=new DispatcherTimer{Interval=TimeSpan.FromSeconds(1)};countdown.Tick+=(_,_)=>{UpdateCheckButton(button);if(button.IsEnabled&&FocusManager?.GetFocusedElement() is not Button)RestoreFocus();};countdown.Start();
    }
}
