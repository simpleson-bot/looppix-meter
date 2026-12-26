using Avalonia;
using Avalonia.Automation;
using Avalonia.Controls;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Threading;
using LooppixMeter.Core;
namespace LooppixMeter.Desktop;
// Network purity lives inside the same 340-point panel. Nothing here sends a request except the check button.
sealed partial class MeterWindow {
    bool purityPage,showAddress,purityDetails;
    DispatcherTimer? countdown;
    Button? purityCheckButton;
    internal bool PurityOpen=>purityPage;
    internal bool AddressVisible=>showAddress;
    internal bool PurityDetails=>purityDetails;
    internal bool CountdownActive=>countdown?.IsEnabled==true;
    internal void OpenPurity(){purityPage=true;showAddress=purityDetails=false;Refresh();if(IsVisible){PositionAtTray();FocusById("purity-check");}}
    internal void ClosePurity(){purityPage=false;showAddress=purityDetails=false;purityCheckButton=null;countdown?.Stop();countdown=null;Refresh();if(IsVisible){PositionAtTray();FocusById("purity-open");}}
    // Closing the details also masks the address, so opening them again never shows it by surprise.
    internal void TogglePurityDetails(){purityDetails=!purityDetails;showAddress=false;Refresh();if(IsVisible)PositionAtTray();}
    internal void ToggleAddress(){showAddress=!showAddress;Refresh();}

    Control PurityHeader(){
        var back=Ui.IconButton(app,Icons.Back,"purity-back","返回额度页（Esc）",ClosePurity);
        var title=Ui.Text(app,"网络纯净度",14,true);
        var left=new StackPanel{Orientation=Orientation.Horizontal,Spacing=6,Children={back,title}};
        var header=new Border{Height=48,Margin=new Thickness(16,0,22,0),Child=left};left.VerticalAlignment=VerticalAlignment.Center;return header;
    }

    Control PurityBody(){
        var purity=M.Purity;var state=purity.State;var result=purity.Result;var previous=purity.ResultIsPrevious;var current=result is not null&&!previous;
        var secondary=Ui.Secondary(app.Dark);var body=new StackPanel{Spacing=10,Margin=new Thickness(22,2,22,14)};
        // A Ready state restored after a network change or wake still describes the old route, so it needs its own headline.
        var title=state==PurityState.Ready&&previous?"需要重新检测":PurityText.Title(state,result?.Grade);
        var detail=state==PurityState.Ready&&previous?"网络有变化，下面是上次结果，可能已不准确。":current?PurityText.ResultDetail(result!):PurityText.Detail(state,result?.Grade);
        var found=current&&PurityText.FoundFlags(result!) is not null;
        var color=current?GradeColor(result!.Grade):Ui.Ink(app.Dark);
        var headline=Ui.Text(app,title,24,true,color);AutomationProperties.SetLiveSetting(headline,AutomationLiveSetting.Polite);
        var hero=new StackPanel{Spacing=current?8:4};
        hero.Children.Add(current?Verdict(headline,result!,color):headline);
        var explain=Ui.Wrapped(app,detail,12,found?Ui.Ink(app.Dark):secondary);if(found)explain.FontWeight=FontWeight.SemiBold;hero.Children.Add(explain);body.Children.Add(hero);

        var actions=new StackPanel{Spacing=8};
        if(state is PurityState.NeedsKey or PurityState.InvalidKey or PurityState.QuotaExhausted or PurityState.KeyUnreadable){var key=Ui.ActionButton(app,"去设置填写密钥","purity-settings",()=>app.ShowSettings(focusKey:true),primary:true);actions.Children.Add(key);}
        var check=Ui.ActionButton(app,"检测","purity-check",()=>_ =M.CheckPurityAsync(),primary:actions.Children.Count==0);actions.Children.Add(check);body.Children.Add(actions);
        purityCheckButton=check;
        UpdateCheckButton(check);

        if(result is not null){
            if(previous){var heading=Ui.Row(Ui.Text(app,"上次结果",11,true),Ui.Text(app,When(result.CheckedAt),10.5,color:secondary));body.Children.Add(heading);}
            var rows=new StackPanel{Spacing=7};
            if(previous){rows.Children.Add(Fact("参考等级",PurityText.GradeTitle(result.Grade)));if(PurityText.FoundFlags(result) is {} marks)rows.Children.Add(Fact("查到标记",marks));}
            rows.Children.Add(Fact("出口地区",PurityText.Place(result)));
            rows.Children.Add(Fact("网络类型",PurityText.NetworkType(result.NetworkType)));
            if(previous)rows.Children.Add(Fact("纯净度",PurityEvaluator.Score(result)?.ToString()??"未知"));
            var toggle=Ui.Disclosure(app,"purity-details",TogglePurityDetails);var toggleText=purityDetails?"收起详情":"查看详情";Ui.SetDisclosure(app,toggle,toggleText,toggleText,purityDetails);toggle.Margin=new Thickness(0,4,0,purityDetails?4:0);rows.Children.Add(toggle);
            if(purityDetails){
            rows.Children.Add(AddressRow(result));
            rows.Children.Add(Fact("运营商",result.Provider??"未知"));
            rows.Children.Add(Fact("识别为 VPN",PurityText.Flag(result.Vpn)));
            rows.Children.Add(Fact("识别为代理",PurityText.Flag(result.Proxy)));
            rows.Children.Add(Fact("识别为 Tor",PurityText.Flag(result.Tor)));
            if(PurityText.OtherFlags(result) is {} other)rows.Children.Add(Fact("其他标记",other));
            rows.Children.Add(Fact("网站风险分",PurityText.Risk(result.Risk)));
            rows.Children.Add(Fact("检测时间",When(result.CheckedAt)));
            }
            body.Children.Add(Ui.Card(app,rows));
        }
        body.Children.Add(Ui.Wrapped(app,"结果仅供参考，不代表 AI 平台的判断；用分流规则时，测到的是访问检测网站的线路。",10,secondary));
        return body;
    }

