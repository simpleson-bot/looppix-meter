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
        updateAuto=new CheckBox{Content=I18n.T("update.autoCheck"),FontSize=12*P.FontScale,IsEnabled=updates.Enabled,IsChecked=updates.Enabled&&updates.AutoCheck};
        updateAuto.IsCheckedChanged+=(_,_)=>{if(!syncing)updates.SetAutoCheck(updateAuto.IsChecked==true);};AutomationProperties.SetAutomationId(updateAuto,"update-auto");
        updateCheck=Ui.ActionButton(app,I18n.T("update.checkNow"),"update-check",()=>{updateLater=false;_=updates.CheckAsync();ShowUpdates();},primary:false);
        updateStatus=Note("");AutomationProperties.SetAutomationId(updateStatus,"update-status");
        updateNote=Note("");AutomationProperties.SetAutomationId(updateNote,"update-restored");updateNote.Foreground=Ui.Brush(Warning);
        updateDetail=new StackPanel{Spacing=8};updateShown=null;
        updateGroup=Section("updates",I18n.T("settings.group.updates"),updateAuto,Note(I18n.T("update.autoNote")),Ui.Row(Ui.Text(app,I18n.T("update.currentVersion"),11),Ui.Text(app,MeterVersion.Name,11,true)),updateCheck,updateStatus,updateNote,updateDetail);
        ShowUpdates();return updateGroup;
    }
    string Warning=>Palette.Readable("#F24A4F",app.Dark,app.Dark?"#252629":"#FFFFFF");
    // At the top of the page, so a new version is seen without being taken to it.
    Control? updateHint;TextBlock? updateHintText;
    Control UpdateHint(){
        updateHintText=Ui.Text(app,"",12,true);AutomationProperties.SetAutomationId(updateHintText,"update-hint");
        var go=Ui.Outlined(app,I18n.T("update.hintGo"),"update-go",FocusUpdate,I18n.T("update.hintGoTip"));go.MinWidth=76;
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
        updateNote!.Text=I18n.F("update.restoredBanner",("version",MeterVersion.Name));updateNote.IsVisible=updates.PreviousInstallFailed&&(!on||!UpdateRunning&&!UpdateFailed);
        var view=!on?"":UpdateRunning?"run":UpdateFailed?"failed":updates.Release is null?"":updateLater?"later":"release";
        // Progress arrives often; the controls are only replaced when there is something else to show.
        var key=(view,updates.Release,$"{I18n.Current}|{(view is "run" or "failed"?$"{updates.State}|{updates.IsRollbackFailure}|{updates.LastWasInstall}|{updates.Message}":updates.InstallRestriction??"")}");
        if(key!=updateShown){
            updateShown=key;
            var focused=FocusManager?.GetFocusedElement() as Control;var had=focused is not null&&updateDetail.IsVisualAncestorOf(focused);var ring=had&&((IPseudoClasses)focused!.Classes).Contains(":focus-visible");
            updatePercent=updateSize=null;updateBar=null;updateDetail.Children.Clear();
            updateDetail.Children.AddRange(view switch{"run"=>Progress(),"failed"=>Failure(),"release"=>NewVersion(updates.Release!),"later"=>[Wide(Ui.Outlined(app,I18n.F("update.showLater",("version",updates.Release!.Version)),"update-show",()=>{updateLater=false;ShowUpdates();}))],_=>[]});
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
        if(!updates.Enabled)return I18n.T("update.status.disabled");
        var last=updates.LastChecked is {} at?I18n.F("update.status.lastChecked",("when",When(at))):I18n.T("update.status.neverChecked");
        // An automatic check runs without its own state; say so when the button is pressed meanwhile.
        var now=UpdateRunning||UpdateFailed?"":updates.Busy?I18n.T("update.status.checking"):updates.Message.TrimEnd('。','.');
        return now==""?last:updates.State==UpdateState.Checking||updates.Busy?now:now+" · "+last;
    }}
    internal static string When(DateTimeOffset at)=>I18n.FormatRelativeDateTime(at,DateTime.Today);
    static string Megabytes(long bytes)=>(bytes/1048576d).ToString("0");
    Control Divider()=>new Border{Height=1,Background=Ui.Brush(app.Dark?"#3A3B3E":"#E5E5E7"),Margin=new Thickness(0,2)};
    TextBlock Heading(string text,string? color=null){var t=Ui.Wrapped(app,text,14,color??Ui.Ink(app.Dark));t.FontWeight=FontWeight.SemiBold;AutomationProperties.SetHeadingLevel(t,3);AutomationProperties.SetAutomationId(t,"update-title");return t;}

    Control[] NewVersion(UpdateRelease r){
        var text=Ui.Wrapped(app,UpdateNotes.Extract(r.Notes),11,Ui.Ink(app.Dark));AutomationProperties.SetAutomationId(text,"update-notes");
        // Long notes scroll on their own so the choices below stay close.
        var notes=new ScrollViewer{Content=text,MaxHeight=170,HorizontalScrollBarVisibility=Avalonia.Controls.Primitives.ScrollBarVisibility.Disabled,Focusable=true};AutomationProperties.SetName(notes,I18n.T("update.notes.label"));AutomationProperties.SetAutomationId(notes,"update-notes-scroll");
        Control[] action=updates.InstallRestriction is {} reason
            ?[Note(reason),Ui.Accented(app,I18n.T("update.webDownload"),"update-web",()=>Ui.OpenUrl(r.ReleasePageUrl.AbsoluteUri))]
            :[Ui.Accented(app,I18n.T("update.installAndRestart"),"update-install",()=>{_=updates.InstallAsync();ShowUpdates();})];
        return [Divider(),Heading(I18n.F("update.newVersionTitle",("version",r.Version))),Note(I18n.F("update.size",("mb",Megabytes(r.Package.Bytes)))),Ui.Text(app,I18n.T("update.whatsNew"),11,true),notes,..action,
            Pair(Ui.Outlined(app,I18n.T("update.later"),"update-later",()=>{updateLater=true;ShowUpdates();},I18n.T("update.laterTip")),Ui.Outlined(app,I18n.T("update.skip"),"update-skip",updates.Skip,I18n.T("update.skipTip")))];
    }
    Control[] Progress(){
        var version=updates.Release?.Version;
        if(updates.State==UpdateState.Installing)return [Divider(),Heading(I18n.F("update.installingTitle",("version",version))),Note(I18n.T("update.installingNote"))];
        var cancel=Wide(Ui.Outlined(app,I18n.T("common.cancel"),"update-cancel",updates.Cancel));
        if(updates.State==UpdateState.Preparing)return [Divider(),Heading(I18n.F("update.preparingTitle",("version",version))),Note(I18n.T("update.preparingNote")),cancel];
        updatePercent=Ui.Text(app,"",11,true);updateSize=Ui.Text(app,"",11,color:Ui.Secondary(app.Dark));updateBar=new Border{Height=3};
        return [Divider(),Heading(I18n.F("update.downloadingTitle",("version",version))),Note(I18n.T("update.downloadingNote")),Ui.Row(updatePercent,updateSize),updateBar,cancel];
    }
    Control[] Failure(){
        // Started after a rolled-back installation: nothing was tried in this run yet.
        var restored=updates.IsRollbackFailure;
        var install=updates.LastWasInstall||restored;
        var reason=Note(I18n.F(restored?"update.failedReasonRestored":"update.failedReasonUnaffected",("message",updates.Message),("version",MeterVersion.Name)));AutomationProperties.SetAutomationId(reason,"update-reason");
        var page=updates.Release?.ReleasePageUrl.AbsoluteUri??ReleasesPage;
        return [Divider(),Heading(I18n.T(install?"update.failedInstallTitle":"update.failedCheckTitle"),Warning),reason,
            Pair(Ui.Accented(app,I18n.T("common.retry"),"update-retry",()=>{updateLater=false;_=updates.LastWasInstall&&updates.Release is not null?updates.InstallAsync():updates.CheckAsync();ShowUpdates();}),
                 Ui.Outlined(app,I18n.T("update.webDownload"),"update-web",()=>Ui.OpenUrl(page),I18n.T("update.webDownloadTip")))];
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
