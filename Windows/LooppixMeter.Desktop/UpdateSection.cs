using Avalonia;
using Avalonia.Automation;
using Avalonia.Controls;
using Avalonia.Input;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.VisualTree;
using LooppixMeter.Core;
namespace LooppixMeter.Desktop;
// The "软件更新" group in settings. The service keeps working without this window; everything here only reads its state.
sealed partial class SettingsWindow {
    // Used only while no signed release, and so no page of its own, is known.
    const string ReleasesPage="https://github.com/simpleson-bot/looppix-meter/releases";
    UpdateService updates=null!;
    CheckBox? updateAuto;Button? updateCheck;TextBlock? updateStatus,updateNote,updatePercent,updateSize;Border? updateBar;StackPanel? updateDetail;Control? updateGroup;
    (string,UpdateRelease?,string)? updateShown;bool updateLater;

    void WatchUpdates(){
        updates=app.Controller.Updates;updates.Changed+=UpdatesChanged;
        Closed+=(_,_)=>updates.Changed-=UpdatesChanged;
    }
    void UpdatesChanged(){if(Avalonia.Threading.Dispatcher.UIThread.CheckAccess())ShowUpdates();else Avalonia.Threading.Dispatcher.UIThread.Post(ShowUpdates);}

    Control UpdateSection(){
        updateAuto=new CheckBox{Content="自动检查新版本",FontSize=12*P.FontScale,IsEnabled=updates.Enabled,IsChecked=updates.Enabled&&updates.AutoCheck};
        updateAuto.IsCheckedChanged+=(_,_)=>{if(!syncing)updates.SetAutoCheck(updateAuto.IsChecked==true);};AutomationProperties.SetAutomationId(updateAuto,"update-auto");
        updateCheck=Ui.ActionButton(app,"检查更新","update-check",()=>{updateLater=false;_=updates.CheckAsync();ShowUpdates();},primary:false);
        updateStatus=Note("");AutomationProperties.SetAutomationId(updateStatus,"update-status");
        updateNote=Note("");AutomationProperties.SetAutomationId(updateNote,"update-restored");updateNote.Foreground=Ui.Brush(Warning);
        updateDetail=new StackPanel{Spacing=8};updateShown=null;
        updateGroup=Section("updates","软件更新",updateAuto,Note("启动后和每天各检查一次，不会自动安装。"),Ui.Row(Ui.Text(app,"当前版本",11),Ui.Text(app,MeterVersion.Name,11,true)),updateCheck,updateStatus,updateNote,updateDetail);
        ShowUpdates();return updateGroup;
    }
    string Warning=>Palette.Readable("#F24A4F",app.Dark,app.Dark?"#252629":"#FFFFFF");
    // At the top of the page, so a new version is seen without being taken to it.
    Control? updateHint;TextBlock? updateHintText;
    Control UpdateHint(){
        updateHintText=Ui.Text(app,"",12,true);AutomationProperties.SetAutomationId(updateHintText,"update-hint");
        var go=Ui.Outlined(app,"去看看","update-go",FocusUpdate,"到下面的“软件更新”");go.MinWidth=76;
        updateHint=Ui.Card(app,Ui.Row(updateHintText,go),10);ShowUpdateHint();return updateHint;
    }
    void ShowUpdateHint(){if(updateHint is null)return;var notice=app.UpdateNotice;updateHintText!.Text=notice??"";updateHint.IsVisible=notice is not null;}
    bool UpdateRunning=>updates.State is UpdateState.Downloading or UpdateState.Preparing or UpdateState.Installing;
    bool UpdateFailed=>updates.State==UpdateState.Failed||updates.State==UpdateState.Cancelled&&updates.Interrupted;