    // Grade on the left, purity number on the right; see PurityEvaluator.Score for how the two stay in step.
    Control Verdict(TextBlock headline,PurityResult result,string color){
        var secondary=Ui.Secondary(app.Dark);var value=PurityEvaluator.Score(result);
        var grade=new StackPanel{Orientation=Orientation.Horizontal,Spacing=9,VerticalAlignment=VerticalAlignment.Bottom,Children={Ui.Dot(color,10),headline}};
        var left=new Grid{RowDefinitions=new RowDefinitions("*,Auto")};left.Children.Add(grade);var gradeNote=Ui.Text(app,"参考等级",10,color:secondary);Grid.SetRow(gradeNote,1);left.Children.Add(gradeNote);
        Control right;
        if(value is null){right=Ui.Text(app,PurityText.ScoreSpoken(null),12,color:secondary);right.VerticalAlignment=VerticalAlignment.Bottom;var line=new Grid{RowDefinitions=new RowDefinitions("*,Auto")};line.Children.Add(right);var blank=new Border{Height=gradeNote.FontSize*1.35};Grid.SetRow(blank,1);line.Children.Add(blank);right=line;}
        else{
            var number=Ui.Text(app,value.Value.ToString(),30,true,color);number.HorizontalAlignment=HorizontalAlignment.Right;AutomationProperties.SetAutomationId(number,"purity-score");
            var note=Ui.Text(app,"纯净度 · 越高越干净",10,color:secondary);note.HorizontalAlignment=HorizontalAlignment.Right;
            right=new Spoken(PurityText.ScoreSpoken(value),Ui.Column(number,note));
        }
        return Ui.Row(left,right);
    }

    string GradeColor(PurityGrade grade)=>Palette.Readable(grade switch {
        // Always greens, whatever colour the user picked for a sufficient quota.
        PurityGrade.VeryClean=>"#199A61",
        PurityGrade.Clean=>"#5FA02E",
        PurityGrade.Moderate=>Palette.Status(M.Prefs,MeterState.Yellow,app.Dark),
        PurityGrade.Elevated=>"#FF6410",
        PurityGrade.HighRisk=>Palette.Status(M.Prefs,MeterState.Red,app.Dark),
        _=>Ui.Secondary(app.Dark)
    },app.Dark,Ui.Surface(app.Dark));
    static string When(DateTimeOffset time)=>time.ToLocalTime().ToString("M月d日 HH:mm");

    Control Fact(string label,string value){
        var name=Ui.Text(app,label,11,color:Ui.Secondary(app.Dark));name.VerticalAlignment=VerticalAlignment.Top;
        var text=Ui.Wrapped(app,value,11,Ui.Ink(app.Dark));text.FontWeight=FontWeight.SemiBold;text.TextAlignment=TextAlignment.Right;
        return Pair(name,text);
    }
    Control AddressRow(PurityResult result){
        var name=Ui.Text(app,"出口地址",11,color:Ui.Secondary(app.Dark));
        var text=Ui.Text(app,showAddress?result.Ip:result.MaskedIp,11,true);
        var eye=Ui.IconButton(app,showAddress?Icons.EyeOff:Icons.Eye,"purity-eye",showAddress?"隐藏完整地址":"显示完整地址",ToggleAddress);eye.Height=20;eye.VerticalAlignment=VerticalAlignment.Center;eye.Width=26;eye.Padding=new Thickness(0);eye.Margin=new Thickness(0,-2,-5,-2);
        var right=new StackPanel{Orientation=Orientation.Horizontal,Spacing=4,HorizontalAlignment=HorizontalAlignment.Right,Children={text,eye}};
        return Pair(name,right);
    }
    static Grid Pair(Control name,Control value){var g=new Grid{ColumnDefinitions=new ColumnDefinitions("Auto,14,*")};g.Children.Add(name);Grid.SetColumn(value,2);g.Children.Add(value);return g;}

    // Only the label changes each second, so keyboard focus and scroll position stay put.
    void UpdateCheckButton(Button button){
        var purity=M.Purity;var wait=(int)Math.Ceiling(purity.RetryAfter.TotalSeconds);
        var text=purity.Busy?"检测中…":wait>0?wait+" 秒后可再次检测":purity.State==PurityState.Idle?"检测":"重新检测";
        button.IsEnabled=!purity.Busy&&wait<=0;AutomationProperties.SetName(button,text);if(button.Content is TextBlock label)label.Text=text;
        countdown?.Stop();countdown=null;if(purity.Busy||wait<=0||!IsVisible)return;
        countdown=new DispatcherTimer{Interval=TimeSpan.FromSeconds(1)};countdown.Tick+=(_,_)=>{UpdateCheckButton(button);if(button.IsEnabled)RestoreFocus();};countdown.Start();
    }
}
