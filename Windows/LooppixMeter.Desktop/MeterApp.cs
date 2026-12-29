using Avalonia;
using Avalonia.Controls;
using Avalonia.Controls.ApplicationLifetimes;
using Avalonia.Media;
using Avalonia.Media.Imaging;
using Avalonia.Platform;
using Avalonia.Styling;
using Avalonia.Themes.Fluent;
using Avalonia.Threading;
using LooppixMeter.Core;
using System.Net.NetworkInformation;
using System.Windows.Input;
using Microsoft.Win32;
namespace LooppixMeter.Desktop;
public sealed class MeterApp:Application {
    public MeterController Controller {get;private set;}=null!;
    TrayNotifications? notifications;
    TrayIcon? tray;MeterWindow? panel;AnalysisWindow? analysis;WeeklyWindow? weekly;SettingsWindow? settings;EventWaitHandle? showEvent;RegisteredWaitHandle? wait;
    public override void Initialize(){Name="Looppix Meter";Styles.Add(new FluentTheme{Palettes={
        // Ticks, sliders, focus and selection follow the Looppix greens instead of the system blue.
        [ThemeVariant.Light]=new ColorPaletteResources{Accent=Color.Parse("#157F50")},[ThemeVariant.Dark]=new ColorPaletteResources{Accent=Color.Parse("#2B9B66")}}});Styles.Add(new Avalonia.Markup.Xaml.Styling.StyleInclude(new Uri("avares://LooppixMeter/")){Source=new Uri("avares://Avalonia.Controls.ColorPicker/Themes/Fluent/Fluent.xaml")});}
    public override void OnFrameworkInitializationCompleted(){if(ApplicationLifetime is IClassicDesktopStyleApplicationLifetime desktop){
        Controller=new MeterController(Program.Preview);Controller.Changed+=Changed;Controller.Updates.ExitRequested+=Exit;Controller.Updates.Changed+=UpdatesChanged;
        ApplyTheme();ActualThemeVariantChanged+=(_,_)=>{panel?.Refresh();analysis?.Refresh();weekly?.Refresh();settings?.RefreshColors();UpdateTray();};
        tray=new TrayIcon{ToolTipText=I18n.T("tray.connecting"),Icon=Brand.Tray("#999999"),Command=new ActionCommand(ShowPanel)};
        tray.Menu=TrayMenu();TrayIcon.SetIcons(this,[tray]);UpdateTray();
        if(OperatingSystem.IsWindows()&&!Program.Preview){showEvent=new EventWaitHandle(false,EventResetMode.AutoReset,"Local\\LooppixMeterShow-"+Environment.UserName);wait=ThreadPool.RegisterWaitForSingleObject(showEvent,(_,_)=>Dispatcher.UIThread.Post(ShowPanel),null,-1,false);}
        if(!Program.Preview)Controller.QuotaAlerts+=OnQuotaAlerts;
        desktop.ShutdownRequested+=(_,e)=>{if(!exiting){e.Cancel=true;Exit();}};
        if(Program.Preview||Environment.GetCommandLineArgs().Contains("--show"))ShowPanel();
        if(OperatingSystem.IsWindows()&&!Program.Preview)UpdateInstaller.ConfirmStartup();
        _=Controller.StartAsync();
        if(Program.Preview&&Program.PreviewUpdate is {} scene)Demo.Update(Controller.Updates,scene);
        if(Program.Preview&&Program.PreviewOpen=="settings")ShowSettings();
        if(Program.Preview&&Program.PreviewOpen?.StartsWith("weekly")==true)ShowWeekly();
        if(Program.Preview&&Program.PreviewOpen=="compare"){Demo.Compare(Controller,5);Controller.CompareOpen=true;panel?.OpenPurity();}
    }base.OnFrameworkInitializationCompleted();}
    bool OnQuotaAlerts(IReadOnlyList<QuotaAlert> alerts){
        if(exiting||Program.Preview||alerts.Count==0)return false;
        try{return SendNotice(QuotaNotice.Format(alerts,DateTimeOffset.Now));}catch{return false;}
    }
    internal bool SendNotice(QuotaNotice notice)=>NotificationTarget()?.Send(notice)==true;
    internal TrayNotifications? NotificationTarget(){
        if(exiting||tray==null)return null;
        return notifications??=TrayNotifications.Attach(tray,()=>{
            if(exiting)return;
            FinishSwitch();OpenPanel();_=Controller.RefreshAll(opened:true);
        });
    }
    internal NativeMenu TrayMenu(){
        var menu=new NativeMenu();void Item(string title,Action action){var item=new NativeMenuItem(title);item.Click+=(_,_)=>action();menu.Add(item);}
        Item(I18n.T("tray.menu.openPanel"),ShowPanel);Item(I18n.T("tray.menu.analysis"),()=>ShowAnalysis());Item(I18n.T("tray.menu.weekly"),ShowWeekly);Item(I18n.T("tray.menu.settings"),()=>ShowSettings());if(UpdateNotice is {} notice)Item(notice,()=>ShowUpdate());menu.Add(new NativeMenuItemSeparator());Item(I18n.T("tray.menu.quit"),Exit);return menu;
    }
    internal string? UpdateNotice=>Controller.Updates is {ShouldNotify:true,Release:{} r}?I18n.F("tray.newVersion",("version",r.Version)):null;
    string? shownNotice;
    // Download progress also lands here; only a changed notice touches the tray menu and the panel.
    void UpdatesChanged(){
        if(exiting||UpdateNotice==shownNotice)return;
        shownNotice=UpdateNotice;if(tray is not null)tray.Menu=TrayMenu();panel?.Refresh();
    }
    internal void PrepareVisualCheck(AntigravityService? antigravity=null,IPurityKeyStore? keyStore=null,Action<Preferences>? saveAction=null,MeterService? codex=null,ClaudeService? claude=null){Controller=new MeterController(true,antigravity,saveAction:saveAction,purityKeyStore:keyStore,codexService:codex,simulatedClaude:claude);Controller.Changed+=()=>settings?.RefreshStatus();Controller.StartAsync().GetAwaiter().GetResult();ApplyTheme();}
    public bool Dark=>ActualThemeVariant==ThemeVariant.Dark;
    public void ApplyTheme(){RequestedThemeVariant=Controller.Prefs.Theme switch{"light"=>ThemeVariant.Light,"dark"=>ThemeVariant.Dark,_=>ThemeVariant.Default};}
    public void ApplyLanguage(){
        I18n.ApplyPreference(Controller.Prefs.Language);
        shownNotice=UpdateNotice;
        if(tray is not null)tray.Menu=TrayMenu();
        UpdateTray();
        if(panel is not null){Ui.ApplyFont(panel);panel.Title=I18n.T("app.title");panel.Refresh();if(panel.IsVisible)panel.PositionAtTray();}
        if(analysis is not null){Ui.ApplyFont(analysis);analysis.Title=I18n.T("app.title.analysis");analysis.Refresh();}
        if(weekly is not null){Ui.ApplyFont(weekly);weekly.Title=I18n.T("app.title.weekly");weekly.Refresh();}
        if(settings is not null){Ui.ApplyFont(settings);settings.Title=I18n.T("app.title.settings");settings.RefreshColors();}
        Ui.RelabelDialogs();
    }
    void Changed(){if(exiting)return;Dispatcher.UIThread.Post(()=>{if(exiting)return;ApplyTheme();panel?.Refresh();if(panel?.IsVisible==true)panel.PositionAtTray();analysis?.Refresh();weekly?.Refresh();settings?.RefreshStatus();UpdateTray();});}
    void UpdateTray(){if(tray is null)return;// The lowest remaining valid tool decides colour and number; purity never does.
        tray.ToolTipText=TrayTip;tray.Icon=Brand.Tray(Palette.Status(Controller.Prefs,Controller.TrayState,Dark,true),TrayNumber);}
    internal string TrayTip=>QuotaSummary.TrayTip([..Controller.TrayTools]);
    internal double? TrayNumber=>Controller.Prefs.ShowPercentage?Controller.TrayTool?.Snapshot?.Tightest?.Remaining:null;
    internal MeterWindow? Panel=>panel;
    // Alt+F4 really closes the panel; a closed window can never be shown again, so the next opening needs a new one.
    public void ShowPanel(){FinishSwitch();if(panel?.IsVisible==true){panel.Hide();return;}OpenPanel();_ =Controller.RefreshAll(opened:true);}
    MeterWindow OpenPanel(){if(panel is null){panel=new MeterWindow(this);panel.Closed+=(_,_)=>panel=null;}panel.Refresh();panel.Show();panel.PositionAtTray();panel.Activate();return panel;}
    // From a tool's own page its records are shown; otherwise those of the tool last looked at. Antigravity keeps none.
    public void ShowAnalysis(string? project=null,string? task=null,QuotaToolId? tool=null){var shown=tool??Controller.AnalysisTool;panel?.Hide();if(analysis is null){analysis=new AnalysisWindow(this);analysis.Closed+=(_,_)=>analysis=null;}analysis.Select(project,task,shown);analysis.Show();analysis.Activate();}
    internal WeeklyWindow? Weekly=>weekly;
    internal AnalysisWindow? Analysis=>analysis;
    public void ShowWeekly(){
        panel?.Hide();if(weekly is null){weekly=new WeeklyWindow(this);weekly.Closed+=(_,_)=>weekly=null;}
        weekly.Refresh();weekly.Show();if(weekly.WindowState==WindowState.Minimized)weekly.WindowState=WindowState.Normal;weekly.Activate();
    }
    internal SettingsWindow? Settings=>settings;
    // The latest way in counts, also when the window is already open. From the panel, settings take its place on the
    // screen; afterwards only the user moves them. From the tray they open in the middle.
    public void ShowSettings(bool focusKey=false,bool fromPanel=false,string? group=null){
        FinishSwitch();
        if(settings is null){
            var created=settings=new SettingsWindow(this);
            created.Closed+=(_,_)=>{if(settings==created)settings=null;if(switching==created)FinishSwitch();};
        }
        var window=settings;var covered=panel?.IsVisible==true;var place=fromPanel?panel:null;
        window.FromPanel=fromPanel;
        if(covered){switching=window;panel!.StayOpen=true;}
        if(place is not null&&!window.IsVisible){
            window.WindowStartupLocation=WindowStartupLocation.Manual;window.Position=place.Position;
            if(covered)Placement.Cloak(window,true);
        }
        window.Show();if(window.WindowState==WindowState.Minimized)window.WindowState=WindowState.Normal;
        if(place is not null)Placement.Beside(window,Placement.Visible(place),SettingsWindow.FullSize);
        window.Activate();if(focusKey)window.FocusKey();else if(group is not null)window.FocusGroup(group);else window.ToTop();
        if(!covered)return;
        // Drawn first, then shown below the panel, and only then the panel goes: the desktop never shows through.
        var turn=++switchTurn;
        AfterFrames(window,2,()=>{
            if(turn!=switchTurn)return;
            Placement.Cloak(window,false);AfterFrames(window,2,()=>{if(turn==switchTurn)FinishSwitch();});
        });
    }
    // The timer is for a screen that draws nothing, for example while it is locked.
    static void AfterFrames(Window window,int frames,Action action){
        var done=false;void Once(){if(done)return;done=true;action();}
        void Next(int left){if(left==0)Once();else window.RequestAnimationFrame(_=>Next(left-1));}
        Next(frames);DispatcherTimer.RunOnce(Once,TimeSpan.FromMilliseconds(250));
    }
    SettingsWindow? switching,leaving;int switchTurn;
    internal bool ChangingWindows=>switching is not null||leaving?.IsVisible==true;
    void FinishSwitch(bool hidePanel=true){
        if(switching is not {} window)return;
        switching=null;switchTurn++;Placement.Cloak(window,false);
        if(panel is null)return;
        if(hidePanel)panel.Hide();panel.StayOpen=false;
    }
    public void ShowUpdate(bool fromPanel=false){ShowSettings(fromPanel:fromPanel);settings?.FocusUpdate();}
    // The panel keeps its page and results while hidden. It is up and drawn before settings closes, so that neither the
    // desktop shows through nor Windows hands the focus to another program in between. Returning to it reads nothing; from the
    // tray it counts as opening the panel.
    internal void LeaveSettings(){
        // A colour window belongs to settings and is finished first; Windows blocks the arrow behind it anyway.
        if(exiting||settings is not {OwnedWindows.Count:0} window)return;
        FinishSwitch(hidePanel:false);
        var opened=OpenPanel();if(window.FromPanel)opened.FocusSettingsEntry();else _ =Controller.RefreshAll(opened:true);
        // From here on this window no longer counts; settings opened again meanwhile are a new one.
        settings=null;leaving=window;
        AfterFrames(opened,2,()=>{
            if(window.IsVisible)window.Close();
            // Closing a window must not cost the panel its keyboard focus.
            if(window.FromPanel&&opened.IsVisible&&opened.FocusManager?.GetFocusedElement() is null)opened.FocusSettingsEntry();
        });
    }
    public void ShowAbout()=>About().Show();
    internal Window About()=>Ui.Dialog(this,()=>I18n.T("about.title"),Ui.Wrapped(this,AboutText,12,Ui.Ink(Dark)),()=>AboutText);
    internal static string AboutText=>I18n.F("win.about.body",("version",MeterVersion.Name));
    bool exiting;internal bool Exiting=>exiting;
    public async void Exit(){if(exiting)return;exiting=true;wait?.Unregister(null);showEvent?.Dispose();Controller.QuotaAlerts-=OnQuotaAlerts;notifications?.Dispose();tray?.Dispose();await Controller.DisposeAsync();if(ApplicationLifetime is IClassicDesktopStyleApplicationLifetime d)d.Shutdown();}
}
sealed class ActionCommand(Action action):ICommand { public event EventHandler? CanExecuteChanged{add{}remove{}}public bool CanExecute(object? p)=>true;public void Execute(object? p)=>action();}
public sealed partial class MeterController: IAsyncDisposable {
    public Preferences Prefs {get;}
    public UpdateService Updates {get;}
    public MeterService Service {get;}
    public AntigravityService Antigravity {get;}
    readonly QuotaMonitor monitor=new();
    internal event Func<IReadOnlyList<QuotaAlert>,bool>? QuotaAlerts;
    public QuotaEstimate? Estimate(QuotaToolId tool,string windowId)=>preview?DemoEstimate?.Invoke(tool,windowId):monitor.Estimate(tool,windowId);
    // The preview takes no samples, so its forecasts are made up.
    internal Func<QuotaToolId,string,QuotaEstimate?>? DemoEstimate;
    public void SetQuotaAlerts(bool low,bool recovery){
        Prefs.LowQuotaAlerts=low;Prefs.RecoveryAlerts=recovery;
        monitor.Configure(low,recovery);Save();
    }
    public ClaudeService Claude {get;}
    bool pendingPauseSave;
    internal QuotaToolStatus ClaudeStatus {get{
        var status=Claude.Status;
        if(status.State!=MeterState.Paused)return status;
        var detail=Prefs.ClaudePauseUncertain?I18n.T("quota.detail.claude.pauseUncertain"):status.StatusDetail;
        if(pendingPauseSave&&!Prefs.ClaudePauseBackedUp)detail=I18n.F("quota.detail.claude.pauseUnsaved",("detail",detail));
        return status with{StatusDetail=detail};
    }}
    public bool ClaudeVisible=>Claude.Enabled&&(Claude.State!=MeterState.Missing||!string.IsNullOrWhiteSpace(Prefs.ClaudePath));
    public PurityService Purity {get;}
    public IndexResult Usage {get;internal set;}=new([],0,0,0,0,0);
    public Dictionary<string,string> Titles {get;private set;}=[];
    public DateTimeOffset? IndexedAt {get;private set;}
    // The order shown everywhere: tabs, tray text and settings.
    public IReadOnlyList<QuotaToolStatus> Tools=>[
        ..ClaudeVisible?[ClaudeStatus]:Array.Empty<QuotaToolStatus>(),
        Antigravity.Status,
        new(QuotaToolId.Codex,QuotaToolId.Codex.DisplayName(),true,Service.Busy,Service.State,Service.Snapshot,Service.State.Title(QuotaToolId.Codex),Service.State.Detail(QuotaToolId.Codex))
    ];
    public QuotaToolStatus? TrayTool=>QuotaSummary.SelectTrayTool(Tools);
    public MeterState TrayState=>QuotaSummary.TrayState(Tools);
    public PurityState PurityState=>Purity.State;
    public PurityResult? PurityResult=>Purity.Result;
    public bool PurityBusy=>Purity.Busy;
    public bool HasPurityKey=>Purity.HasKey;
    public bool CanClearPurityKey=>Purity.CanClearKey;
    public PurityKeyState PurityKeyState=>Purity.KeyState;
    // Folded at every start; kept here, so it outlives the page and the panel, and never written to the settings.
    internal bool CompareOpen;
    public IReadOnlyList<PurityComparisonItem> PurityComparisons=>Purity.Comparison.Items;
    bool saveFailed;
    public string? SaveError=>saveFailed?I18n.T("settings.saveFailed"):null;
    public event Action? Changed;
    readonly CancellationTokenSource stopping=new();Task? worker;UsageIndex? index;bool sleeping;readonly bool preview;
    readonly Func<string?,CancellationToken,string?> agyProbe;
    readonly TimeSpan probeTimeout;
    readonly Action<Preferences>? saveAction;
    int agyProbeGeneration,claudeProbeGeneration;
    readonly object probeGate=new();
    // Simulated purity check for previews; layout checks swap it to reach every state without a network.
    internal Func<Task<(PurityState State,PurityResult? Result)>> DemoCheck=()=>Task.FromResult(Program.PreviewPurity is {} scene?Demo.PurityScene(scene):(PurityState.Ready,Demo.Purity(PurityGrade.B)));
    // The preview plays the sites one by one; layout checks report them by hand through DemoReport instead.
    internal TimeSpan DemoPace=Program.VisualTesting?TimeSpan.Zero:TimeSpan.FromMilliseconds(450);
    internal Action<PurityStep>? DemoReport;
    internal TimeSpan DemoClock;
    public MeterController(
        bool preview,
        AntigravityService? simulated=null,
        Func<string?,CancellationToken,string?>? agyProbe=null,
        TimeSpan? agyProbeTimeout=null,
        Action<Preferences>? saveAction=null,
        IPurityKeyStore? purityKeyStore=null,
        MeterService? codexService=null,
        Preferences? initialPrefs=null,ClaudeService? simulatedClaude=null){
        this.preview=preview;
        this.agyProbe=agyProbe??((custom,_)=>AntigravityLocator.Find(custom));
        this.probeTimeout=agyProbeTimeout??TimeSpan.FromSeconds(5);
        this.saveAction=saveAction;
        Prefs=initialPrefs??(preview?new():Preferences.Load());
        I18n.ApplyPreference(Prefs.Language);
        monitor.Configure(Prefs.LowQuotaAlerts,Prefs.RecoveryAlerts);
        Updates=new UpdateService(Prefs,()=>Save(),(path,build,ct)=>OperatingSystem.IsWindows()
            ?UpdateInstaller.Launch(path,build,ct):throw new PlatformNotSupportedException(),preview:preview||Program.VisualTesting){
                CheckInstallLocalized=()=>OperatingSystem.IsWindows()&&!preview&&!Program.VisualTesting?UpdateInstaller.InstallRestrictionProvider():null
            };
        Service=codexService??(preview?new(Demo.Quota()):new(ct=>CodexLocator.FindAsync(Prefs.CodexPath,ct)));
        if(preview){
            Antigravity=simulated??new AntigravityService(demo:Demo.Antigravity());
            Purity=new PurityService(async(_,ct,at,report)=>{
                DemoReport=report;var (state,result)=await DemoCheck();
                if(DemoPace>TimeSpan.Zero&&result is not null){
                    foreach(var i in new[]{4,0,1,5,2,3}){await Task.Delay(DemoPace,ct);report(Demo.Step(result.Sites[i]));}
                    if(result.ExitCount>0)await Task.Delay(DemoPace*4,ct);
                }
                return (state,result is null?null:result with{CheckedAt=at});},purityKeyStore??new MemoryPurityKeyStore(),()=>DateTimeOffset.Now+DemoClock);
        }else{
            // Never probe agy synchronously on the UI thread; default-off until the 5s background probe finds it.
            Antigravity=simulated??new AntigravityService(ct=>AntigravityLocator.FindAsync(Prefs.AntigravityPath,ct),enabled:Prefs.AntigravityEnabled==true);
            Purity=new PurityService(new PurityClient(),purityKeyStore??new DpapiPurityKeyStore());
        }
        var client=new ClaudeClient();
        Claude=simulatedClaude??(preview?(Program.PreviewClaude is {} scene?Demo.Claude(scene):new ClaudeService(demo:null,enabled:false)):
            new ClaudeService(ct=>Task.FromResult(ClaudeLocator.Find(Prefs.ClaudePath)),
                (path,ct)=>client.FetchAsync(path,Prefs.ClaudeConfigDir,ct),Prefs.ClaudeEnabled==true,paused:Prefs.ClaudePaused));
        if(preview&&simulatedClaude is null&&Program.PreviewClaude is {} shown){Prefs.SelectedTool="claude";if(shown=="missing")Prefs.ClaudePath=Demo.ClaudePath;}
        if(preview&&Program.PreviewEstimate is {} minutes)DemoEstimate=Demo.Estimate(minutes);
        Claude.Changed+=ClaudeChanged;
        Service.Changed+=QuotaChanged;
        Antigravity.Changed+=QuotaChanged;
        Purity.Changed+=Notify;
        Purity.Comparison.Changed+=Notify;
    }
    void QuotaChanged(){
        // RefreshAll starts each tool synchronously. Wait until the last reader finishes, including
        // manually started reads and automatic retries, then deliver a single batch.
        if(!preview&&!Program.VisualTesting)Dispatcher.UIThread.Post(()=>{
            if(stopping.IsCancellationRequested||sleeping||Service.Busy||Antigravity.Busy||Claude.Busy)return;
            var alerts=monitor.Observe(Tools);
            if(alerts.Count>0&&QuotaAlerts?.Invoke(alerts)!=true)monitor.DeliveryFailed(alerts);
        });
        Notify();
    }
    void ClaudeChanged(){
        SyncClaudeUsage();
        if(!preview&&Prefs.ClaudePaused!=Claude.Paused){
            if(!Dispatcher.UIThread.CheckAccess()){Dispatcher.UIThread.Post(ClaudeChanged);return;}
            SaveClaudePause();
        }
        QuotaChanged();
    }
    void SaveClaudePause(){
        if(preview||!pendingPauseSave&&Prefs.ClaudePaused==Claude.Paused)return;
        Prefs.ClaudePaused=Claude.Paused;
        pendingPauseSave=true;
        Save();
    }
    public bool Save(){
        bool ok=true;
        if(!preview||saveAction is not null){
            try{
                if(saveAction is not null)saveAction(Prefs);
                else Prefs.Save();
                pendingPauseSave=false;
                saveFailed=false;
            }catch{
                ok=false;
                saveFailed=true;
            }
        }
        Changed?.Invoke();
        return ok;
    }
    public async Task StartAsync(){if(preview){Usage=Program.PreviewOpen is {} open&&open.StartsWith("weekly")?Demo.Weekly(open):Demo.Tasks();DemoClaudeUsage=Demo.ClaudeUse(Program.PreviewUsage??"ready");Titles=new(){{"demo",I18n.T("demo.title.frosted")}};IndexedAt=DateTimeOffset.Now;Notify();return;}
        NetworkChange.NetworkAvailabilityChanged+=Network;
        NetworkChange.NetworkAddressChanged+=NetworkAddress;
        if(OperatingSystem.IsWindows())SystemEvents.PowerModeChanged+=Power;
        var available=NetworkInterface.GetIsNetworkAvailable();
        Updates.Start(available,Environment.GetCommandLineArgs().Contains("--update-failed"));
        Service.Network(available);
        Antigravity.Network(available);
        Claude.Network(available);
        if(Prefs.ClaudeEnabled is null)_=ProbeClaudeAsync(Prefs.ClaudePath);
        Purity.Network(available);
        if(!Program.VisualTesting)StartClaudeUsage(Path.Combine(Preferences.DataDirectory,"claude-usage-windows-v1.json"));
        worker=RunIndex();
        if(Prefs.AntigravityEnabled is null)_ =ProbeAntigravityAsync(Prefs.AntigravityPath);
        else _ =Antigravity.Refresh();
        await Service.Refresh();}
    internal async Task ProbeAntigravityAsync(string? customPath){
        var gen=Interlocked.Increment(ref agyProbeGeneration);AntigravitySearching=true;
        await ProbeAsync(customPath,Antigravity,agyProbe,gen);
        if(Volatile.Read(ref agyProbeGeneration)!=gen||stopping.IsCancellationRequested)return;
        AntigravitySearching=false;Notify();
    }
    // Settings must not say "not found" while the first lookup is still running.
    internal bool ClaudeSearching {get;private set;}
    internal async Task ProbeClaudeAsync(string? customPath){
        var gen=Interlocked.Increment(ref claudeProbeGeneration);ClaudeSearching=true;
        await ProbeAsync(customPath,Claude,(path,_)=>ClaudeLocator.Find(path),gen);
        if(Volatile.Read(ref claudeProbeGeneration)!=gen||stopping.IsCancellationRequested)return;
        ClaudeSearching=false;Notify();
    }
    async Task ProbeAsync(string? customPath,CliQuotaService service,Func<string?,CancellationToken,string?> probe,int gen){
        using var cts=CancellationTokenSource.CreateLinkedTokenSource(stopping.Token);
        cts.CancelAfter(probeTimeout);
        string? found=null;
        try{
            var token=cts.Token;
            found=await Task.Run(()=>probe(customPath,token),token).WaitAsync(probeTimeout,stopping.Token);
            token.ThrowIfCancellationRequested();
        }catch{found=null;}
        // Checked and applied in one step, so an outdated lookup can never slip in after a newer choice.
        lock(probeGate){
            if(stopping.IsCancellationRequested)return;
            if(service==Claude){
                if(Volatile.Read(ref claudeProbeGeneration)!=gen||Prefs.ClaudeEnabled is not null)return;
            }else if(Volatile.Read(ref agyProbeGeneration)!=gen||Prefs.AntigravityEnabled is not null)return;
            if(found is not null&&service.Enabled)service.Reconnect();
            else service.SetEnabled(found is not null||service==Claude&&!string.IsNullOrWhiteSpace(customPath),userAction:false);
        }
    }
    public Task RefreshAll(bool manual=false,bool opened=false){
        if(pendingPauseSave)SaveClaudePause();
        return Task.WhenAll(Service.Refresh(manual,opened),Antigravity.Refresh(manual,opened),Claude.Refresh(manual,opened));
    }
    public Task CheckPurityAsync()=>sleeping?Task.CompletedTask:Purity.CheckAsync();
    public void SavePurityKey(string? key)=>Purity.SaveKey(key);
    public void ClearPurityKey()=>Purity.ClearKey();
    public void ClearPurityComparisons()=>Purity.Comparison.Clear();
    public bool RemovePurityComparison(string id)=>Purity.Comparison.Remove(id);
    public bool RenamePurityComparison(string id,string? name)=>Purity.Comparison.Rename(id,name);
    public void SetAntigravityEnabled(bool enabled){monitor.Pause(QuotaToolId.Antigravity);lock(probeGate){Interlocked.Increment(ref agyProbeGeneration);Prefs.AntigravityEnabled=enabled;Antigravity.SetEnabled(enabled);}Save();}
    public void SetAntigravityPath(string? path){
        monitor.Forget(QuotaToolId.Antigravity);
        var automatic=Prefs.AntigravityEnabled is null;
        lock(probeGate){
            Interlocked.Increment(ref agyProbeGeneration);
            Prefs.AntigravityPath=path;
            if(!preview){if(automatic)Antigravity.AwaitPath();else Antigravity.Reconnect();}
        }
        Save();
        if(automatic&&!preview)_ =ProbeAntigravityAsync(path);
    }
    public void SetClaudeEnabled(bool enabled){
        monitor.Pause(QuotaToolId.Claude);
        lock(probeGate){Interlocked.Increment(ref claudeProbeGeneration);Prefs.ClaudeEnabled=enabled;Claude.SetEnabled(enabled);}
        Save();
    }
    public void SetClaudePath(string? path){
        monitor.Forget(QuotaToolId.Claude);
        var automatic=Prefs.ClaudeEnabled is null;
        lock(probeGate){
            Interlocked.Increment(ref claudeProbeGeneration);
            Prefs.ClaudePath=string.IsNullOrWhiteSpace(path)?null:path;
            if(!preview){if(automatic)Claude.AwaitPath();else Claude.Reconnect();}
        }
        Save();
        if(automatic&&!preview)_=ProbeClaudeAsync(Prefs.ClaudePath);
    }
    // Pictures of a chosen folder use made-up paths that do not exist.
    internal Func<string?,bool> ConfigDirValid=ClaudeLocator.ValidConfigDir;
    public bool SetClaudeConfigDir(string? path){
        if(!ConfigDirValid(path))return false;
        monitor.Forget(QuotaToolId.Claude);
        Prefs.ClaudeConfigDir=string.IsNullOrWhiteSpace(path)?null:path;
        SyncClaudeUsage();
        if(!preview)Claude.Reconnect();
        Save();return true;
    }
    void Notify()=>Changed?.Invoke();
    void Network(object? sender,NetworkAvailabilityEventArgs e){Dispatcher.UIThread.Post(()=>{monitor.Pause();Updates.Network(e.IsAvailable);});Service.Network(e.IsAvailable);Antigravity.Network(e.IsAvailable);Claude.Network(e.IsAvailable);Purity.Network(e.IsAvailable);}
    void NetworkAddress(object? sender,EventArgs e)=>Purity.NetworkChanged();
    internal void SimulateNetworkAddressChanged()=>NetworkAddress(null,EventArgs.Empty);
    internal void SetIndexSleeping(bool value){sleeping=value;SyncClaudeUsage();}
    internal void SimulateWake(){SetIndexSleeping(false);Dispatcher.UIThread.Post(()=>{monitor.Pause();Updates.Sleep(false);});Service.Wake();Antigravity.Wake();Claude.Wake();Purity.NetworkChanged();}
    void Power(object sender,PowerModeChangedEventArgs e){if(!OperatingSystem.IsWindows())return;if(e.Mode==PowerModes.Suspend){SetIndexSleeping(true);Dispatcher.UIThread.Post(()=>{monitor.Pause();Updates.Sleep(true);});Service.Sleep();Antigravity.Sleep();Claude.Sleep();Purity.NetworkChanged();}else if(e.Mode==PowerModes.Resume){SetIndexSleeping(false);Dispatcher.UIThread.Post(()=>{monitor.Pause();Updates.Sleep(false);});Service.Wake();Antigravity.Wake();Claude.Wake();Purity.NetworkChanged();}}
    async Task RunIndex(){while(!stopping.IsCancellationRequested){try{if(!sleeping){var home=Prefs.CodexHome;index??=new(home,Path.Combine(Preferences.DataDirectory,"usage-index-windows-v1.json"));var current=index;var result=await Task.Run(()=>current.Scan(stopping.Token));if(home!=Prefs.CodexHome||!ReferenceEquals(current,index))continue;
            var first=IndexedAt is null;var dataChanged=first||!result.Tasks.SequenceEqual(Usage.Tasks)||result.Files!=Usage.Files||result.Active!=Usage.Active||result.Unreadable!=Usage.Unreadable||result.Skipped!=Usage.Skipped;if(dataChanged){Usage=result;Titles=await Task.Run(()=>UsageIndex.Titles(home));IndexedAt=DateTimeOffset.Now;Notify();}}
            var priorCodex=Service.State;var priorAgy=Antigravity.State;_ =RefreshAll();if(priorCodex!=Service.State||priorAgy!=Antigravity.State)Notify();await Task.Delay(5000,stopping.Token);
        }catch(OperationCanceledException){break;}catch{await Task.Delay(5000,stopping.Token);}}}
    public void ChangeRecordsHome(){index=null;IndexedAt=null;Usage=new([],0,0,0,0,0);Save();}
    public async ValueTask DisposeAsync(){stopping.Cancel();var claudeWorker=claudeIndex?.Select(null)??Task.CompletedTask;NetworkChange.NetworkAvailabilityChanged-=Network;NetworkChange.NetworkAddressChanged-=NetworkAddress;if(OperatingSystem.IsWindows())SystemEvents.PowerModeChanged-=Power;Purity.Dispose();await Task.WhenAll(claudeWorker,Updates.DisposeAsync().AsTask(),Service.DisposeAsync().AsTask(),Antigravity.DisposeAsync().AsTask(),Claude.DisposeAsync().AsTask());SaveClaudePause();if(worker is not null)try{await worker.WaitAsync(TimeSpan.FromSeconds(3));}catch{}stopping.Dispose();}
    public async Task OpenCodex(){if(Program.Preview)return;try{var path=await CodexLocator.FindAsync(Prefs.CodexPath);if(path is not null){var parent=Path.GetDirectoryName(path)!;for(int i=0;i<4&&parent.Length>3;i++){var app=Path.Combine(parent,"Codex.exe");var chat=Path.Combine(parent,"ChatGPT.exe");if(File.Exists(app)&&!string.Equals(app,path,StringComparison.OrdinalIgnoreCase)){System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo(app){UseShellExecute=true});return;}if(File.Exists(chat)){System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo(chat){UseShellExecute=true});return;}parent=Path.GetDirectoryName(parent)??"";}}}catch{}Ui.OpenUrl("https://learn.chatgpt.com/docs/app/windows");}
}
static class Demo {
    internal static readonly string[] UpdateScenes=["disabled","idle","checking","current","available","portable","downloading","preparing","installing","failed","check-failed","interrupted","restored","cancelled","long-notes"];
    static UpdateRelease Release(string? notes=null){
        var package=new UpdatePackage(new("https://github.com/example/setup.exe"),51_312_172,new('0',64));
        return new(1,"beta","1.0.0",MeterVersion.Build+1,DateTimeOffset.Now,notes??I18n.T("demo.update.notes"),new("https://github.com/example/release"),package,package);
    }
    // Pictures of every update state. Nothing is fetched, installed or written to the real settings.
    internal static void Update(UpdateService u,string scene){
        var at=(DateTimeOffset)DateTime.Today.AddHours(10).AddMinutes(20);var r=Release();var size=r.Package.Bytes;
        switch(scene){
            case "disabled":u.Simulate(null);break;
            case "idle":u.Simulate(UpdateState.Idle);break;
            case "checking":u.Simulate(UpdateState.Checking,checkedAt:at,messageFunc:()=>I18n.T("update.msg.checking"));break;
            case "current":u.Simulate(UpdateState.Current,checkedAt:at,messageFunc:()=>I18n.T("update.msg.current"));break;
            case "portable":u.Simulate(UpdateState.Available,release:r,checkedAt:at,messageFunc:()=>I18n.F("update.msg.available",("version","1.0.0")),restrictionFunc:()=>I18n.T("win.update.restrict.unregistered"));break;
            case "available":u.Simulate(UpdateState.Available,release:r,checkedAt:at,messageFunc:()=>I18n.F("update.msg.available",("version","1.0.0")));break;
            case "long-notes":u.Simulate(UpdateState.Available,release:Release(string.Join("\n",Enumerable.Range(1,30).Select(i=>I18n.F("demo.update.longNoteLine",("n",i))))),checkedAt:at,messageFunc:()=>I18n.F("update.msg.available",("version","1.0.0")));break;
            case "downloading":u.Simulate(UpdateState.Downloading,release:r,bytes:size*43/100,install:true,checkedAt:at,messageFunc:()=>I18n.T("update.msg.downloading"));break;
            case "preparing":u.Simulate(UpdateState.Preparing,release:r,bytes:size,install:true,checkedAt:at,messageFunc:()=>I18n.T("update.msg.preparing"));break;
            case "installing":u.Simulate(UpdateState.Installing,release:r,bytes:size,install:true,checkedAt:at,messageFunc:()=>I18n.T("update.msg.installing"));break;
            case "failed":u.Simulate(UpdateState.Failed,release:r,bytes:size/5,install:true,checkedAt:at,messageFunc:()=>I18n.T("update.err.network"));break;
            case "check-failed":u.Simulate(UpdateState.Failed,messageFunc:()=>I18n.T("update.err.timeout"));break;
            case "interrupted":u.Simulate(UpdateState.Cancelled,release:r,bytes:size/5,install:true,interrupted:true,checkedAt:at,messageFunc:()=>I18n.T("update.msg.interrupted"));break;
            case "restored":u.Simulate(UpdateState.Failed,previousFailure:true,rollbackFailure:true,messageFunc:()=>I18n.T("update.msg.rollback"));break;
            case "cancelled":u.Simulate(UpdateState.Cancelled,release:r,install:true,checkedAt:at,messageFunc:()=>I18n.T("update.msg.cancelled"));break;
        }
    }
    internal static string ClaudePath=>$@"D:\{I18n.T("demo.folder")}\Claude Code\claude.exe";
    internal static readonly string[] ClaudeScenes=["ready","groups","paused","login","missing","unavailable","stale","incomplete","loading","offline"];
    // Made-up pages in every state. No command line program is ever started for them.
    internal static ClaudeService Claude(string scene){
        var now=DateTimeOffset.Now;
        var session=new QuotaWindow("claude:session","Claude","Claude",38,300,now.AddMinutes(130));
        QuotaWindow Week(string group,double left,int days)=>new("claude:week:"+group,group,group,left,10080,now.AddDays(days));
        Snapshot Quota(params QuotaWindow[] windows)=>new([..windows],now,false,null);
        var ready=Quota(session,Week("all models",88,5));
        return scene switch {
            "ready"=>new(ready),
            "groups"=>new(Quota(session with{Remaining=64},Week("all models",71,5),Week("Model A",42.5,5))),
            "paused"=>new(null,demoState:MeterState.Paused),
            "login"=>new(null,demoState:MeterState.Login),
            "missing"=>new(null,demoState:MeterState.Missing),
            "unavailable"=>new(null,demoState:MeterState.Unavailable),
            "stale"=>new(ready with{FetchedAt=now.AddMinutes(-25)},demoState:MeterState.Stale),
            "incomplete"=>new(Quota(session with{Remaining=82}) with{Incomplete=true}),
            "loading"=>new(null,demoState:MeterState.Loading),
            "offline"=>new(ready,demoState:MeterState.Offline),
            _=>throw new ArgumentException("Unknown Claude scene "+scene)
        };
    }
    internal static Func<QuotaToolId,string,QuotaEstimate?> Estimate(double minutes)=>(_,id)=>
        id is "claude:session" or "codex:primary" or "3p-5h"?new(DateTimeOffset.Now,DateTimeOffset.Now.AddMinutes(minutes),.5):null;
    public static IndexResult Tasks(){var now=DateTimeOffset.Now;var prompts=Enumerable.Range(0,6).Select(i=>I18n.T($"demo.task.{i}")).ToArray();var amounts=new[]{420000,200000,180000,120000,100000,80000};var brand=@"C:\Projects\"+I18n.T("demo.project.brand");return new(prompts.Select((p,i)=>new SettledTask("sample"+i,"demo",i%2==0?@"C:\Projects\Looppix Meter":brand,now.AddHours(-i-2),now.AddHours(-i-1),new(amounts[i]*9/10,amounts[i]/2,amounts[i]/10),Instruction:Instruction.From(p))).ToList(),3,1,0,0,0);}
    internal static readonly string[] ClaudeUseScenes=["ready","partial","none","quiet","busy","unreadable"];
    // Three weeks of made-up Claude Code records. Some folders are those of the made-up Codex work.
    internal static ClaudeUsageState ClaudeUse(string scene,DateTimeOffset? at=null){
        var now=at??DateTimeOffset.Now;var today=DateOnly.FromDateTime(now.LocalDateTime);var rows=new List<ClaudeProjectDay>();
        if(scene=="busy")return new(Busy:true);
        (string Name,int Share)[] work=[("Looppix Meter",41),(I18n.T("demo.project.internal"),26),(I18n.T("demo.project.brand"),17),(I18n.T("demo.project.longClient"),9),(I18n.T("demo.project.docs"),7)];
        var folder=$@"C:\{I18n.T("demo.folder")}\";
        long[] week=[210,480,395,0,620,150,305];
        if(scene is "ready" or "partial" or "quiet")for(var ago=0;ago<21;ago++){
            var amount=week[6-ago%7]*(ago<7?10_000:8_500);if(amount==0||scene=="quiet"&&ago<8)continue;
            foreach(var (name,share) in work){var total=amount*share/100;rows.Add(new(today.AddDays(-ago),folder+name,new(total/100,total*13/100,total*82/100,total-total/100-total*13/100-total*82/100),(int)(total/45_000)+1));}
        }
        return new(new(rows,scene=="none"?0:6,0,scene is "partial" or "unreadable"?1:0,0),false,now);
    }
    // Two weeks and a bit of made-up work, the same share for every project each day.
    internal static IndexResult Weekly(string scene="weekly",DateTimeOffset? at=null){
        var now=at??DateTimeOffset.Now;var today=now.LocalDateTime.Date;var tasks=new List<SettledTask>();
        (string Name,int Share)[] work=[("Looppix Meter",20),(I18n.T("demo.project.brand"),27),(I18n.T("demo.project.longClient"),15),("Looppix Meter",14),("Looppix Meter",12),(I18n.T("demo.project.design"),7),(I18n.T("demo.project.notes"),5)];
        var folder=$@"C:\{I18n.T("demo.folder")}\";
        void Day(int ago,long amount){
            var start=new DateTimeOffset(today.AddDays(-ago));var end=ago==0?now:new DateTimeOffset(today.AddDays(1-ago));
            for(var i=0;i<work.Length;i++){var total=amount*work[i].Share/100;tasks.Add(new($"demo-{ago}-{i}","demo",folder+work[i].Name,start,start+(end-start)*((i+1)/8d),new(total*9/10,total*78/100,total-total*9/10),Partial:scene=="weekly-partial"&&ago==1&&i==0));}
        }
        long[] week=[121,340,212,560,0,280,347];
        for(var i=0;i<7;i++){if(scene!="weekly-none"&&week[i]>0)Day(6-i,week[i]*10_000);if(week[i]>0)Day(13-i,(long)(week[i]*8474.576));}
        Day(20,900_000);return new(tasks,8,1,0,0,0);
    }
    public static Snapshot Antigravity()=>new([
        new("gemini-weekly","Gemini Models","Gemini Models",88,10080,DateTimeOffset.Now.AddDays(5)),new("gemini-5h","Gemini Models","Gemini Models",100,300,null),
        new("3p-weekly","Claude and GPT models","Claude and GPT models",61.5,10080,DateTimeOffset.Now.AddDays(4)),new("3p-5h","Claude and GPT models","Claude and GPT models",46,300,DateTimeOffset.Now.AddHours(2))],DateTimeOffset.Now,false,null);
    // 203.0.113.0/24 is reserved for documentation and never belongs to a real visitor.
    public static PurityResult Purity(PurityGrade grade) {
        var sample=new PurityResult("203.0.113.24",DateTimeOffset.Now,"JP","Tokyo","Tokyo",I18n.T("demo.isp.broadband"),"Residential",false,false,false,false,false,false);
        var host=I18n.T("demo.isp.host");
        var result=grade switch {
            PurityGrade.A=>sample with {Warp=true},
            PurityGrade.B=>sample with {Provider=host,NetworkType="Hosting",Hosting=true},
            PurityGrade.C=>sample with {Vpn=true},
            PurityGrade.D=>sample with {Provider=host,Vpn=true,Hosting=true,NetworkType="Hosting"},
            PurityGrade.F=>sample with {Ip="203.0.113.90",CountryCode="US",Region="California",City="Los Angeles",
                Provider=host,NetworkType="Hosting",Proxy=true,Vpn=true,Hosting=true,Compromised=true,Tor=true,Warp=null},
            PurityGrade.Unknown=>new PurityResult("203.0.113.61",sample.CheckedAt,"DE"),
            _=>sample
        };
        return WithSites(result);
    }
    // Sites listed in other left through a second exit, those in silent never answered.
    static PurityResult WithSites(PurityResult r,int[]? other=null,int[]? silent=null,string? seen=null)=>PurityEvaluator.CheckPlace(r with {Sites=PurityClient.TargetDefs.Select((t,i)=>
        silent?.Contains(i)==true?new PuritySite(I18n.T(t.Key),null,null,PuritySiteStatus.Silent,NameKey:t.Key):
        new PuritySite(I18n.T(t.Key),65+i*10,seen??r.CountryCode,r.Supported==false?PuritySiteStatus.UnsupportedRegion:other?.Contains(i)==true?PuritySiteStatus.DifferentExit:PuritySiteStatus.SameExit,other?.Contains(i)!=true,NameKey:t.Key)).ToArray()},r.CountryCode);
    // Addresses from the ranges reserved for documentation, names as a user might give them.
    internal static void Compare(MeterController c,int count){
        var clean=Purity(PurityGrade.APlus);PurityResult Slow(PurityResult r,long ms)=>r with{Sites=r.Sites.Select(s=>s.SameExit is null?s:s with{LatencyMs=ms}).ToArray()};
        (PurityResult Result,string? Name)[] exits=[
            (Slow(WithSites(clean with{Ip="203.0.113.11"}),145),I18n.T("demo.compare.jp1")),
            (Slow(WithSites(clean with{Ip="203.0.113.12",CountryCode="US",Region="New York",City="New York",Warp=true}),210),I18n.T("demo.compare.usHome")),
            (Slow(WithSites(clean with{Ip="203.0.113.13",CountryCode="SG",Region=null,City=null,Provider=I18n.T("demo.isp.dc"),NetworkType="Hosting",Hosting=true,Vpn=true}),98),null),
            (Slow(WithSites(clean with{Ip="203.0.113.14",CountryCode="HK",Region=null,City=null},silent:[2,4]),62),I18n.T("demo.compare.backup2")),
            (Slow(WithSites(clean with{Ip="203.0.113.15",CountryCode="GB",Region="Wales",City="Llanfairpwllgwyngyllgogerychwyrndrobwllllantysiliogogogoch",Provider="Example International Hosting Services"}),1312),null)];
        foreach(var (result,name) in exits.Take(count)){var known=c.PurityComparisons.Select(x=>x.Id).ToHashSet();c.Purity.Comparison.Record(result);if(name is not null)c.RenamePurityComparison(c.PurityComparisons.Single(x=>!known.Contains(x.Id)).Id,name);}
    }
    internal static PurityStep Step(PuritySite s)=>s.SameExit is null?new(s.Name,PurityStepState.Silent,NameKey:s.NameKey):new(s.Name,PurityStepState.Answered,s.LatencyMs,s.CountryCode,NameKey:s.NameKey);
    internal static readonly string[] PurityScenes=["two-exits","unsupported","partial","partial-deducted","no-response","unmarked","needs-key","mixed","city","city-long","city-mismatch","city-none","business","tor","attacked"];
    internal static (PurityState State,PurityResult? Result) PurityScene(string scene) {
        var clean=Purity(PurityGrade.APlus);
        var host=I18n.T("demo.isp.host");
        var unmarked=new PurityResult("203.0.113.61",clean.CheckedAt,"US",Warp:false);
        return scene switch {
            "two-exits"=>(PurityState.Ready,WithSites(clean with {Ip="198.51.100.24",ExitCount=2},other:[5])),
            "unsupported"=>(PurityState.Ready,WithSites(clean with {CountryCode="HK",Region=null,City=null,Provider=host,NetworkType="Hosting",Vpn=true,Hosting=true})),
            "partial"=>(PurityState.Ready,WithSites(clean,silent:[3,5])),
            "partial-deducted"=>(PurityState.Ready,WithSites(clean with {Provider=host,NetworkType="Hosting",Vpn=true,Hosting=true},silent:[3,5])),
            "no-response"=>(PurityState.Ready,WithSites(new PurityResult(null,clean.CheckedAt,ExitCount:0),silent:[0,1,2,3,4,5])),
            "unmarked"=>(PurityState.Ready,WithSites(unmarked)),
            "needs-key"=>(PurityState.NeedsKey,WithSites(unmarked)),
            // An unsupported region, a second exit and a silent site at the same time.
            "mixed"=>(PurityState.Ready,WithSites(clean with {CountryCode="HK",Region=null,City=null,ExitCount=2,Proxy=true},other:[4],silent:[2])),
            "city"=>(PurityState.Ready,WithSites(clean with {CountryCode="US",Region="New York",City="New York"})),
            // One of the longest place names there is, in a single word.
            "city-long"=>(PurityState.Ready,WithSites(clean with {CountryCode="GB",Region="Wales",City="Llanfairpwllgwyngyllgogerychwyrndrobwllllantysiliogogogoch"})),
            // The sites see another country than proxycheck, so its city is not shown.
            "city-mismatch"=>(PurityState.Ready,WithSites(clean with {CountryCode="US",Region="New York",City="New York"},seen:"DE")),
            "city-none"=>(PurityState.Ready,WithSites(clean with {CountryCode="US",Region=null,City=null})),
            "business"=>(PurityState.Ready,WithSites(clean with {Provider=I18n.T("demo.isp.business"),NetworkType="Business"})),
            "tor"=>(PurityState.Ready,WithSites(clean with {CountryCode="DE",Region=null,City=null,Provider=host,NetworkType="Hosting",Hosting=true,Tor=true})),
            "attacked"=>(PurityState.Ready,WithSites(clean with {Attacked=true})),
            _=>throw new ArgumentException("Unknown purity scene "+scene)
        };
    }
    public static Snapshot Quota()=>new([new("codex:primary","codex","Codex",86,300,DateTimeOffset.Now.AddHours(3)),new("codex:secondary","codex","Codex",72,10080,DateTimeOffset.Now.AddDays(3))],DateTimeOffset.Now,false,new(2,[DateTimeOffset.Now.AddDays(2),DateTimeOffset.Now.AddDays(7)]));
}