    void ShowUpdates(){
        ShowUpdateHint();if(updateDetail is null)return;
        var on=updates.Enabled;
        syncing=true;try{updateAuto!.IsEnabled=on;updateAuto.IsChecked=on&&updates.AutoCheck;}finally{syncing=false;}
        updateCheck!.IsEnabled=on&&!UpdateRunning;
        updateStatus!.Text=UpdateStatus;updateStatus.IsVisible=updateStatus.Text!="";
        // While something newer is running or has failed, that is what matters.
        updateNote!.Text="上次更新没有装好，已还原到现在的 "+MeterVersion.Name+"，可以照常使用。";updateNote.IsVisible=updates.PreviousInstallFailed&&(!on||!UpdateRunning&&!UpdateFailed);
        var view=!on?"":UpdateRunning?"run":UpdateFailed?"failed":updates.Release is null?"":updateLater?"later":"release";
        // Progress arrives often; the controls are only replaced when there is something else to show.
        var key=(view,updates.Release,view is "run" or "failed"?$"{updates.State}|{updates.IsRollbackFailure}|{updates.LastWasInstall}|{updates.Message}":updates.InstallRestriction??"");
        if(key!=updateShown){
            updateShown=key;
            var focused=FocusManager?.GetFocusedElement() as Control;var had=focused is not null&&updateDetail.IsVisualAncestorOf(focused);var ring=had&&((IPseudoClasses)focused!.Classes).Contains(":focus-visible");
            updatePercent=updateSize=null;updateBar=null;updateDetail.Children.Clear();
            updateDetail.Children.AddRange(view switch{"run"=>Progress(),"failed"=>Failure(),"release"=>NewVersion(updates.Release!),"later"=>[Wide(Ui.Outlined(app,"查看新版本 "+updates.Release!.Version,"update-show",()=>{updateLater=false;ShowUpdates();}))],_=>[]});
            updateDetail.IsVisible=updateDetail.Children.Count>0;
            // Never land on the install button by itself: a held-down Enter key must not start an installation.
            if(had){UpdateLayout();((view=="run"?updateDetail.GetVisualDescendants().OfType<Button>().FirstOrDefault():null)??updateCheck).Focus(ring?NavigationMethod.Tab:NavigationMethod.Unspecified);}
        }
        if(updateBar is not null&&updates.Release is {} r){
            var share=Math.Clamp(updates.DownloadedBytes*100d/r.Package.Bytes,0,100);
            updateBar.Child=Ui.Bar(app,share,Ui.Good(app.Dark));updatePercent!.Text=Math.Floor(share)+"%";updateSize!.Text=Megabytes(updates.DownloadedBytes)+" / "+Megabytes(r.Package.Bytes)+" MB";
        }
    }
    string UpdateStatus{get{
        if(!updates.Enabled)return "更新功能尚未启用";
        var last=updates.LastChecked is {} at?"上次检查："+When(at):"本次启动后还没有检查";
        // An automatic check runs without its own state; say so when the button is pressed meanwhile.
        var now=UpdateRunning||UpdateFailed?"":updates.Busy?"正在检查更新…":updates.Message.TrimEnd('。','.');
        return now==""?last:updates.State==UpdateState.Checking||updates.Busy?now:now+" · "+last;
    }}
    internal static string When(DateTimeOffset at){
        var local=at.ToLocalTime();var days=(DateTime.Today-local.Date).Days;
        return (days==0?"今天 ":days==1?"昨天 ":local.ToString("M月d日 "))+local.ToString("HH:mm");
    }
    static string Megabytes(long bytes)=>(bytes/1048576d).ToString("0");
    Control Divider()=>new Border{Height=1,Background=Ui.Brush(app.Dark?"#3A3B3E":"#E5E5E7"),Margin=new Thickness(0,2)};
    TextBlock Heading(string text,string? color=null){var t=Ui.Wrapped(app,text,14,color??Ui.Ink(app.Dark));t.FontWeight=FontWeight.SemiBold;AutomationProperties.SetHeadingLevel(t,3);AutomationProperties.SetAutomationId(t,"update-title");return t;}

