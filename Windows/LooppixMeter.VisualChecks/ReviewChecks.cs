using Avalonia;
using Avalonia.Automation;
using Avalonia.Controls;
using Avalonia.Headless;
using Avalonia.Input;
using Avalonia.Media;
using Avalonia.Threading;
using Avalonia.VisualTree;
using LooppixMeter.Core;
using LooppixMeter.Desktop;

// Behaviour changed after the independent review of 0.9.9. Everything is made up; nothing is read from this computer.
static class ReviewScenes {
    // Real services with a stand-in reader, so that states come about as they do for a user.
    public static MeterService Codex(MeterState state){var m=new MeterService(_=>state==MeterState.Missing?Task.FromResult<string?>(null):throw new ReaderException(state));m.Refresh();Scenes.Until(()=>!m.Busy);return m;}
    public static AntigravityService SignedOut(){var a=new AntigravityService(_=>Task.FromResult<string?>("agy.exe"),(_,_)=>throw new ReaderException(MeterState.Login));a.Refresh();Scenes.Until(()=>!a.Busy);return a;}
    // No tool the user picked, Codex not installed.
    public static MeterController NoCodex(MeterApp app,string? claude,AntigravityService? antigravity=null){
        Scenes.Fresh(app,claude:claude is null?null:Demo.Claude(claude),codex:Codex(MeterState.Missing),antigravity:antigravity??new AntigravityService(demo:null,enabled:false));
        app.Controller.Usage=new([],0,0,0,0,0);return app.Controller;
    }
    static MeterWindow Panel(MeterApp app){var w=new MeterWindow(app);w.Refresh();w.Closed+=(_,_)=>Scenes.Fresh(app);return w;}
    static MeterWindow With(MeterApp app,Action<MeterController> change){Scenes.Fresh(app);change(app.Controller);return Panel(app);}
    static AnalysisWindow Quiet(MeterApp app,QuotaToolId tool){
        var w=Scenes.Analysis(app,"ready",tool);var c=app.Controller;var today=DateTimeOffset.Now;
        if(tool==QuotaToolId.Codex)c.Usage=c.Usage with{Tasks=c.Usage.Tasks.Select(t=>t.Project.EndsWith("品牌官网")?t with{Completed=today.AddDays(-12)}:t).ToList()};
        else{var u=c.DemoClaudeUsage!;c.DemoClaudeUsage=u with{Result=u.Result! with{Rows=u.Result.Rows.Where(r=>!r.Project.EndsWith("品牌官网")||r.Day<=DateOnly.FromDateTime(DateTime.Today).AddDays(-10)).ToList()}};}
        w.Select(@"C:\示例\品牌官网",null,tool);return w;
    }
    public static IEnumerable<(string Name,Func<Window> Open)> All(MeterApp app)=>[
        ("first-claude",()=>{NoCodex(app,"ready");return Panel(app);}),
        ("first-nothing",()=>{NoCodex(app,null);return Panel(app);}),
        ("antigravity-login",()=>{Scenes.Fresh(app,antigravity:SignedOut());app.Controller.Prefs.SelectedTool="antigravity";app.Controller.DemoWait=_=>0;return Panel(app);}),
        ("codex-cooling",()=>With(app,c=>c.DemoWait=_=>12)),
        ("codex-partial",()=>With(app,c=>c.Usage=Demo.Tasks() with{Unreadable=1})),
        ("analysis-codex-kept",()=>Quiet(app,QuotaToolId.Codex)),
        ("analysis-claude-kept",()=>Quiet(app,QuotaToolId.Claude)),
        ("analysis-codex-conversations",()=>{var w=Scenes.Analysis(app,"ready",QuotaToolId.Codex);w.Opened+=(_,_)=>w.GetVisualDescendants().OfType<Button>().First(b=>AutomationProperties.GetAutomationId(b)=="usage-by-conversation").RaiseEvent(new Avalonia.Interactivity.RoutedEventArgs(Button.ClickEvent));return w;}),
        ("settings-full-antigravity-none",()=>{Scenes.Fresh(app,antigravity:new AntigravityService(demo:null,enabled:false));var w=new SettingsWindow(app);w.SetOpen("Antigravity",true);w.Closed+=(_,_)=>Scenes.Fresh(app);return w;}),
        ("settings-update-hint",()=>Scenes.Update(app,"available")),
    ];
}
static class ReviewChecks {
    static void Jobs(){Dispatcher.UIThread.RunJobs();AvaloniaHeadlessPlatform.ForceRenderTimerTick(3);Dispatcher.UIThread.RunJobs();}
    // Timers follow the clock and only run while the dispatcher really does.
    static void Ticks(Func<bool> done){
        var stop=DateTime.UtcNow.AddSeconds(5);
        while(!done()&&DateTime.UtcNow<stop){var frame=new DispatcherFrame();_=Task.Delay(20).ContinueWith(_=>Dispatcher.UIThread.Post(()=>frame.Continue=false));Dispatcher.UIThread.PushFrame(frame);}
        if(!done())throw new Exception("The countdown did not move");Jobs();
    }
    static string[] Texts(Window w)=>w.GetVisualDescendants().OfType<TextBlock>().Where(t=>t.IsEffectivelyVisible).Select(t=>t.Text??"").ToArray();
    static T? By<T>(Window w,string id) where T:Control=>w.GetVisualDescendants().OfType<T>().FirstOrDefault(b=>AutomationProperties.GetAutomationId(b)==id);
    static void Click(Button b){b.RaiseEvent(new Avalonia.Interactivity.RoutedEventArgs(Button.ClickEvent));Jobs();}
    static MeterWindow Open(MeterApp app){var w=new MeterWindow(app);w.Refresh();w.Show();Jobs();return w;}
    static double Top(SettingsWindow s)=>s.GetVisualDescendants().OfType<ScrollViewer>().First().Offset.Y;
    static bool InView(Window w,string id){var c=By<Control>(w,id)!;var y=c.TranslatePoint(default,w)!.Value.Y;return y>=0&&y<w.Bounds.Height-40;}
    public static void Run(MeterApp app,Action<bool,string> check){
        First(app,check);NotFound(app,check);Cooling(app,check);SignIn(app,check);Paused(app,check);Bound(app,check);Settings(app,check);Panel(app,check);Analysis(app,check);
        app.PrepareVisualCheck();
    }
    static void First(MeterApp app,Action<bool,string> check){
        var saves=0;
        Scenes.Fresh(app,_=>saves++,Demo.Claude("ready"),ReviewScenes.Codex(MeterState.Missing),new AntigravityService(demo:null,enabled:false));var c=app.Controller;
        var w=Open(app);check(w.Tool==QuotaToolId.Claude&&!Texts(w).Contains("未找到 Codex")&&Texts(w).Contains("38.0"),"without Codex the panel starts with Claude");
        check(saves==0&&c.Prefs is {SelectedTool:"codex",ToolChosen:false},"and saves nothing about it");
        app.ShowAnalysis();Jobs();check(app.Analysis!.Tool==QuotaToolId.Claude,"analysis goes along");app.Analysis.Close();
        Click(By<Button>(w,"tool-Codex")!);check(w.Tool==QuotaToolId.Codex&&c.Prefs is {SelectedTool:"codex",ToolChosen:true}&&saves==1&&Texts(w).Contains("未找到 Codex"),"a click on Codex counts, although Codex is missing");
        app.ShowAnalysis();Jobs();check(app.Analysis!.Tool==QuotaToolId.Codex,"for the analysis too");app.Analysis.Close();w.Close();
        // Only Antigravity; it keeps no records, so the analysis stays with Codex.
        ReviewScenes.NoCodex(app,null,new AntigravityService(Demo.Antigravity()));w=Open(app);check(w.Tool==QuotaToolId.Antigravity,"without Codex and Claude it starts with Antigravity");w.Close();
        app.ShowAnalysis();Jobs();check(app.Analysis!.Tool==QuotaToolId.Codex,"no analysis of Antigravity");app.Analysis.Close();
        // Once picked, the page stays, also when that tool runs into trouble or another one shows up.
        c=ReviewScenes.NoCodex(app,"ready");w=Open(app);c.SetAntigravityEnabled(true);w.Refresh();Jobs();check(w.Tool==QuotaToolId.Claude,"the page does not change by itself");
        c.SetClaudeEnabled(false);c.SetAntigravityEnabled(false);w.Refresh();Jobs();check(w.Tool==QuotaToolId.Codex&&Texts(w).Contains("未找到 Codex"),"with the others switched off it is about Codex alone");w.Close();
        // Nothing at all.
        ReviewScenes.NoCodex(app,null);w=Open(app);check(w.Tool==QuotaToolId.Codex&&Texts(w).Contains(MeterController.NothingFoundText)&&!Texts(w).Contains("未找到 Codex"),"nothing found names all three: "+string.Join('|',Texts(w)));
        Click(w.GetVisualDescendants().OfType<Button>().First(b=>AutomationProperties.GetName(b)=="打开设置"));Jobs();check(app.Settings is {} s&&InView(s,"group-Claude"),"and leads to the first of them");app.Settings?.Close();w.Close();
        // The lookup is still running: no page is picked before it is over.
        var answer=new TaskCompletionSource<string?>();
        var real=new MeterController(preview:false,simulated:new AntigravityService(_=>Task.FromResult<string?>("agy.exe"),(_,_)=>Task.FromResult(Demo.Antigravity()),enabled:false),
            agyProbe:(_,ct)=>answer.Task.WaitAsync(ct).GetAwaiter().GetResult(),saveAction:_=>{},purityKeyStore:new MemoryPurityKeyStore(),codexService:ReviewScenes.Codex(MeterState.Missing),
            initialPrefs:new Preferences(),simulatedClaude:new ClaudeService(demo:null,enabled:false));
        try{
            var probe=real.ProbeAntigravityAsync(null);check(real.AntigravitySearching&&real.ShownTool==QuotaToolId.Codex&&real.StillLooking&&!real.NothingFound,"still looking says so");
            answer.SetResult("agy.exe");Scenes.Until(()=>probe.IsCompleted);check(!real.AntigravitySearching&&real.ShownTool==QuotaToolId.Antigravity&&!real.StillLooking&&!real.NothingFound,"found afterwards");
            check(!real.Prefs.ToolChosen&&real.Prefs.SelectedTool=="codex","still not a choice by the user");
            real.SetAntigravityEnabled(false);check(real.ShownTool==QuotaToolId.Codex&&!real.StillLooking&&!real.NothingFound,"switched off by the user");
        }finally{real.DisposeAsync().AsTask().Wait(TimeSpan.FromSeconds(3));}
    }
    static void NotFound(MeterApp app,Action<bool,string> check){
        Scenes.Fresh(app,antigravity:new AntigravityService(demo:null,enabled:false));var c=app.Controller;var s=new SettingsWindow(app);s.Show();Jobs();
        check(!app.TrayTip.Contains("Antigravity")&&app.TrayTip.Contains("Codex"),"tray leaves out what was never found: "+app.TrayTip);
        check(Texts(s).Contains("当前状态：没有找到 Antigravity。已安装的话，请在“高级”里选择 agy.exe。"),"settings say how to go on");
        c.SetAntigravityEnabled(false);s.RefreshStatus();Jobs();check(app.TrayTip.Contains("Antigravity：已关闭")&&Texts(s).Contains("当前状态：已关闭")&&!Texts(s).Any(t=>t.Contains("没有找到 Antigravity")),"switched off by the user is said as before");
        c.SetAntigravityEnabled(true);s.RefreshStatus();Jobs();check(app.TrayTip.Contains("Antigravity：未找到 Antigravity")&&Texts(s).Any(t=>t.StartsWith("当前状态：没有找到 Antigravity")),"wanted by the user but missing stays in the tray");s.Close();
    }
    static void Cooling(MeterApp app,Action<bool,string> check){
        Scenes.Fresh(app);var c=app.Controller;var wait=0;c.DemoWait=_=>wait;var w=Open(app);var button=By<Button>(w,"refresh")!;var height=w.Bounds.Height;
        string Color(Button b){var x=((ISolidColorBrush)((TextBlock)b.Content!).Foreground!).Color;return $"#{x.R:X2}{x.G:X2}{x.B:X2}";}
        check(button.IsEnabled&&!w.CoolingActive&&ToolTip.GetTip(button) as string=="刷新 Codex 额度（最短间隔 15 秒）","ready to read");
        button.Focus(NavigationMethod.Tab);wait=2;w.Refresh();Jobs();button=By<Button>(w,"refresh")!;
        check(!button.IsEnabled&&Color(button)==MeterWindow.Resting(app.Dark)&&ToolTip.GetShowOnDisabled(button)&&ToolTip.GetTip(button) as string=="刚刚读过，2 秒后可再刷新"&&AutomationProperties.GetHelpText(button)=="刚刚读过，2 秒后可再刷新","held back, and says for how long");
        check(w.CoolingActive&&Math.Abs(w.Bounds.Height-height)<.5,"panel keeps its height");
        wait=1;Ticks(()=>(ToolTip.GetTip(button) as string)?.Contains("1 秒")==true);check(ReferenceEquals(button,By<Button>(w,"refresh")),"counting does not rebuild the panel");
        wait=0;Ticks(()=>button.IsEnabled);Jobs();check(ReferenceEquals(button,By<Button>(w,"refresh"))&&!w.CoolingActive&&Math.Abs(w.Bounds.Height-height)<.5&&Color(button)==Ui.Ink(app.Dark),"free again by itself");
        check(ReferenceEquals(w.FocusManager?.GetFocusedElement(),button),"with the keyboard back on it");
        wait=9;w.Refresh();Jobs();check(w.CoolingActive,"counting");w.Hide();Jobs();check(!w.CoolingActive,"not while hidden");w.Show();Jobs();check(w.CoolingActive,"and again when shown");
        w.OpenPurity();Jobs();check(!w.CoolingActive,"nor on the network page");w.ClosePurity();Jobs();check(w.CoolingActive,"back on the quota page");w.Close();Jobs();check(!w.CoolingActive,"nor after closing");
    }
    static void SignIn(MeterApp app,Action<bool,string> check){
        foreach(var tool in new[]{"claude","antigravity"}){
            var time=DateTimeOffset.Now;var reads=0;var signedIn=false;
            Task<Snapshot> Read(){reads++;return signedIn?Task.FromResult(tool=="claude"?new Snapshot([new("claude:session","Claude","Claude",70,300,null)],time,false,null):Demo.Antigravity() with{FetchedAt=time}):throw new ReaderException(MeterState.Login);}
            var claude=tool=="claude"?new ClaudeService(_=>Task.FromResult<string?>("claude.exe"),(_,_)=>Read(),clock:()=>time):null;
            var agy=tool=="claude"?null:new AntigravityService(_=>Task.FromResult<string?>("agy.exe"),(_,_)=>Read(),clock:()=>time);
            Scenes.Fresh(app,claude:claude,antigravity:agy);app.Controller.Prefs.SelectedTool=tool;CliQuotaService service=claude is null?agy!:claude;
            service.Refresh();Scenes.Until(()=>!service.Busy);var w=Open(app);var again=By<Button>(w,"signed-in");
            check(service.State==MeterState.Login&&again is {IsEnabled:false}&&AutomationProperties.GetName(again)=="我已登录，重新读取",tool+" sign-in page has the button, resting at first");
            time+=TimeSpan.FromSeconds(16);signedIn=true;w.Refresh();Jobs();again=By<Button>(w,"signed-in")!;check(again.IsEnabled,"usable after 15 seconds");
            Click(again);Scenes.Until(()=>!service.Busy);w.Refresh();Jobs();check(reads==2&&service.State.IsQuota()&&By<Button>(w,"signed-in") is null,tool+" is read again by it");w.Close();
        }
        Scenes.Fresh(app,codex:ReviewScenes.Codex(MeterState.Login));var x=Open(app);check(Texts(x).Contains("请先登录 Codex")&&By<Button>(x,"signed-in") is null,"Codex keeps its own sign-in page");x.Close();
    }
    // A pause ends only by the user's own hand: neither opening the panel, nor the page coming up by itself, nor a sign-in
    // that failed during the retry may read again.
    static void Paused(MeterApp app,Action<bool,string> check){
        var time=DateTimeOffset.Now;var reads=0;var answer=MeterState.Paused;
        var claude=new ClaudeService(_=>Task.FromResult<string?>("claude.exe"),(_,_)=>{reads++;return answer.IsQuota()?Task.FromResult(new Snapshot([new("claude:session","Claude","Claude",70,300,null)],time,false,null)):throw new ReaderException(answer);},clock:()=>time);
        Scenes.Fresh(app,claude:claude,codex:ReviewScenes.Codex(MeterState.Missing),antigravity:new AntigravityService(demo:null,enabled:false));var c=app.Controller;
        claude.Refresh();Scenes.Until(()=>!claude.Busy);check(claude.Paused&&reads==1,"paused by a charge");
        void Opening(string when){for(var i=0;i<3;i++){time+=TimeSpan.FromMinutes(20);app.ShowPanel();Jobs();app.ShowPanel();Jobs();}c.RefreshAll(opened:true);Jobs();Scenes.Until(()=>!claude.Busy);check(claude.Paused&&reads==(when=="first"?1:2),"opening the panel reads nothing while paused, "+when+", reads "+reads);}
        check(c.ShownTool==QuotaToolId.Claude&&!c.Prefs.ToolChosen,"the only tool there comes up by itself");Opening("first");
        var w=Open(app);check(Texts(w).Contains("已暂停自动读取")&&By<Button>(w,"signed-in") is null&&reads==1,"the page explains the pause");
        answer=MeterState.Login;Click(By<Button>(w,"refresh")!);Scenes.Until(()=>!claude.Busy);check(reads==2&&claude.Paused,"a retry that finds nobody signed in keeps the pause");w.Close();
        Opening("signed out");
        answer=MeterState.Green;w=Open(app);Click(By<Button>(w,"refresh")!);Scenes.Until(()=>!claude.Busy);w.Refresh();Jobs();check(reads==3&&!claude.Paused&&Texts(w).Contains("70.0"),"the user's own click ends it");w.Close();app.Panel?.Close();Jobs();
        // Another tool that works comes before a paused one.
        ReviewScenes.NoCodex(app,"paused",new AntigravityService(Demo.Antigravity()));check(app.Controller.ShownTool==QuotaToolId.Antigravity,"a paused tool gives way");
        // What the controller adds about a pause that could not be saved reaches the page.
        var saves=0;var kept=new ClaudeService(_=>Task.FromResult<string?>("claude.exe"),(_,_)=>throw new ReaderException(MeterState.Paused));
        var real=new MeterController(preview:false,simulated:new AntigravityService(demo:null,enabled:false),saveAction:_=>{saves++;throw new IOException("read only");},purityKeyStore:new MemoryPurityKeyStore(),
            codexService:ReviewScenes.Codex(MeterState.Missing),initialPrefs:new Preferences{ClaudeEnabled=true},simulatedClaude:kept);
        try{var read=kept.Refresh();Scenes.Until(()=>read.IsCompleted&&saves>0);check(real.ShownTool==QuotaToolId.Claude&&real.Pages.Single(t=>t.Id==QuotaToolId.Claude).StatusDetail.StartsWith("暂停状态没能保存"),"an unsaved pause is explained on the page picked by itself");}
        finally{var stop=real.DisposeAsync().AsTask();Scenes.Until(()=>stop.IsCompleted);}
    }
    // Results arrive on other threads, before the panel is drawn again. What is pressed is what is on show; Claude, which
    // may have become the page by itself in between, is never read by it.
    static void Bound(MeterApp app,Action<bool,string> check){
        void Ctrl(MeterWindow w){w.KeyPress(Key.R,RawInputModifiers.Control,PhysicalKey.R,null);w.KeyRelease(Key.R,RawInputModifiers.Control,PhysicalKey.R,null);Jobs();}
        foreach(var way in new[]{"refresh","signed-in","ctrl"}){
            var time=DateTimeOffset.Now;var asked=0;var charged=true;var found=true;var signedIn=true;
            var claude=new ClaudeService(_=>Task.FromResult<string?>("claude.exe"),(_,_)=>{asked++;return charged?throw new ReaderException(MeterState.Paused):Task.FromResult(new Snapshot([new("claude:session","Claude","Claude",70,300,null)],time,false,null));},clock:()=>time);
            var agy=new AntigravityService(_=>Task.FromResult(found?"agy.exe":null),(_,_)=>signedIn?Task.FromResult(Demo.Antigravity() with{FetchedAt=time}):throw new ReaderException(MeterState.Login),clock:()=>time);
            Scenes.Fresh(app,claude:claude,codex:ReviewScenes.Codex(MeterState.Missing),antigravity:agy);var c=app.Controller;
            void Agy(){time+=TimeSpan.FromMinutes(1);agy.Refresh(manual:true);Scenes.Until(()=>!agy.Busy);}
            claude.Refresh();Scenes.Until(()=>!claude.Busy);Agy();var w=Open(app);
            if(way=="signed-in"){signedIn=false;Agy();w.Refresh();Jobs();}
            check(w.Tool==QuotaToolId.Antigravity&&claude.Paused&&asked==1,way+": Antigravity came up by itself, Claude is paused");
            var old=By<Button>(w,way=="ctrl"?"refresh":way)!;charged=false;found=false;Agy();time+=TimeSpan.FromMinutes(1);
            check(old.IsEffectivelyVisible&&AutomationProperties.GetName(By<Button>(w,"refresh")!)=="刷新 Antigravity 额度",way+": the old page is still on show");
            if(way=="ctrl")Ctrl(w);else Click(old);Scenes.Until(()=>!claude.Busy);
            check(asked==1&&claude.Paused,way+": Claude is not read in its place, reads "+asked);
            check(w.Tool==QuotaToolId.Claude&&Texts(w).Contains("已暂停自动读取")&&AutomationProperties.GetName(By<Button>(w,"refresh")!)=="刷新 Claude 额度",way+": the panel catches up instead");
            if(way=="ctrl")Ctrl(w);else Click(By<Button>(w,"refresh")!);Scenes.Until(()=>!claude.Busy);
            check(asked==2&&!claude.Paused,way+": once Claude is on show the user can read it");w.Close();
        }
        // The page on show stays the one that is read while it is there, also with Claude next to it.
        {
            var time=DateTimeOffset.Now;int claudeReads=0,agyReads=0;
            var claude=new ClaudeService(_=>Task.FromResult<string?>("claude.exe"),(_,_)=>{claudeReads++;return Task.FromResult(new Snapshot([new("claude:session","Claude","Claude",70,300,null)],time,false,null));},clock:()=>time);
            var agy=new AntigravityService(_=>Task.FromResult<string?>("agy.exe"),(_,_)=>{agyReads++;return Task.FromResult(Demo.Antigravity() with{FetchedAt=time});},clock:()=>time);
            Scenes.Fresh(app,claude:claude,antigravity:agy);var c=app.Controller;claude.Refresh();agy.Refresh();Scenes.Until(()=>!claude.Busy&&!agy.Busy);c.Prefs.SelectedTool="antigravity";var w=Open(app);time+=TimeSpan.FromMinutes(1);
            Click(By<Button>(w,"refresh")!);Scenes.Until(()=>!agy.Busy);check(agyReads==2&&claudeReads==1,"the tool on show is read");
            // Another choice, not drawn yet.
            w.Refresh();Jobs();time+=TimeSpan.FromMinutes(1);var old=By<Button>(w,"refresh")!;c.ChooseTool(QuotaToolId.Claude);Click(old);Scenes.Until(()=>!agy.Busy&&!claude.Busy);
            check(agyReads==2&&claudeReads==1&&w.Tool==QuotaToolId.Claude,"a button of another page does nothing but draw the new one");
            // Claude switched off while its page is on show.
            old=By<Button>(w,"refresh")!;c.SetClaudeEnabled(false);w.Hide();Jobs();w.Show();Jobs();Click(old);check(claudeReads==1&&w.Tool==QuotaToolId.Codex,"a tool that is gone is not read");w.Close();
        }
    }
    static void Settings(MeterApp app,Action<bool,string> check){
        Scenes.Fresh(app);var c=app.Controller;var s=new SettingsWindow(app);s.Show();Jobs();var size=By<ComboBox>(s,"font-size")!;
        double Label()=>s.GetVisualDescendants().OfType<TextBlock>().First(t=>t.Text=="文字大小").FontSize;
        var view=s.GetVisualDescendants().OfType<ScrollViewer>().First();view.Offset=new Vector(0,60);Jobs();var at=Top(s);var before=Label();size.Focus(NavigationMethod.Tab);Jobs();at=Top(s);
        size.SelectedIndex=3;Jobs();check(Math.Abs(Label()-before*1.3)<.01&&c.Prefs.FontSize=="extraLarge","text size shows in settings at once");
        check(Math.Abs(Top(s)-at)<1&&s.FocusManager?.GetFocusedElement() is ComboBox f&&AutomationProperties.GetAutomationId(f)=="font-size"&&at>0,$"place and keyboard stay, {at:F0} / {Top(s):F0}");
        By<ComboBox>(s,"font-size")!.SelectedIndex=1;Jobs();s.Close();
        check(!Texts2(app).Any(t=>t.Contains("充足状态")||t.Contains("登录资料")),"old words are gone from settings");
        // A new version: settings open at their top, with the way to it in the first line.
        Demo.Update(c.Updates,"available");app.ShowPanel();Jobs();if(app.Panel?.IsVisible!=true){app.ShowPanel();Jobs();}
        check(By<Border>(app.Panel!,"update-dot") is not null,"the dot stays");Click(By<Button>(app.Panel!,"settings-open")!);Jobs();s=app.Settings!;
        check(Top(s)==0&&Texts(s).Contains("有新版本 1.0.0")&&InView(s,"update-go"),"settings open at the top and name the version");
        Click(By<Button>(s,"update-go")!);Jobs();check(Top(s)>0&&InView(s,"group-软件更新")&&By<Button>(s,"update-install") is not null,"the link goes to the update");
        app.ShowSettings();Jobs();check(Top(s)==0,"the tray entry comes back to the top of the open window");
        c.Prefs.SkippedUpdateBuild=c.Updates.Release!.Build;s.RefreshStatus();Jobs();check(!Texts(s).Contains("有新版本 1.0.0"),"no line for a skipped version");c.Prefs.SkippedUpdateBuild=0;s.Close();app.Panel?.Close();Jobs();
        Demo.Update(c.Updates,"disabled");s=new SettingsWindow(app);s.Show();Jobs();check(By<Button>(s,"update-go") is not {IsEffectivelyVisible:true},"nor without a new version");s.Close();
        // Both ways from Claude to its own settings.
        Scenes.Claude(app,"missing");var w=Open(app);Click(w.GetVisualDescendants().OfType<Button>().First(b=>AutomationProperties.GetName(b)=="打开设置"));Jobs();
        check(app.Settings is {} m&&InView(m,"group-Claude")&&m.IsOpen("Claude"),"from the page of a missing Claude");app.Settings?.Close();w.Close();
        Scenes.Claude(app,"ready");app.Controller.SetClaudeEnabled(false);app.ShowAnalysis(tool:QuotaToolId.Claude);Jobs();Click(By<Button>(app.Analysis!,"usage-settings")!);Jobs();
        check(app.Settings is {} n&&InView(n,"group-Claude"),"from the analysis of a Claude switched off");app.Settings?.Close();app.Analysis?.Close();Jobs();
    }
    static string[] Texts2(MeterApp app){var s=new SettingsWindow(app);s.SetOpen("Claude",true);s.Show();Jobs();var t=s.GetVisualDescendants().OfType<TextBlock>().Select(x=>x.Text??"").ToArray();s.Close();return t;}
    static void Panel(MeterApp app,Action<bool,string> check){
        foreach(var size in new[]{"standard","extraLarge"})foreach(var (remaining,minutes) in new[]{(90d,40),(40,290),(10,40)}){
            Scenes.Fresh(app,claude:new ClaudeService(new Snapshot([new("claude:session","Claude","Claude",remaining,300,DateTimeOffset.Now.AddHours(4.9))],DateTimeOffset.Now,false,null)));
            var p=app.Controller.Prefs;p.SelectedTool="claude";p.FontSize=size;app.Controller.DemoEstimate=Demo.Estimate(minutes);var w=Open(app);var t=By<TextBlock>(w,"estimate-claude:session")!;
            check((t.Foreground as ISolidColorBrush)?.Color==Color.Parse(Palette.Status(p,MeterState.Yellow,app.Dark)),$"forecast always warns, {remaining}% left");
            var brief=minutes==40?"约 40 分钟后用完":"约 5 小时后用完";check(size=="standard"?t.Text==brief+"，等不到重置":t.Text==brief||t.Text==brief+"，等不到重置","forecast wording "+size+": "+t.Text);
            check(AutomationProperties.GetName(t)==brief+"，等不到重置"&&(ToolTip.GetTip(t) as string)!.StartsWith(brief+"，等不到重置"),"in full for reader and tooltip");
            check(Texts(w).Contains("●  "+States.FromRemaining(remaining).Title()),"the headline keeps its own rule");p.FontSize="standard";w.Close();
        }
        // Three kinds of gaps in the records of Codex, and none.
        Scenes.Fresh(app);var c=app.Controller;var all=Demo.Tasks();
        foreach(var (usage,gap) in new[]{(all,false),(all with{Unreadable=1},true),(all with{Skipped=2},true),(all with{Tasks=all.Tasks.Select((t,i)=>i==0?t with{Partial=true}:t).ToList()},true),
            (all with{Tasks=all.Tasks.Append(all.Tasks[0] with{Id="old",Partial=true,Completed=DateTimeOffset.Now.AddDays(-20)}).ToList()},false)}){
            c.Usage=usage;var w=Open(app);check(By<TextBlock>(w,"token-note")!.Text==(gap?"部分记录读不到，只统计了已知用量":"用量 · 近 7 天"),"note below the Codex page, gap "+gap);w.Close();
        }
        foreach(var (credits,name) in new (ResetCredits?,string)[]{(new(2,[]),"重置机会，2 次，查看到期时间"),(new(0,[]),"重置机会，0 次，查看到期时间"),(new(null,[]),"重置机会，次数未知，查看到期时间"),(null,"重置机会，次数未知，查看到期时间")}){
            Scenes.Fresh(app,codex:new MeterService(Demo.Quota() with{Resets=credits}));var w=Open(app);var b=By<Button>(w,"resets")!;
            check(AutomationProperties.GetName(b)==name&&b.GetVisualDescendants().OfType<TextBlock>().Any(t=>t.Text=="›")&&(ToolTip.GetTip(b) as string)!.Split('\n')[0]=="这里只能查看，不会使用","resets are named: "+AutomationProperties.GetName(b));w.Close();
        }
    }
    static void Analysis(MeterApp app,Action<bool,string> check){
        const string home=@"C:\示例\品牌官网",other=@"C:\示例\只在别处";var now=DateTimeOffset.Now;
        SettledTask Task(string id,string project,int days,string conversation="c")=>new(id,conversation,project,now.AddDays(-days).AddMinutes(-9),now.AddDays(-days).AddMinutes(-1),new(900,0,100),Instruction:Instruction.From("整理"+id));
        ClaudeUsageState Rows(params (string Project,int Days)[] rows)=>new(new(rows.Select(r=>new ClaudeProjectDay(DateOnly.FromDateTime(DateTime.Today).AddDays(-r.Days),r.Project,new(100,100,700,100),3)).ToList(),2,0,0,0),false,now);
        var folder=Directory.CreateTempSubdirectory("looppix-review-");
        try{
            foreach(var tool in new[]{QuotaToolId.Codex,QuotaToolId.Claude}){
                Scenes.Claude(app,"ready");var c=app.Controller;c.ConfigDirValid=_=>true;var claude=tool==QuotaToolId.Claude;
                void Records(params (string Project,int Days)[] rows){if(claude)c.DemoClaudeUsage=Rows(rows);else c.Usage=new(rows.Select((r,i)=>Task("t"+i,r.Project,r.Days)).ToList(),2,0,0,0,0);}
                Records((home,12),(other,0));var a=new AnalysisWindow(app);a.Select(home,null,tool);a.Show();Jobs();
                bool Shown(string title)=>a.GetVisualDescendants().OfType<TextBlock>().Any(t=>t.Text==title&&t.FontSize>=17);
                void Range(int index){By<ComboBox>(a,"usage-range")!.SelectedIndex=index;Jobs();}
                check(Shown("品牌官网")&&Texts(a).Contains("这段时间没有用量")&&!Texts(a).Any(t=>t.StartsWith("0 Token")),tool+" keeps the name of a quiet project: "+string.Join('|',Texts(a)));
                Range(2);check(Shown("品牌官网")&&Texts(a).Any(t=>t.StartsWith("1,000 Token")),tool+" keeps the project over a longer range");
                Range(0);check(Shown("品牌官网")&&Texts(a).Contains("这段时间没有用量"),tool+" and over a shorter one");
                Range(3);check(Shown("品牌官网")&&Texts(a).Any(t=>t.StartsWith("1,000 Token")),tool+" and over all");Range(1);
                a.Refresh();Jobs();check(Shown("品牌官网"),tool+" plain refresh keeps it");
                string[] Left()=>a.GetVisualDescendants().OfType<Button>().Select(b=>AutomationProperties.GetAutomationId(b)??"").Where(i=>i.StartsWith("usage-project-")).Select(i=>i[14..]).ToArray();
                Records((home,12),(other,0),(other+"2",1));a.Refresh();Jobs();check(Left().SequenceEqual(new[]{"",home,other,other+"2"}),tool+" the quiet project comes right below all projects: "+string.Join('|',Left()));
                Range(2);check(Left().Length==4&&Left().Count(i=>i==home)==1,tool+" and only once when it has records");Range(1);
                // Only some of the records can be read for a moment.
                void Part(bool partial){if(claude){var u=c.DemoClaudeUsage!;c.DemoClaudeUsage=u with{Result=u.Result! with{Unreadable=partial?1:0}};}else c.Usage=c.Usage with{Unreadable=partial?1:0};}
                Records((other,0));Part(true);a.Refresh();Jobs();check(Shown("品牌官网")&&Left().Contains(home),tool+" keeps it while only others can be read");
                Records((home,0),(other,0));a.Refresh();Jobs();check(Shown("品牌官网")&&Texts(a).Any(t=>t.StartsWith("1,000 Token")),tool+" and has it when they are back");
                // What cannot be read for a moment is not gone.
                if(claude)c.DemoClaudeUsage=new(Busy:true);else c.Usage=new([],0,0,0,1,0);a.Refresh();Jobs();check(Shown("品牌官网"),tool+" keeps it while records are out of reach");
                Records((other,0));a.Refresh();Jobs();check(Shown("全部项目")&&!Shown("品牌官网"),tool+" gone from all records: back to all projects");
                // Another folder: back to all projects even though this one has the same project.
                Records((home,0),(other,0));a.Select(home,claude?null:"t0",tool);Jobs();check(Shown("品牌官网")&&(claude||By<Button>(a,"usage-detail-close") is not null),tool+" project and details open");
                if(claude)c.SetClaudeConfigDir(folder.FullName);else c.Prefs.RecordsPath=folder.FullName;a.Refresh();Jobs();
                check(Shown("全部项目")&&!Shown("品牌官网")&&By<Button>(a,"usage-detail-close") is null&&a.RankScroll!.Offset.Y==0,tool+" other folder: no project, no details, at the top");
                // The other tool's folder is none of its business.
                a.Select(home,null,tool);Jobs();Records((other,0));Part(true);if(claude)c.SetClaudeConfigDir(folder.FullName+"3");else c.Prefs.RecordsPath=folder.FullName+"3";a.Refresh();Jobs();
                check(Shown("全部项目"),tool+" another folder counts at once, also when only partly readable");Records((home,0),(other,0));
                a.Select(home,null,tool);Jobs();if(claude)c.Prefs.RecordsPath=folder.FullName+"2";else c.SetClaudeConfigDir(folder.FullName);a.Refresh();Jobs();check(Shown("品牌官网"),tool+" ignores the other tool's folder");a.Close();
            }
            // The window is open for one tool; a project or task of the other one is chosen the first time.
            {
                Scenes.Claude(app,"ready");var c=app.Controller;c.DemoClaudeUsage=Rows((home,0),(other,0));c.Usage=new([Task("t0",home,0),Task("t1",other,0)],2,0,0,0,0);
                bool Shown(string title)=>app.Analysis!.GetVisualDescendants().OfType<TextBlock>().Any(t=>t.Text==title&&t.FontSize>=17);
                app.ShowAnalysis(tool:QuotaToolId.Codex);Jobs();app.ShowAnalysis(home,tool:QuotaToolId.Claude);Jobs();check(app.Analysis!.Tool==QuotaToolId.Claude&&Shown("品牌官网"),"a Claude project at the first click");
                app.ShowAnalysis(other,tool:QuotaToolId.Codex);Jobs();check(app.Analysis!.Tool==QuotaToolId.Codex&&Shown("只在别处"),"a Codex project too");
                app.ShowAnalysis(tool:QuotaToolId.Claude);Jobs();app.ShowAnalysis(null,"t0",QuotaToolId.Codex);Jobs();check(Shown("全部项目")&&By<Button>(app.Analysis!,"usage-detail-close") is not null,"and a task");
                app.Analysis!.Close();Jobs();
            }
            // Scrolled down in one folder, at the top in the next.
            Scenes.Claude(app,"ready");var x=app.Controller;x.ConfigDirValid=_=>true;x.DemoClaudeUsage=Demo.ClaudeUse("ready");var s=new AnalysisWindow(app);s.Select(null,null,QuotaToolId.Claude);s.Show();Jobs();
            s.RankScroll!.Offset=new Vector(0,90);Jobs();s.Refresh();Jobs();check(s.RankScroll!.Offset.Y>0,"a refresh keeps the place");x.SetClaudeConfigDir(folder.FullName);s.Refresh();Jobs();check(s.RankScroll!.Offset.Y==0,"another folder starts at the top");s.Close();
        }finally{folder.Delete(true);}
        // Folders that would name the user or a drive keep their neutral names, also as a quiet project; tasks keep their titles.
        foreach(var (path,name) in new[]{(@"C:\Users\example","用户目录"),(@"D:\","磁盘根目录")})foreach(var tool in new[]{QuotaToolId.Codex,QuotaToolId.Claude}){
            Scenes.Claude(app,"ready");var c=app.Controller;c.Usage=new([Task("t",path,12) with{Instruction=Instruction.From("You are working inside Orca, made up.\n=== TASK ===\n整理示例相册")},Task("u",other,0)],2,0,0,0,0);c.DemoClaudeUsage=Rows((path,12),(other,0));
            var a=new AnalysisWindow(app);a.Select(path,null,tool);a.Show();Jobs();check(Texts(a).Count(t=>t==name)==2&&Texts(a).Contains("这段时间没有用量")&&!Texts(a).Any(t=>t.Contains("example")||t.Contains(@"D:\")),tool+" neutral name of a quiet project: "+name);
            By<ComboBox>(a,"usage-range")!.SelectedIndex=2;Jobs();check(Texts(a).Contains(name)&&(tool==QuotaToolId.Claude||Texts(a).Any(t=>t.EndsWith("   整理示例相册"))),tool+" and with its task");a.Close();
        }
        // Subtitle by mode, words for finished and running, and conversations started by Orca.
        Scenes.Fresh(app);var m=app.Controller;var intro=Instruction.From("You are working inside Orca, made up.\n=== TASK ===\n整理示例相册")!;
        m.Usage=new([Task("a",home,0,"known"),Task("b",home,0,"orca") with{Instruction=intro},Task("d",home,0,"orca") with{Started=now.AddMinutes(-2)},Task("e",home,0,"blank") with{Instruction=new(OrcaTask.Unknown,false)}],1,2,0,0,0);
        m.Titles["known"]="示例对话";m.Titles["orca"]=m.Titles["blank"]=OrcaTask.Unknown;var w2=new AnalysisWindow(app);w2.Select(null,null);w2.Show();Jobs();
        check(Texts(w2).Contains("按每次具体任务查看 Token")&&Texts(w2).Any(t=>t.EndsWith("4 次任务已结束"))&&Texts(w2).Contains("2 个任务还在进行")&&!Texts(w2).Any(t=>t.Contains("结算")),"by task");
        var time="Orca 任务 · "+m.Usage.Tasks[3].Started.ToLocalTime().ToString("M月d日 HH:mm");check(Texts(w2).Any(t=>t.EndsWith("   整理示例相册"))&&Texts(w2).Any(t=>t.EndsWith("   "+time)),"tasks sent by Orca can be told apart");
        Click(By<Button>(w2,"usage-by-conversation")!);check(Texts(w2).Contains("按每个对话查看 Token")&&!Texts(w2).Contains("按每次具体任务查看 Token"),"by conversation");
        check(new[]{"示例对话","整理示例相册",time}.All(n=>Texts(w2).Any(t=>t.EndsWith("   "+n))),"conversations too: "+string.Join('|',Texts(w2)));w2.Close();
    }
}