    Control[] NewVersion(UpdateRelease r){
        var text=Ui.Wrapped(app,r.Notes.Trim(),11,Ui.Ink(app.Dark));AutomationProperties.SetAutomationId(text,"update-notes");
        // Long notes scroll on their own so the choices below stay close.
        var notes=new ScrollViewer{Content=text,MaxHeight=170,HorizontalScrollBarVisibility=Avalonia.Controls.Primitives.ScrollBarVisibility.Disabled,Focusable=true};AutomationProperties.SetName(notes,"更新说明");AutomationProperties.SetAutomationId(notes,"update-notes-scroll");
        Control[] action=updates.InstallRestriction is {} reason
            ?[Note(reason),Ui.Accented(app,"去网页下载 ↗","update-web",()=>Ui.OpenUrl(r.ReleasePageUrl.AbsoluteUri))]
            :[Ui.Accented(app,"更新并重新打开","update-install",()=>{_=updates.InstallAsync();ShowUpdates();})];
        return [Divider(),Heading("新版本 "+r.Version),Note("大小约 "+Megabytes(r.Package.Bytes)+" MB"),Ui.Text(app,"更新了什么",11,true),notes,..action,
            Pair(Ui.Outlined(app,"以后再说","update-later",()=>{updateLater=true;ShowUpdates();},"先收起，不会跳过这个版本"),Ui.Outlined(app,"跳过这个版本","update-skip",updates.Skip,"不再提醒这个版本，有更新的版本时再提醒"))];
    }
    Control[] Progress(){
        var version=updates.Release?.Version;
        if(updates.State==UpdateState.Installing)return [Divider(),Heading("正在安装 "+version),Note("软件会先退出，装好后自动重新打开。")];
        var cancel=Wide(Ui.Outlined(app,"取消","update-cancel",updates.Cancel));
        if(updates.State==UpdateState.Preparing)return [Divider(),Heading("正在准备安装 "+version),Note("正在核对安装包，马上就好。"),cancel];
        updatePercent=Ui.Text(app,"",11,true);updateSize=Ui.Text(app,"",11,color:Ui.Secondary(app.Dark));updateBar=new Border{Height=3};
        return [Divider(),Heading("正在下载 "+version),Note("下载完会先核对，再安装。关掉这个窗口会继续下载。"),Ui.Row(updatePercent,updateSize),updateBar,cancel];
    }
    Control[] Failure(){
        // Started after a rolled-back installation: nothing was tried in this run yet.
        var restored=updates.IsRollbackFailure;
        var install=updates.LastWasInstall||restored;
        var reason=Note(updates.Message+"现在的 "+MeterVersion.Name+(restored?" 可以照常使用。":" 不受影响。"));AutomationProperties.SetAutomationId(reason,"update-reason");
        var page=updates.Release?.ReleasePageUrl.AbsoluteUri??ReleasesPage;
        return [Divider(),Heading(install?"没有更新成功":"没能检查更新",Warning),reason,
            Pair(Ui.Accented(app,"重试","update-retry",()=>{updateLater=false;_=updates.LastWasInstall&&updates.Release is not null?updates.InstallAsync():updates.CheckAsync();ShowUpdates();}),
                 Ui.Outlined(app,"去网页下载 ↗","update-web",()=>Ui.OpenUrl(page),"用浏览器打开下载页面"))];
    }
    /// <summary>Opened from the notice: unfold the group and bring it into view.</summary>
    public void FocusUpdate(){
        updateLater=false;ShowUpdates();
        Avalonia.Threading.Dispatcher.UIThread.Post(()=>{
            if(!IsVisible||scroll is null||updateGroup is null)return;
            UpdateLayout();
            if(updateGroup.TranslatePoint(default,(Visual)scroll.Content!) is {} at)scroll.Offset=new Vector(0,Math.Min(Math.Max(0,at.Y-14),Math.Max(0,scroll.Extent.Height-scroll.Viewport.Height)));
        },Avalonia.Threading.DispatcherPriority.Loaded);
    }
}
