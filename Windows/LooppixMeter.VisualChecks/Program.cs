using Avalonia;
using Avalonia.Controls;
using Avalonia.Headless;
using Avalonia.Media.Imaging;
using Avalonia.Styling;
using Avalonia.Threading;
using Avalonia.VisualTree;
using Avalonia.LogicalTree;
using Avalonia.Automation;
using Avalonia.Input;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Platform;
using LooppixMeter.Core;
using LooppixMeter.Desktop;
using System.Text.Json;
LooppixMeter.Desktop.Program.VisualTesting=true;
// Opt-in local smoke test only. Demo services, no single-instance signal, settings, registry or network.
if(args is ["--test-balloon" or "--simulate-balloon-click"]&&OperatingSystem.IsWindows()){
    [System.Runtime.InteropServices.DllImport("user32.dll")]
    static extern nint SendMessageW(nint window,uint msg,nuint wParam,nint lParam);
    bool passed=false;
    AppBuilder.Configure<MeterApp>().UsePlatformDetect().AfterSetup(builder=>{
        Dispatcher.UIThread.Post(async ()=>{
            var demo=(MeterApp)builder.Instance!;
            demo.Panel?.Hide();
            var target=demo.NotificationTarget();
            if(target==null){Console.WriteLine("No notification target");demo.Exit();return;}
            if(args[0]=="--simulate-balloon-click"){
                Console.WriteLine("Synthetic NIN_BALLOONUSERCLICK, no notification");
                SendMessageW(target.hwnd,target.message,target.iconId,0x405);
            }else{
                var sent=demo.SendNotice(new("测试 · Looppix 额度提醒","测试通知，点一下打开预览面板。"));
                Console.WriteLine($"Shell accepted={sent}");
                if(!sent){demo.Exit();return;}
            }
            for(int i=0;i<120&&!target.Clicked;i++)await Task.Delay(100);
            passed=target.Clicked&&demo.Panel?.IsVisible==true;
            Console.WriteLine($"NIN_BALLOONSHOW={target.Shown} click={target.Clicked} panel={demo.Panel?.IsVisible}");
            demo.Exit();
        });
    }).StartWithClassicDesktopLifetime([],ShutdownMode.OnExplicitShutdown);
    return passed?0:1;
}
if(args is ["--test-clipboard"]&&OperatingSystem.IsWindows())return IsolatedClipboard.Run();
AppBuilder.Configure<MeterApp>().UseHeadless(new AvaloniaHeadlessPlatformOptions{UseHeadlessDrawing=false}).UseSkia().SetupWithoutStarting();
string? Option(string name){var at=Array.IndexOf(args,name);return at>=0&&at+1<args.Length?args[at+1]:null;}
var langArg=Option("--lang")??"zh-Hans";
var runLang=I18n.ParseExplicit(langArg)??throw new ArgumentException("Unknown --lang "+langArg+" (expected zh-Hans, zh-Hant, or en)");
I18n.SystemTagProvider=()=>langArg;I18n.Current=runLang;
var app=(MeterApp)Application.Current!;app.PrepareVisualCheck();
// --theme light|dark, --size small|standard|large|extraLarge and --lang zh-Hans|zh-Hant|en render one part, so the parts can run side by side; --owner <folder> exports the review images only.
if(Option("--owner") is {} ownerFolder)return OwnerPreview.Export(app,Path.GetFullPath(ownerFolder));
if(Option("--update-shots") is {} shotFolder)return OwnerPreview.ExportUpdates(app,Path.GetFullPath(shotFolder));
if(Option("--claude-shots") is {} claudeFolder)return OwnerPreview.ExportClaude(app,Path.GetFullPath(claudeFolder));
if(Option("--page-shots") is {} pageFolder)return OwnerPreview.ExportPages(app,Path.GetFullPath(pageFolder));
if(Option("--scene-shots") is {} sceneFolder)return OwnerPreview.ExportScenes(app,Path.GetFullPath(sceneFolder),Option("--only")??"");
if(Option("--usage-shots") is {} usageFolder)return OwnerPreview.ExportUsage(app,Path.GetFullPath(usageFolder));
if(Option("--purity-shots") is {} purityFolder)return OwnerPreview.ExportPurity(app,Path.GetFullPath(purityFolder));
var onlyTheme=Option("--theme");var onlySize=Option("--size");
string? PositionalFolder(){
 for(var i=0;i<args.Length;i++){
  if(args[i].StartsWith("--")){if(args[i] is "--theme" or "--size" or "--lang" or "--only" or "--owner" or "--update-shots" or "--claude-shots" or "--page-shots" or "--scene-shots" or "--usage-shots" or "--purity-shots")i++;continue;}
  return args[i];
 }
 return null;
}
var folder=Path.GetFullPath(PositionalFolder()??"Windows/Docs/previews");Directory.CreateDirectory(folder);
var metrics=new Dictionary<string,object>();int checks=0;
var current=@"C:\工具 目录\LooppixMeter.exe";
var errors=new List<string>();
void Check(bool ok,string name){checks++;if(!ok)errors.Add(name);}
var service=app.Controller.Service;var sample=service.Snapshot;
if(runLang==AppLanguage.ZhHans){
ClaudeUsageControllerChecks.Run(Check);
ClaudeUsageControllerChecks.PausePersistence(Check);
Scenes.Claude(app,"ready");
ClaudeUsageControllerChecks.RefreshDuringSwitch(app,Check);
app.PrepareVisualCheck();
Check(Startup.Matches("\""+current.ToUpperInvariant()+"\"",current),"quoted current startup path");
Check(!Startup.Matches(@"""D:\Old\LooppixMeter.exe""",current),"stale startup path");
Check(!Startup.Matches("\""+current+"\" --preview",current),"startup extra arguments");
Check(!Startup.Matches(null,current)&&!Startup.Matches("",current),"startup absent");
service=app.Controller.Service;sample=service.Snapshot;
Check(sample?.Tightest?.Remaining==72&&service.State==sample.State,"preview tray shares demo quota");
Check(app.Controller.TrayTool?.Id==QuotaToolId.Antigravity&&app.Controller.TrayState==MeterState.Yellow&&app.TrayTip.Contains("Codex：72.0% 剩余")&&app.TrayTip.Contains("Antigravity：46.0% 剩余"),"tray follows lowest tool and lists both");
app.Controller.Prefs.ShowPercentage=true;Check(app.TrayNumber==46,"tray number follows lowest tool");app.Controller.Prefs.ShowPercentage=false;
{
 var demoController=new MeterController(true);
 Check(!demoController.ClaudeVisible&&demoController.Tools.All(t=>t.Id!=QuotaToolId.Claude),"Claude preview hidden by default");
 demoController.SetClaudeEnabled(true);
 Check(!demoController.ClaudeVisible,"Claude missing without manual path hidden");
 demoController.SetClaudePath("mock.exe");
 Check(demoController.ClaudeVisible&&demoController.Claude.State==MeterState.Missing,"Claude selected missing path stays visible");
 Check(!demoController.SetClaudeConfigDir("relative")&&demoController.Prefs.ClaudeConfigDir==null,"Claude rejects invalid config");
 demoController.RefreshAll(manual:true).GetAwaiter().GetResult();
 Check(!demoController.Claude.Busy&&demoController.Claude.Snapshot==null,"Claude preview cannot launch CLI");
 demoController.DisposeAsync().AsTask().GetAwaiter().GetResult();
}
{
 var at=(DateTimeOffset)DateTime.Today.AddHours(17);
 var window=new QuotaWindow("session","Claude","Claude",20,300,at.AddMinutes(130));
 var alert=new QuotaAlert(QuotaToolId.Claude,window,QuotaAlertKind.Low,new(at,at.AddMinutes(40),.5));
 var critical=alert with{Window=window with{Remaining=5},Kind=QuotaAlertKind.Critical};
 Check(QuotaNotice.Format([alert],at)==new QuotaNotice("Claude 5 小时额度剩 20%","照现在的速度，约 40 分钟后用完。今天 19:10 重置。"),"quota low notice");
 Check(QuotaNotice.Format([critical],at)==new QuotaNotice("Claude 5 小时额度剩 5%","快用完了。今天 19:10 重置。"),"quota critical notice");
 Check(QuotaNotice.Format([alert with{Kind=QuotaAlertKind.Recovered}],at)==new QuotaNotice("Claude 5 小时额度已恢复","现在可以继续用了。"),"quota restored notice");
 foreach(var (minutes,text) in new[]{(.2,"约 1 分钟后用完"),(39.4,"约 40 分钟后用完"),(59,"约 59 分钟后用完"),(59.5,"约 1 小时后用完"),(74,"约 1 小时后用完"),(75,"约 1.5 小时后用完"),(100,"约 1.5 小时后用完"),(120,"约 2 小时后用完"),(299,"约 5 小时后用完")})
  Check(QuotaNotice.RunsOut(at.AddMinutes(minutes),at)==text,$"forecast wording {minutes}");
 Check(QuotaNotice.Format([alert with{Estimate=new(at,at.AddMinutes(95),.2)}],at).Body=="照现在的速度，约 1.5 小时后用完。今天 19:10 重置。","notice uses the forecast wording");
 Check(QuotaNotice.Format([alert with{Window=new("w","Model A","Model A",20,10080,null)}],at).Title=="Claude Model A 每周额度剩 20%"&&QuotaNotice.Format([alert with{Window=new("w","all models","all models",20,10080,null)}],at).Title=="Claude 每周额度剩 20%","notice names other weekly groups only");
 Check(QuotaNotice.Format([alert,critical],at).Body.Split('\n').Length==2,"quota combined notice");
}
Check(TrayNotifications.Limit(new string('a',61)+"🌱ab",63)==new string('a',61)+"…","tray notice limit preserves UTF-16");
Check(!app.SendNotice(new("测试","测试")),"no tray fails silently");
Interactions();
LanguageSwitching();
if(errors.Count!=0){Console.Error.WriteLine("FAIL: "+string.Join(", ",errors));return 1;}
if(!service.Refresh(opened:true).IsCompletedSuccessfully||!service.Refresh(manual:true).IsCompletedSuccessfully)throw new Exception("Preview queued a quota read");
service.Network(false);service.Sleep();service.Network(true);service.Wake();service.Reconnect();
if(service.Busy||!ReferenceEquals(sample,service.Snapshot)||service.State!=sample!.State)throw new Exception("Preview refresh escaped demo");
checks++;
}else{
 NoticeLimits();
}
void Render(Window window,string name,Action<Window>? inspect=null){window.Show();Dispatcher.UIThread.RunJobs();if(window is SettingsWindow&&name.Contains("settings-tools")){window.GetVisualDescendants().OfType<ScrollViewer>().First().ScrollToEnd();Dispatcher.UIThread.RunJobs();}if(window is SettingsWindow&&name.Contains("settings-full"))Scenes.Stretch(window);AvaloniaHeadlessPlatform.ForceRenderTimerTick(5);Dispatcher.UIThread.RunJobs();using var bitmap=window.CaptureRenderedFrame()??throw new Exception("No render "+name);bitmap.Save(Path.Combine(folder,name+".png"),PngBitmapEncoderOptions.Default);var text=window.GetVisualDescendants().OfType<TextBlock>().ToArray();var bad=text.Where(x=>x.Text?.Length>0&&(!double.IsFinite(x.Bounds.Width)||!double.IsFinite(x.Bounds.Height))).Count();if(bad>0)throw new Exception("Invalid text bounds "+name);metrics[name]=new{window.Width,window.Height,ActualWidth=window.Bounds.Width,ActualHeight=window.Bounds.Height,text=text.Length};checks++;inspect?.Invoke(window);window.Close();Dispatcher.UIThread.RunJobs();}
foreach(var amount in new[]{0d,34.9,35d,65d,65.1,100d}){if(Brand.TrayText(amount,"#199A61").Width>21)throw new Exception("Tray percentage clipped "+amount);checks++;}
double? agyHeight=null;
foreach(var theme in new[]{"light","dark"}.Where(x=>onlyTheme is null||x==onlyTheme)){
 app.Controller.Prefs.UsagePalette="green";app.Controller.Prefs.CustomColors=LooppixMeter.Core.Palette.GreenLight.ToArray();app.Controller.Prefs.Theme=theme;app.ApplyTheme();Dispatcher.UIThread.RunJobs();
 app.ShowPanel();Dispatcher.UIThread.RunJobs();var first=app.Panel;Check(first?.IsVisible==true,"panel opens");first!.Close();Dispatcher.UIThread.RunJobs();app.ShowPanel();Dispatcher.UIThread.RunJobs();Check(app.Panel is {IsVisible:true} second&&second!=first,"panel opens again after Alt+F4");app.Panel!.Close();Dispatcher.UIThread.RunJobs();
 foreach(var size in new[]{"small","standard","large","extraLarge"}.Where(x=>onlySize is null||x==onlySize)){app.Controller.Prefs.FontSize=size;app.Controller.Prefs.Background="solid";var panel=new MeterWindow(app);panel.Refresh();Render(panel,theme+"-main-"+size,w=>{foreach(var problem in Layout.Problems(w))errors.Add(theme+"-main-"+size+": "+problem);checks++;});if(Math.Abs(panel.Bounds.Width-340)>1)throw new Exception("Panel width changed");checks++;var analysis=new AnalysisWindow(app);analysis.Select(null,null);Render(analysis,theme+"-analysis-"+size,w=>{foreach(var problem in Layout.Problems(w))errors.Add(theme+"-analysis-"+size+": "+problem);checks++;});Render(new SettingsWindow(app),theme+"-settings-"+size,w=>{foreach(var problem in Layout.Problems(w))errors.Add(theme+"-settings-"+size+": "+problem);checks++;});
  foreach(var (name,open) in Scenes.All(app)){var window=open();Render(window,theme+"-"+name+"-"+size,w=>{
   // Five lines at the largest text are taller than the simulated screen: looked at from both ends. SmallScreen checks that all of it can be reached.
   var tall=name.StartsWith("purity-compare-");foreach(var problem in Layout.Problems(w,tall))errors.Add(theme+"-"+name+"-"+size+": "+problem);
   if(tall){w.GetVisualDescendants().OfType<ScrollViewer>().First().ScrollToEnd();Dispatcher.UIThread.RunJobs();AvaloniaHeadlessPlatform.ForceRenderTimerTick(3);foreach(var problem in Layout.Problems(w,true))errors.Add(theme+"-"+name+"-"+size+" end: "+problem);checks++;}
   checks++;if(runLang==AppLanguage.ZhHans&&name.StartsWith("purity-"))Score(w,theme+"-"+name+"-"+size);});if(name=="antigravity"&&Math.Abs(window.Bounds.Height-(agyHeight??=window.Bounds.Height))>1)errors.Add("Panel height changes with font size "+size);if(window is MeterWindow&&Math.Abs(window.Bounds.Width-340)>1)errors.Add("Panel width changed "+name);}
  SmallScreen(theme+"-"+size);ThreeTools(theme+"-"+size);Heights(theme+"-"+size);Notice(theme+"-"+size);TopOfSettings(theme+"-"+size);
  if(size=="extraLarge")foreach(var background in new[]{"translucent","frosted"}){app.Controller.Prefs.Background=background;foreach(var name in new[]{"antigravity","purity-high","purity-mixed","settings-full"}){var tag=theme+"-"+name+"-"+background;Render(Scenes.All(app).First(x=>x.Name==name).Open(),tag,w=>{foreach(var problem in Layout.Problems(w))errors.Add(tag+": "+problem);checks++;});}app.Controller.Prefs.Background="solid";}
  Appearance(theme,size);}
 app.Controller.Prefs.FontSize="standard";var editorOwner=new SettingsWindow(app);Render(editorOwner.CreateColorEditor(I18n.F("settings.appearance.tokenColorTitle",("n",1)),LooppixMeter.Core.Palette.Colors(app.Controller.Prefs,theme=="dark")[0],_=>{}),theme+"-color-editor");
 foreach(var palette in new[]{"green","colorful","custom"}){app.Controller.Prefs.UsagePalette=palette;app.Controller.Prefs.CustomColors=["#D8583B","#5278D4","#329C86","#C28A2F"];var panel=new MeterWindow(app);panel.Refresh();Render(panel,theme+"-palette-"+palette);var analysis=new AnalysisWindow(app);analysis.Select(null,"sample0");Render(analysis,theme+"-analysis-palette-"+palette);}
 // Weekly card export layout check in the active language for both dark and light.
 {var use=Demo.ClaudeUse("partial").Result!;var tasks=Demo.Weekly();
  foreach(var (label,r) in new[]{("all",WeeklyReportBuilder.Build(use,tasks).Report!),("claude",WeeklyReportBuilder.Build(use,null).Report!),("codex",WeeklyReportBuilder.Build(null,tasks).Report!)}) {
   var host=new Window{Width=1080,Height=1350,SizeToContent=SizeToContent.Manual,Content=WeeklyCard.Build(r with{CachedSharePercent=100},theme=="dark")};host.Show();Dispatcher.UIThread.RunJobs();AvaloniaHeadlessPlatform.ForceRenderTimerTick(3);Dispatcher.UIThread.RunJobs();
   foreach(var problem in Layout.Problems(host))errors.Add($"{theme}-weekly-card-{label}: {problem}");checks++;host.Close();Dispatcher.UIThread.RunJobs();
  }
 }
}
app.Controller.Prefs.FontSize="standard";var liveAnalysis=new AnalysisWindow(app);liveAnalysis.Select(null,null);liveAnalysis.Show();Dispatcher.UIThread.RunJobs();AvaloniaHeadlessPlatform.ForceRenderTimerTick(3);Dispatcher.UIThread.RunJobs();liveAnalysis.RankScroll!.Offset=new Vector(0,100);Dispatcher.UIThread.RunJobs();var beforeOffset=liveAnalysis.RankScroll.Offset.Y;liveAnalysis.Refresh();Dispatcher.UIThread.RunJobs();AvaloniaHeadlessPlatform.ForceRenderTimerTick(3);Dispatcher.UIThread.RunJobs();if(beforeOffset<90||Math.Abs(liveAnalysis.RankScroll!.Offset.Y-beforeOffset)>1)throw new Exception("Background refresh loses analysis scroll position");checks++;liveAnalysis.Close();
// Last, because it shuts the simulated app down.
{var w=new SettingsWindow(app);w.Show();Dispatcher.UIThread.RunJobs();var exit=w.GetVisualDescendants().OfType<Button>().First(b=>AutomationProperties.GetAutomationId(b)=="app-exit");Check(!app.Exiting,"app still running");exit.RaiseEvent(new Avalonia.Interactivity.RoutedEventArgs(Button.ClickEvent));Check(app.Exiting,"exit in settings closes the app");w.Close();}
if(errors.Count!=0){Console.Error.WriteLine("FAIL: "+errors.Count+"\n"+string.Join("\n",errors.Take(60)));return 1;}
File.WriteAllText(Path.Combine(folder,string.Join("-",new[]{"metrics",onlyTheme,onlySize}.OfType<string>())+".json"),JsonSerializer.Serialize(metrics,new JsonSerializerOptions{WriteIndented=true}));Console.WriteLine($"PASS: {checks} visual/layout checks; {metrics.Count} rendered windows");return 0;

// What each state must show: grade, number and steps for a scored current result only, every site in one sentence, old values marked as old.
void Score(Window w,string tag){
 void Expect(bool ok,string what){checks++;if(!ok)errors.Add(tag+": "+what);}
 // The comparison below the result has checks of its own; here only the result counts.
 var purity=app.Controller.Purity;var texts=w.GetVisualDescendants().OfType<TextBlock>().Where(t=>t.IsEffectivelyVisible&&!Scenes.Compared(t)).ToArray();var dark=app.Dark;
 TextBlock? Id(string id)=>texts.FirstOrDefault(t=>AutomationProperties.GetAutomationId(t)==id);bool Says(string text)=>texts.Any(t=>t.Text==text);
 string Name(Control c)=>Avalonia.Automation.Peers.ControlAutomationPeer.CreatePeerForElement(c).GetName();Color Ink(TextBlock t)=>((ISolidColorBrush)t.Foreground!).Color;Color Grade(PurityGrade g)=>Color.Parse(MeterWindow.GradeColor(g,dark));
 Rect Box(Visual v)=>new Rect(v.Bounds.Size).TransformToAABB(v.TransformToVisual(w)!.Value);
 var number=Id("purity-score");var grade=Id("purity-grade");var steps=w.GetVisualDescendants().OfType<Grid>().FirstOrDefault(g=>AutomationProperties.GetAutomationId(g)=="purity-steps");
 var r=purity.Result;var current=r is not null&&!purity.ResultIsPrevious;var score=r?.Score;var old=r is not null&&!current&&purity.State!=PurityState.Checking;var spoken=w.GetVisualDescendants().OfType<Spoken>().Where(s=>!Scenes.Compared(s)).ToArray();var names=spoken.Select(Name).ToArray();
 foreach(var s in spoken){var peer=Avalonia.Automation.Peers.ControlAutomationPeer.CreatePeerForElement(s);Expect(peer.GetName().Length>0&&peer.GetChildren().Count==0&&peer.IsControlElement(),"read out as one sentence: "+peer.GetName());}
 Expect(Says("纯净度")==(old&&score is not null)&&Says("参考等级")==old&&Says("上次结果")==old,"grade row, score row and heading only for a previous result");
 Expect(!Says("数值未知")&&!Says("网站风险分")&&!Says("查看详情")&&!Says("收起详情")&&!Says("特别行政区"),"no placeholder score, raw risk score or folding");
 Expect(w.GetVisualDescendants().OfType<Button>().Any(b=>AutomationProperties.GetAutomationId(b)=="purity-settings")==(purity.State is PurityState.NeedsKey or PurityState.InvalidKey or PurityState.QuotaExhausted or PurityState.KeyUnreadable),"settings button when a key helps");
 if(current&&purity.State!=PurityState.Ready)Expect(Says("无法判断")&&texts.Any(t=>t.Text!.StartsWith(PurityText.Title(purity.State)+"。")),"lookup error keeps the fresh sites and names the reason");
 if(r is null&&purity.State!=PurityState.Checking){Expect(number is null&&grade is null&&steps is null&&spoken.Length==0&&!Says("6 个 AI 网站"),"nothing to show yet");return;}
 if(purity.State==PurityState.Checking){Running(w,texts,names,Expect);return;}
 if(r!.ExitCount==0)Expect(!Says("线路类型")&&!Says("出口地址")&&!Says("WARP"),"no line card without an exit");
 else foreach(var label in new[]{"线路类型","出口地区","VPN / 代理","Tor / 滥用记录","WARP","出口地址"})Expect(Says(label),"row "+label);
 // The region row: always country and support, at most two lines, the whole text read out and in the tooltip once shortened.
 if(r.ExitCount>0&&Id("purity-region") is {} region){
  var full=PurityText.Region(r);var place=PurityText.Place(r);var cut=region.Text!=full;
  Expect(names.Contains("出口地区，"+full)&&(cut?ToolTip.GetTip(region) as string==full:ToolTip.GetTip(region) is null),"region is read out in full: "+full);
  Expect(!cut||place is not null&&region.Text!.StartsWith(r.Country+" · "+place[..3])&&region.Text.EndsWith("… · "+(r.Supported==false?"不支持":"支持")),"only the place is shortened: "+region.Text);
  Expect(place is null||region.TextLayout.TextLines.Count<=2,"region takes two lines at most: "+region.Text);
  Expect(texts.Count(t=>t.Text!.Contains("城市只供参考"))==1,"city is marked as reference only");
  if(tag.Contains("purity-city-"))Expect(cut==tag.Contains("-city-long"),"only the long city is shortened");
 }else Expect(r.ExitCount==0,"region row missing");
 // The site card.
 var summary=Id("purity-summary")!;Expect(r.Sites.Count==6&&r.Sites.All(x=>Says(x.Name))&&summary.Text==PurityText.SiteSummary(r)&&Says(current?"6 个 AI 网站":"6 个 AI 网站 · 上次"),"site card");
 foreach(var site in r.Sites)Expect(names.Contains((current?"":"上次，")+PurityText.SiteSpoken(site)),"site sentence "+site.Name);
 var silent=r.Sites.Count(x=>x.Status==PuritySiteStatus.Silent);Expect((summary.Text=="出口一致")==(silent==0&&r.ExitCount==1)&&(silent==0||summary.Text!.Contains("无响应")),"summary is honest: "+summary.Text);
 if(!current){
  Expect(number is null&&grade is null&&steps is null,"old result has no large grade, score or steps");
  Expect(!texts.Any(t=>MeterWindow.GradeSteps.Any(g=>Ink(t)==Grade(g))),"old values carry no verdict colours");return;
 }
 Expect(Ink(summary)==Grade(r.AllSitesConsistent?PurityGrade.APlus:r.ExitCount==0?PurityGrade.F:PurityGrade.B),"summary colour");
 foreach(var site in r.Sites){
  var siteRow=spoken.FirstOrDefault(s=>Name(s)==PurityText.SiteSpoken(site));
  if(siteRow is not null){
   var sitePlace=siteRow.GetVisualDescendants().OfType<TextBlock>().Last();
   var expectedColor=site.Status switch{PuritySiteStatus.UnsupportedRegion=>Grade(PurityGrade.F),PuritySiteStatus.DifferentExit or PuritySiteStatus.Silent=>Grade(PurityGrade.B),_=>Color.Parse(Ui.Ink(dark))};
   Expect(Ink(sitePlace)==expectedColor,"site colour "+site.Name+" "+site.Status);
  }
 }
 foreach(var (bad,text,g) in new[]{(r.Supported==false,Id("purity-region")?.Text??PurityText.Region(r),PurityGrade.F),(r.VpnOrProxy==true,PurityText.VpnProxy(r),PurityGrade.C),(r.Tor==true||r.Compromised==true,PurityText.TorAbuse(r),PurityGrade.F),(r.Datacenter&&r.ExitCount==1,PurityText.Line(r),PurityGrade.C),(r.Attacked,"最近有",PurityGrade.B),(r.Warp==true,"已开启",PurityGrade.B)})
  if(bad)Expect(texts.Any(t=>t.Text==text&&Ink(t)==Grade(g)),"problem marked by words and colour: "+text);
 // Every reason that counts is on screen, a cap only when it is the score.
 if(score is not null&&r.ExitCount>0){
  Expect(r.Deductions.All(d=>texts.Any(t=>t.Text!.Contains($"（−{d.Points}）")))&&texts.Any(t=>t.Text!.Contains("（最高 "))==(r.Cap is not null)&&(r.Cap is not {} cap||score==cap.Max&&texts.Any(t=>t.Text!.EndsWith($"（最高 {cap.Max}）"+(cap.Max==PurityEvaluator.UnconfirmedMax?"，这不代表线路有问题":"")))),"reasons on screen");
  Expect(Says("攻击记录")==r.Attacked,"attack row only with a record");
 }
 // Missing answers are named first, next to the reasons, on screen and read out.
 if(score is not null&&silent is >0 and <6)Expect(texts.Any(t=>t.Text!.StartsWith($"有 {silent} 个网站没响应，结果可能不完整"))&&!Says("没有发现问题")&&r.Deductions.All(d=>texts.Any(t=>t.Text!.Contains($"（−{d.Points}）"))),"partial result says so");
 if(score is null){Expect(number is null&&grade is null&&steps is null&&Says("无法判断"),"no score, grade or steps without the marks");return;}
 if(number is null||grade is null||steps is null){Expect(false,"grade, score or steps missing");return;}
 if(r.ExitCount==0)Expect(Says("出口无响应，请检查网络或节点")&&score==20&&grade.Text=="F"&&!Says("没查到"),"no responses");
 var (a,b)=(Box(grade),Box(number));
 Expect(number.Text==score.ToString()&&grade.Text==PurityText.GradeTitle(r.Grade)&&grade.FontSize>number.FontSize,"score "+number.Text);
 Expect(Ink(number)==Grade(r.Grade)&&Ink(grade)==Grade(r.Grade),"grade and score share the grade colour");
 Expect(b.X>a.Right+4&&Math.Abs((a.Y+grade.TextLayout.Baseline)-(b.Y+number.TextLayout.Baseline))<=1.5,$"score sits on the grade line, {a.Y+grade.TextLayout.Baseline:F1} / {b.Y+number.TextLayout.Baseline:F1}");
 Expect(names.Contains($"纯净等级 {grade.Text}。{PurityText.ScoreSpoken(score)}")&&names.Contains(PurityText.ResultSpoken(r)),"grade, score and reasons are read out");
 // Six different colours, one of them full strength with a bold letter, all visible as rendered.
 var labels=steps.GetVisualDescendants().OfType<TextBlock>().ToArray();var bars=steps.GetVisualDescendants().OfType<Border>().ToArray();var at=Array.IndexOf(MeterWindow.GradeSteps,r.Grade);
 Expect(labels.Select(t=>t.Text).SequenceEqual(["F","D","C","B","A","A+"])&&bars.Select(x=>((ISolidColorBrush)x.Background!).Color).Distinct().Count()==6,"six steps in six colours");
 Expect(bars.Select((x,i)=>x.Opacity==1==(i==at)).All(x=>x)&&labels.Select((t,i)=>t.FontWeight==FontWeight.Bold==(i==at)).All(x=>x),"only the current step stands out, also by weight");
 using var shot=w.CaptureRenderedFrame()!;var back=Color.Parse(Ui.Surface(dark));var lit=Box(bars[at]).Center;
 if(app.Controller.Prefs.Background=="solid")Expect(Layout.Contrast(Pixels.At(shot,lit.X,lit.Y),back)>=3&&bars.Where((_,i)=>i!=at).All(x=>Pixels.At(shot,Box(x).Center.X,Box(x).Center.Y)!=back),"steps are visible as rendered");
}
// A running check: six rows from the progress only, nothing of an older result and no verdict of any kind.
void Running(Window w,TextBlock[] texts,string[] names,Action<bool,string> expect){
 var steps=app.Controller.Purity.Progress!;bool Says(string t)=>texts.Any(x=>x.Text==t);
 var done=steps.Count(s=>s.State!=PurityStepState.Waiting);
 expect(Says(PurityText.CheckingTitle(steps))&&Says("检测中…")&&Says("6 个 AI 网站")&&Says($"{done} / 6 已完成")&&names.Contains($"6 个 AI 网站，已完成 {done} 个"),"running headline and count");
 expect(steps.All(s=>Says(s.Name)&&names.Contains(PurityText.StepSpoken(s)))&&texts.Count(t=>t.Text=="等待中")==6-done&&texts.Count(t=>t.Text=="无响应")==steps.Count(s=>s.State==PurityStepState.Silent),"running rows");
 expect(!texts.Any(t=>t.Text is "一致" or "出口一致" or "出口不同" or "不支持地区" or "纯净等级" or "参考等级" or "上次结果" or "线路类型" or "出口地址"||t.Text!.Contains("个一致")||t.Text.Contains("•••"))&&names.Length==7,"no verdict, address or old cards while running");
 var live=w.GetVisualDescendants().OfType<Control>().Where(c=>AutomationProperties.GetLiveSetting(c)!=AutomationLiveSetting.Off).ToArray();
 expect(live.Length==1&&live[0] is TextBlock{Text:{} title}&&title==PurityText.CheckingTitle(steps),"only the headline is announced");
}
// Sites arriving in an open panel: rows change in place, focus and scrolling stay, cancelled checks leave nothing behind.
void RunningCheck(){
 void Jobs(){Dispatcher.UIThread.RunJobs();AvaloniaHeadlessPlatform.ForceRenderTimerTick(3);Dispatcher.UIThread.RunJobs();}
 foreach(var end in new[]{"finish","wake","offline","key","address"}){
  app.PrepareVisualCheck();var c=app.Controller;Scenes.Run(app,PurityState.Ready,Demo.Purity(PurityGrade.C));
  var w=new MeterWindow(app);w.OpenPurity();w.Show();w.MaxHeight=230;Jobs();
  string[] Texts()=>w.GetVisualDescendants().OfType<TextBlock>().Where(t=>t.IsEffectivelyVisible&&!Scenes.Compared(t)).Select(t=>t.Text??"").ToArray();
  T By<T>(string id) where T:Control=>w.GetVisualDescendants().OfType<T>().First(b=>AutomationProperties.GetAutomationId(b)==id);
  var hold=new TaskCompletionSource<(PurityState,PurityResult?)>();c.DemoReport=null;c.DemoCheck=()=>hold.Task;_=c.CheckPurityAsync();Scenes.Until(()=>c.DemoReport is not null);w.Refresh();Jobs();var report=c.DemoReport!;
  Check(Texts().Count(t=>t=="等待中")==6&&!Texts().Contains("上次结果")&&!Texts().Contains("C"),"running check hides the old result");
  By<Button>("purity-back").Focus(NavigationMethod.Tab);var view=w.GetVisualDescendants().OfType<ScrollViewer>().First();view.Offset=new Vector(0,60);Jobs();
  var root=w.Content;var headline=w.GetVisualDescendants().OfType<TextBlock>().First(t=>t.Text=="正在检测");var spokenChanges=0;headline.PropertyChanged+=(_,e)=>{if(e.Property==TextBlock.TextProperty)spokenChanges++;};
  var sample=Demo.PurityScene("partial").Result!.Sites;var place=view.Offset.Y;
  foreach(var i in new[]{4,0,1}){var step=Demo.Step(sample[i]);var worker=System.Threading.Tasks.Task.Run(()=>report(step));worker.Wait();Jobs();}
  Check(Texts().Count(t=>t=="等待中")==3&&Texts().Contains("3 / 6 已完成")&&Texts().Contains("105 ms")&&spokenChanges==0,"three sites arrived from a worker thread without an announcement");
  Check(ReferenceEquals(root,w.Content)&&By<Button>("purity-back").IsFocused&&place>0&&Math.Abs(view.Offset.Y-place)<=.5,$"progress keeps rows, focus and scroll position, {place:F0} / {view.Offset.Y:F0}");
  if(end=="finish"){
   foreach(var i in new[]{5,3,2}){report(Demo.Step(sample[i]));Jobs();}
   Check(Texts().Contains("正在查询线路标记")&&Texts().Count(t=>t=="无响应")==2&&spokenChanges==1,"all sites done, one announcement");
   hold.SetResult(Demo.PurityScene("partial"));Scenes.Until(()=>!c.Purity.Busy);w.Refresh();Jobs();
   Check(Texts().Contains("A")&&Texts().Contains("89")&&Texts().Contains("有 2 个网站没响应，结果可能不完整（最高 89）")&&!Texts().Contains("等待中")&&By<Button>("purity-back").IsFocused,"result replaces the progress and leaves the focus alone");
  }else{
   var queued=report;queued(Demo.Step(sample[2]));// still waiting in the queue when the check is stopped
   switch(end){case "wake":c.SimulateWake();break;case "offline":c.Purity.Network(false);break;case "key":c.SavePurityKey("simulated");break;default:c.SimulateNetworkAddressChanged();break;}
   Jobs();w.Refresh();Jobs();report(Demo.Step(sample[5]));Jobs();
   Check(c.Purity.Progress is null&&!Texts().Any(t=>t is "等待中" or "检测中…"||t.Contains("已完成"))&&Texts().Contains("识别为 VPN"),end+" removes the progress and brings the old result back");
   Check(end=="key"?Texts().Contains("C")&&!Texts().Contains("上次结果"):Texts().Contains("上次结果")&&!Texts().Contains("纯净等级"),end+" labels the old result as before");
   c.DemoClock+=TimeSpan.FromMinutes(1);c.Purity.Network(true);var next=new TaskCompletionSource<(PurityState,PurityResult?)>();c.DemoReport=null;c.DemoCheck=()=>next.Task;_=c.CheckPurityAsync();Scenes.Until(()=>c.DemoReport is not null);w.Refresh();Jobs();
   report(Demo.Step(sample[1]));hold.TrySetResult(Demo.PurityScene("unsupported"));Jobs();
   Check(Texts().Count(t=>t=="等待中")==6&&c.Purity.Busy,"late "+end+" progress and result never reach the next check");
   c.DemoReport!(Demo.Step(sample[0]));w.ClosePurity();Jobs();Check(!Texts().Contains("等待中"),"leaving the page ignores progress");
   w.OpenPurity();Jobs();Check(Texts().Count(t=>t=="等待中")==5,"coming back shows the present progress");w.Hide();c.DemoReport!(Demo.Step(sample[1]));Jobs();w.Show();Jobs();Check(Texts().Count(t=>t=="等待中")==4,"progress goes on while the panel is hidden");
  }
  w.Close();c.DemoReport!(Demo.Step(sample[2]));Jobs();
 }
 // The preview plays the same steps by itself.
 app.PrepareVisualCheck();app.Controller.DemoPace=TimeSpan.FromMilliseconds(15);app.Controller.DemoCheck=()=>Task.FromResult(Demo.PurityScene("partial"));
 var counts=new List<int>();app.Controller.Purity.Progressed+=()=>counts.Add(app.Controller.Purity.Progress?.Count(s=>s.State!=PurityStepState.Waiting)??-1);
 _=app.Controller.CheckPurityAsync();Scenes.Until(()=>!app.Controller.Purity.Busy);Check(counts.SequenceEqual([1,2,3,4,5,6])&&app.Controller.Purity.Result?.Score==89,"preview plays six sites, then the result");
 app.PrepareVisualCheck();
}
// A long result on a short screen: everything can be reached by wheel or keyboard, and a rebuild keeps the place.
void SmallScreen(string tag){
 void Expect(bool ok,string what){checks++;if(!ok)errors.Add(tag+" small screen: "+what);}
 foreach(var scene in new[]{"purity-mixed","purity-needs-key","purity-previous-risk","purity-compare-five","purity-compare-previous"}){
  var w=(MeterWindow)Scenes.All(app).First(x=>x.Name==scene).Open();w.Show();w.MaxHeight=420;
  void Settle(){Dispatcher.UIThread.RunJobs();AvaloniaHeadlessPlatform.ForceRenderTimerTick(3);Dispatcher.UIThread.RunJobs();}Settle();
  ScrollViewer View()=>w.GetVisualDescendants().OfType<ScrollViewer>().First();Rect Box(Visual v)=>new Rect(v.Bounds.Size).TransformToAABB(v.TransformToVisual(w)!.Value);var screen=new Rect(w.Bounds.Size).Inflate(.5);
  void Press(Key key,PhysicalKey physical){w.KeyPress(key,RawInputModifiers.None,physical,null);w.KeyRelease(key,RawInputModifiers.None,physical,null);Settle();}
  Expect(w.Bounds.Height<=420&&View().Extent.Height>View().Viewport.Height+50&&View().Extent.Width<=View().Viewport.Width+.5,scene+" scrolls down only");
  var check=w.GetVisualDescendants().OfType<Button>().First(b=>AutomationProperties.GetAutomationId(b)=="purity-check");Expect(screen.Contains(Box(check)),scene+" button in the first view");
  foreach(var t in w.GetVisualDescendants().OfType<Control>().Where(c=>c is TextBlock{Text.Length:>0} or Button&&c.IsEffectivelyVisible).ToArray()){
   View().Offset=new Vector(0,Math.Max(0,Box(t).Center.Y+View().Offset.Y-w.Bounds.Height/2));Settle();if(!screen.Contains(Box(t)))Expect(false,scene+" cannot reach "+(t as TextBlock)?.Text);}
  View().Offset=default;Settle();w.FocusById("purity-back");Press(Key.PageDown,PhysicalKey.PageDown);Expect(View().Offset.Y>100,scene+" page down");
  Press(Key.End,PhysicalKey.End);var last=w.GetVisualDescendants().OfType<TextBlock>().Last(t=>t.IsEffectivelyVisible&&t.Text?.Length>0);var disclaimerHead=I18n.T("purity.disclaimer")[..Math.Min(6,I18n.T("purity.disclaimer").Length)];Expect(screen.Contains(Box(last))&&last.Text!.StartsWith(disclaimerHead),scene+" end key shows the last line");
  Press(Key.Home,PhysicalKey.Home);Expect(View().Offset.Y==0,scene+" home key");
  // Tab brings the eye into view; pressing it rebuilds the page in place.
  for(var i=0;i<20&&(w.FocusManager?.GetFocusedElement() is not Control f||AutomationProperties.GetAutomationId(f)!="purity-eye");i++)Press(Key.Tab,PhysicalKey.Tab);
  var eye=w.GetVisualDescendants().OfType<Button>().First(b=>AutomationProperties.GetAutomationId(b)=="purity-eye");Expect(eye.IsFocused&&screen.Contains(Box(eye)),scene+" tab reaches the eye");
  View().Offset=new Vector(0,View().Offset.Y+10);Settle();var before=View().Offset.Y;Press(Key.Enter,PhysicalKey.Enter);Expect(before>0&&w.AddressVisible&&Math.Abs(View().Offset.Y-before)<=1,$"{scene} eye keeps the place, {before:F0} / {View().Offset.Y:F0}");
  w.Close();Settle();
 }
}
// Switching the tool, or projects and tasks, must not move the panel.
void Heights(string tag){
 var prefs=app.Controller.Prefs;var old=prefs.SelectedTool;prefs.SelectedTool="codex";var w=new MeterWindow(app);w.Refresh();w.Show();
 double Now(){Dispatcher.UIThread.RunJobs();AvaloniaHeadlessPlatform.ForceRenderTimerTick(3);Dispatcher.UIThread.RunJobs();return w.Bounds.Height;}
 void Same(double a,double b,string what){checks++;if(Math.Abs(a-b)>.5)errors.Add($"{tag}: {what} {a:F1} / {b:F1}");}
 var codex=Now();w.SelectTool(QuotaToolId.Antigravity);Same(codex,Now(),"panel jumps between tools");w.SelectTool(QuotaToolId.Codex);Same(codex,Now(),"panel jumps back");
 w.GetVisualDescendants().OfType<Button>().First(b=>AutomationProperties.GetAutomationId(b)=="by-task").RaiseEvent(new Avalonia.Interactivity.RoutedEventArgs(Button.ClickEvent));Same(codex,Now(),"panel jumps between projects and tasks");
 w.Close();prefs.SelectedTool=old;Dispatcher.UIThread.RunJobs();
}
// Three tools side by side: whole names, one panel height for every tool, with and without a forecast.
void ThreeTools(string tag){
 void Expect(bool ok,string what){checks++;if(!ok)errors.Add(tag+" three tools: "+what);}
 foreach(var scene in new[]{"ready","groups"}){
  Scenes.Claude(app,scene);var c=app.Controller;var w=new MeterWindow(app);w.Refresh();w.Show();
  void Settle(){Dispatcher.UIThread.RunJobs();AvaloniaHeadlessPlatform.ForceRenderTimerTick(3);Dispatcher.UIThread.RunJobs();}
  Rect Box(Visual v)=>new Rect(v.Bounds.Size).TransformToAABB(v.TransformToVisual(w)!.Value);var heights=new List<double>();
  foreach(var minutes in new double?[]{null,40,299})foreach(var tool in new[]{QuotaToolId.Codex,QuotaToolId.Claude,QuotaToolId.Antigravity}){
   c.DemoEstimate=minutes is {} m?Demo.Estimate(m):null;w.SelectTool(tool);Settle();heights.Add(w.Bounds.Height);
   var tabs=w.GetVisualDescendants().OfType<Button>().Where(b=>AutomationProperties.GetAutomationId(b)?.StartsWith("tool-")==true).OrderBy(b=>Box(b).X).ToArray();
   Expect(tabs.Select(b=>AutomationProperties.GetAutomationId(b)).SequenceEqual(["tool-Claude","tool-Antigravity","tool-Codex"]),"tab order");
   foreach(var b in tabs){
    var name=b.GetVisualDescendants().OfType<TextBlock>().Single();var probe=new TextBlock{Text=name.Text,FontSize=name.FontSize,FontWeight=name.FontWeight,FontFamily=name.FontFamily};probe.Measure(Size.Infinity);
    Expect(name.Bounds.Width>=probe.DesiredSize.Width-.5&&Box(b).Contains(Box(name))&&Box(name).Right<=Box(b).Right-2&&name.Text==AutomationProperties.GetAutomationId(b)![5..],$"tab {name.Text} whole, {name.Bounds.Width:F1} of {probe.DesiredSize.Width:F1} in {b.Bounds.Width:F1}");
   }
   var forecast=w.GetVisualDescendants().OfType<TextBlock>().Where(t=>AutomationProperties.GetAutomationId(t)?.StartsWith("estimate-")==true).Select(t=>t.Text).ToArray();
   var expectedBrief=minutes is {} mins?QuotaNotice.RunsOut(DateTimeOffset.Now.AddMinutes(mins),DateTimeOffset.Now):"";
   var expectedFull=minutes is not null?I18n.F("forecast.beforeReset",("brief",expectedBrief)):"";
   Expect(forecast.Length==(minutes is null?0:1)&&forecast.All(t=>t==expectedBrief||t==expectedFull),$"{tool} forecast {string.Join(",",forecast)}");
   foreach(var problem in Layout.Problems(w))errors.Add($"{tag} three tools {scene} {tool} {minutes}: {problem}");checks++;
  }
  Expect(heights.Max()-heights.Min()<=.5,"panel moves, "+string.Join(" ",heights.Select(h=>h.ToString("F1"))));Expect(Math.Abs(w.Bounds.Width-340)<=1,"panel width");
  w.Close();Settle();
 }
 Scenes.Fresh(app);
}
// The dot for a new version: same panel size, everything else in the same place, and spoken.
void Notice(string tag){
 void Expect(bool ok,string what){checks++;if(!ok)errors.Add(tag+" notice: "+what);}
 var updates=app.Controller.Updates;var prefs=app.Controller.Prefs;
 foreach(var tool in new[]{"codex","antigravity"}){
  prefs.SelectedTool=tool;var old=prefs.SkippedUpdateBuild;
  (Size Panel,string Places,Rect Button) Look(string scene,bool dot){
   Demo.Update(updates,scene);var w=new MeterWindow(app);w.Refresh();w.Show();Dispatcher.UIThread.RunJobs();AvaloniaHeadlessPlatform.ForceRenderTimerTick(3);Dispatcher.UIThread.RunJobs();
   Rect Box(Visual v)=>new Rect(v.Bounds.Size).TransformToAABB(v.TransformToVisual(w)!.Value);
   var places=string.Join('|',w.GetVisualDescendants().OfType<TextBlock>().Where(t=>t.IsEffectivelyVisible).Select(t=>t.Text+Box(t).Position));
   var button=w.GetVisualDescendants().OfType<Button>().First(b=>AutomationProperties.GetAutomationId(b)=="settings-open");var mark=w.GetVisualDescendants().OfType<Border>().FirstOrDefault(b=>AutomationProperties.GetAutomationId(b)=="update-dot");
   Expect((mark is not null)==dot,scene+" dot");Expect(AutomationProperties.GetName(button)==I18n.T(dot?"panel.settings.nameUpdate":"panel.settings.name"),scene+" spoken as "+AutomationProperties.GetName(button));
   if(mark is not null){
    using var shot=w.CaptureRenderedFrame()!;var at=Box(mark);if(tool=="codex")shot.Save(Path.Combine(folder,tag.Replace("-","-main-dot-")+".png"),PngBitmapEncoderOptions.Default);
    Expect(Layout.Contrast(Pixels.At(shot,at.Center.X,at.Center.Y),Pixels.At(shot,at.Right+5,at.Center.Y))>=3,"dot is visible");
    var word=Box(button.GetVisualDescendants().OfType<TextBlock>().First());Expect(at.X>=word.Right+2&&at.X<=word.Right+12&&Math.Abs(at.Center.Y-word.Center.Y)<=1.5,"dot sits beside the word");
   }
   foreach(var problem in Layout.Problems(w))errors.Add(tag+" notice "+scene+": "+problem);checks++;
   var result=(w.Bounds.Size,places,Box(button));w.Close();Dispatcher.UIThread.RunJobs();return result;
  }
  var without=Look("disabled",false);var with=Look("available",true);
  Expect(without.Panel==with.Panel&&without.Button==with.Button,"panel or button size changes");Expect(without.Places==with.Places,"text moves");
  prefs.SkippedUpdateBuild=updates.Release!.Build;Look("available",false);prefs.SkippedUpdateBuild=old;
 }
 Demo.Update(updates,"disabled");prefs.SelectedTool="codex";
}
// What the owner sees on opening settings, at the real window height.
void TopOfSettings(string tag){
 // The arrow stays in place while the page scrolls below it, and nothing covers it.
 {var p=new SettingsWindow(app);p.Show();void Settle(){Dispatcher.UIThread.RunJobs();AvaloniaHeadlessPlatform.ForceRenderTimerTick(3);Dispatcher.UIThread.RunJobs();}Settle();
  Rect Place(Visual v)=>new Rect(v.Bounds.Size).TransformToAABB(v.TransformToVisual(p)!.Value);var view=p.GetVisualDescendants().OfType<ScrollViewer>().First();var arrow=p.GetVisualDescendants().OfType<Button>().First(b=>AutomationProperties.GetAutomationId(b)=="settings-back");
  var title=p.GetVisualDescendants().OfType<TextBlock>().First(t=>t.Text==I18n.T("settings.heading"));var start=Place(arrow);
  foreach(var y in new[]{0,200,double.MaxValue}){
   view.Offset=new Vector(0,Math.Min(y,view.Extent.Height-view.Viewport.Height));Settle();var at=Place(arrow);
   checks++;if(at!=start||at.X<0||at.Y<0||at.Bottom>Place(view).Y+.5||Place(title).Bottom>Place(view).Y+.5||Place(title).X<at.Right||p.InputHitTest(at.Center) is not Visual hit||hit!=arrow&&!arrow.IsVisualAncestorOf(hit))errors.Add($"{tag}: settings arrow covered or moved at {y}, {at}");
  }
  checks++;if(p.GetVisualDescendants().OfType<Control>().Where(c=>c.Focusable&&c.IsEffectivelyVisible).First()!=arrow)errors.Add(tag+": settings arrow is not first in tab order");
  p.Close();Settle();}
 var w=new SettingsWindow(app);w.Show();Dispatcher.UIThread.RunJobs();AvaloniaHeadlessPlatform.ForceRenderTimerTick(3);Dispatcher.UIThread.RunJobs();
 Control Id(string id)=>w.GetVisualDescendants().OfType<Control>().First(c=>AutomationProperties.GetAutomationId(c)==id);Rect Box(Control c)=>new Rect(c.Bounds.Size).TransformToAABB(c.TransformToVisual(w)!.Value);
 checks++;if(w.Bounds.Height!=620)errors.Add(tag+": settings height "+w.Bounds.Height);
 foreach(var id in new[]{"tray-percent","login-start","language","font-size","theme","accent-0","palette","token-color-1","background","transparency"}){checks++;if(Box(Id(id)).Bottom>w.Bounds.Height)errors.Add($"{tag}: {id} needs scrolling, ends at {Box(Id(id)).Bottom:F0}");}
 // Checked box, chosen colour ring and button edges must be visible as rendered, not only by name.
 var box=(CheckBox)Id("tray-percent");box.IsChecked=true;Dispatcher.UIThread.RunJobs();AvaloniaHeadlessPlatform.ForceRenderTimerTick(20);Dispatcher.UIThread.RunJobs();
 using var shot=w.CaptureRenderedFrame()!;var mark=Box(box);var card=Pixels.At(shot,mark.X-6,mark.Center.Y);var fill=Pixels.At(shot,mark.X+3,mark.Center.Y);
 checks++;if(Layout.Contrast(fill,card)<3||fill.G<=fill.R||fill.G<=fill.B)errors.Add($"{tag}: ticked box {fill} on {card}");
 var ring=Box(Id("accent-0"));checks++;if(Pixels.BestContrast(shot,ring.X+1,ring.Center.Y,card)<3)errors.Add(tag+": selected colour ring is faint");
 box.IsChecked=false;w.Close();Dispatcher.UIThread.RunJobs();
}

// The appearance box in settings: width, slider visibility in every state, and the two end labels.
void Appearance(string theme,string size){
 var prefs=app.Controller.Prefs;var (oldBackground,oldValue)=(prefs.Background,prefs.Transparency);var tag=theme+"-appearance-"+size+": ";
 void Expect(bool ok,string what){checks++;if(!ok)errors.Add(tag+what);}
 foreach(var state in new[]{"disabled","normal","hover","pressed","focus"}){
  prefs.Background=state=="disabled"?"solid":"frosted";prefs.Transparency=50;
  var w=new SettingsWindow(app);w.Show();
  void Settle(){Dispatcher.UIThread.RunJobs();AvaloniaHeadlessPlatform.ForceRenderTimerTick(20);Dispatcher.UIThread.RunJobs();}
  Settle();var scroll=w.GetVisualDescendants().OfType<ScrollViewer>().First();var slider=w.GetVisualDescendants().OfType<Slider>().First();var thumb=slider.GetVisualDescendants().OfType<Avalonia.Controls.Primitives.Thumb>().First();
  Rect Box(Visual v)=>new Rect(v.Bounds.Size).TransformToAABB(v.TransformToVisual(w)!.Value);
  // Bring the slider and both labels into view without sideways movement.
  scroll.Offset=new Vector(0,Math.Max(0,Box(slider).Bottom-w.Bounds.Height+120));Settle();
  var box=Box(slider);var knob=Box(thumb);var center=knob.Center;
  using var plain=w.CaptureRenderedFrame()!;
  if(state is "hover" or "pressed")w.MouseMove(center);if(state=="pressed")w.MouseDown(center,MouseButton.Left);
  if(state=="focus"){slider.Focus(NavigationMethod.Tab);Expect(slider.IsFocused,"slider takes keyboard focus");}
  Settle();using var shot=w.CaptureRenderedFrame()!;shot.Save(Path.Combine(folder,theme+"-appearance-"+state+"-"+size+".png"),PngBitmapEncoderOptions.Default);
  if(state=="focus")Expect(Pixels.Differs(plain,shot,box.Inflate(4)),"keyboard focus is visible");
  if(state=="pressed")w.MouseUp(center,MouseButton.Left);
  // Real rendered pixels against the box around the slider; 3:1 is the usual minimum for controls.
  var back=Pixels.At(shot,box.X-8,center.Y);
  foreach(var (part,x) in new[]{("knob",center.X),("track left of knob",box.X+box.Width*.2),("track right of knob",box.X+box.Width*.8)}){var ratio=Pixels.BestContrast(shot,x,center.Y,back);Expect(ratio>=3,$"slider {state} {part} contrast {ratio:F2}");}
  Expect(scroll.Extent.Width<=scroll.Viewport.Width+.5,"no sideways scrolling");
  foreach(var problem in Layout.Problems(w))errors.Add(tag+state+" "+problem);checks++;
  var texts=w.GetVisualDescendants().OfType<TextBlock>().ToArray();var low=Box(texts.First(t=>t.Text?.StartsWith(I18n.T("settings.appearance.moreSolid"))==true));var high=Box(texts.First(t=>t.Text?.EndsWith(I18n.T("settings.appearance.moreClear"))==true));
  Expect(Math.Abs(low.X-box.X)<=1,$"left label starts {low.X-box.X:F1} from the slider");
  Expect(Math.Abs(high.Right-box.Right)<=1&&high.X>low.X+box.Width/2,$"right label spans {high.X-box.X:F0} to {high.Right-box.X:F0} of {box.Width:F0}, not at the right end");
  Expect(!texts.Any(t=>t.IsEffectivelyVisible&&t.Text?.Length>0&&Box(t).Intersect(box) is {Width:>1,Height:>1}),"slider focus frame stays clear of text");
  Border Group(string id)=>w.GetVisualDescendants().OfType<Border>().First(b=>AutomationProperties.GetAutomationId(b)=="group-"+id);var frame=Box(Group("appearance"));
  foreach(var id in new[]{"general","alerts","Codex","Claude","Antigravity","purity","updates"}){var section=Box(Group(id));Expect(Math.Abs(frame.X-section.X)<=.5&&Math.Abs(frame.Right-section.Right)<=.5,$"box {frame.Width:F0} wide, {id} {section.Width:F0}");}
  w.Close();Dispatcher.UIThread.RunJobs();
 }
 (prefs.Background,prefs.Transparency)=(oldBackground,oldValue);
}

void NoticeLimits(){
 var at=(DateTimeOffset)DateTime.Today.AddHours(17);
 QuotaAlert[] samples=[
  new(QuotaToolId.Claude,new("claude:session","Claude","Claude",20,300,at.AddMinutes(130)),QuotaAlertKind.Low,new(at,at.AddMinutes(40),.5)),
  new(QuotaToolId.Claude,new("claude:week:Model A","Model A","Model A",5,10080,at.AddDays(3)),QuotaAlertKind.Critical,null),
  new(QuotaToolId.Antigravity,new("3p-weekly","Claude and GPT models","Claude and GPT models",20,10080,at.AddDays(4)),QuotaAlertKind.Low,new(at,at.AddMinutes(95),.2)),
  new(QuotaToolId.Antigravity,new("3p-5h","Claude and GPT models","Claude and GPT models",100,300,at.AddHours(2)),QuotaAlertKind.Recovered,null),
  new(QuotaToolId.Codex,new("codex:secondary","codex","Codex",5,10080,at.AddDays(5)),QuotaAlertKind.Critical,null)
 ];
 foreach(var one in samples){
  var n=QuotaNotice.Format([one],at);
  Check(n.Title.Length<=63&&n.Body.Length<=255,$"notice Win32 limit ({I18n.Current}) {one.Tool}/{one.Kind}: title={n.Title.Length}, body={n.Body.Length}");
 }
 var multi=QuotaNotice.Format([samples[0],samples[2],samples[4]],at);
 Check(multi.Title.Length<=63&&multi.Body.Length<=255,$"multi notice Win32 limit ({I18n.Current}): title={multi.Title.Length}, body={multi.Body.Length}");
}

void LanguageSwitching(){
 void Jobs(){Dispatcher.UIThread.RunJobs();AvaloniaHeadlessPlatform.ForceRenderTimerTick(3);Dispatcher.UIThread.RunJobs();}
 string[] Texts(Window w)=>w.GetVisualDescendants().OfType<TextBlock>().Where(t=>t.IsEffectivelyVisible).Select(t=>t.Text??"").ToArray();
 T By<T>(Window w,string id) where T:Control=>w.GetVisualDescendants().OfType<T>().First(x=>AutomationProperties.GetAutomationId(x)==id);
 app.PrepareVisualCheck();
 var c=app.Controller;
 var purityCalls=0;
 c.DemoCheck=()=>{purityCalls++;return Task.FromResult<(PurityState,PurityResult?)>((PurityState.Ready,Demo.Purity(PurityGrade.B)));};
 // Seed state: Antigravity selected, purity check done, 2 comparisons (1 custom + 1 auto), 3-language update release notes.
 c.ChooseTool(QuotaToolId.Antigravity);
 _=c.CheckPurityAsync();
 Scenes.Until(()=>!c.Purity.Busy);
 var firstResult=c.PurityResult;
 var secondResult=Demo.Purity(PurityGrade.APlus) with {Ip="203.0.113.25"};
 c.Purity.Comparison.Record(secondResult);
 var customItem=c.PurityComparisons.First(x=>x.Score==firstResult!.Score);
 var autoItem=c.PurityComparisons.First(x=>x.Score==secondResult.Score);
 c.RenamePurityComparison(customItem.Id,"我的主力节点");
 var autoNameZh=c.PurityComparisons.Single(x=>x.Id==autoItem.Id).DisplayName;
 var multiNotes="简体更新内容\n--- 繁體中文 ---\n繁體更新內容\n--- English ---\nEnglish release notes";
 var pkg=new UpdatePackage(new("https://github.com/example/setup.exe"),51_312_172,new('0',64));
 var rel=new UpdateRelease(1,"beta","1.0.0",MeterVersion.Build+1,DateTimeOffset.Now,multiNotes,new("https://github.com/example/release"),pkg,pkg);
 c.Updates.Simulate(UpdateState.Available,release:rel,checkedAt:DateTimeOffset.Now,messageFunc:()=>I18n.F("update.msg.available",("version","1.0.0")));
 // Open all four windows at once.
 app.ShowPanel();Jobs();var panel=app.Panel!;panel.OpenPurity();Jobs();
 app.ShowAnalysis();Jobs();var analysis=app.Analysis!;
 app.ShowWeekly();Jobs();var weekly=app.Weekly!;
 var weeklyPngZh=WeeklyCard.Png(weekly.Picture!);
 app.ShowSettings();Jobs();var settings=app.Settings!;
 // Re-show panel so it stays visible during the live language switch too.
 panel.Show();Jobs();
 var callsBeforeSwitch=purityCalls;
 var picker=By<ComboBox>(settings,"language");
 var itemsZh=((string[])picker.ItemsSource!).ToArray();
 Check(itemsZh.SequenceEqual(["跟随系统","简体中文","繁體中文","English"]),"language picker items in zh-Hans");

 var about=app.About();about.Show();Jobs();var aboutZh=Texts(about);
 // Switch to English live via Settings dropdown.
 picker.SelectedIndex=3;Jobs();
 Check(aboutZh.Contains("知道了")&&about.Title=="About Looppix Meter"&&Texts(about).Contains("OK")&&!Texts(about).Contains("知道了"),"an open About window follows the language");about.Close();
 Check(c.Prefs.Language=="en"&&I18n.Current==AppLanguage.En,"language switched to en");
 Check(purityCalls==callsBeforeSwitch&&ReferenceEquals(c.PurityResult,firstResult),"live switch triggers no network check and keeps purity result");
 Check(panel.Tool==QuotaToolId.Antigravity,"live switch keeps selected tool");
 Check(c.PurityComparisons.Single(x=>x.Id==customItem.Id).DisplayName=="我的主力节点","live switch preserves custom comparison name");
 var autoNameEn=c.PurityComparisons.Single(x=>x.Id==autoItem.Id).DisplayName;
 Check(autoNameEn!=autoNameZh&&autoNameEn.Contains("Japan",StringComparison.Ordinal),"live switch updates auto comparison name to English");
 Check(settings.Title=="Looppix Meter · Settings"&&analysis.Title=="Looppix Meter · Usage"&&weekly.Title=="Looppix Meter · Weekly report","all window titles switched to en");
 var itemsEn=((string[])By<ComboBox>(settings,"language").ItemsSource!).ToArray();
 Check(itemsEn.SequenceEqual(["Match system","简体中文","繁體中文","English"]),"language picker keeps native self-names in en");
 Check(Texts(settings).Contains("English release notes")&&!Texts(settings).Contains("简体更新内容"),"update section shows only English release notes");
 Check(Texts(analysis).Contains("Usage"),"analysis window switched to en");
 Check(!WeeklyCard.Png(weekly.Picture!).SequenceEqual(weeklyPngZh),"weekly bitmap redrawn in en");
 Check(app.TrayMenu().Items.OfType<NativeMenuItem>().First().Header=="Open panel"&&app.TrayTip.Contains("left"),"tray menu & tip switched to en");
 NoticeLimits();

 // Switch to Hong Kong Traditional Chinese live.
 By<ComboBox>(settings,"language").SelectedIndex=2;Jobs();
 Check(c.Prefs.Language=="zh-Hant"&&I18n.Current==AppLanguage.ZhHant,"language switched to zh-Hant");
 Check(settings.FontFamily.FamilyNames[0]=="Microsoft JhengHei UI"&&panel.FontFamily.FamilyNames[0]=="Microsoft JhengHei UI","zh-Hant prioritizes Microsoft JhengHei UI");
 Check(Texts(settings).Contains("繁體更新內容")&&!Texts(settings).Contains("English release notes"),"update section shows only zh-Hant release notes");
 Check(c.PurityComparisons.Single(x=>x.Id==customItem.Id).DisplayName=="我的主力节点"&&panel.Tool==QuotaToolId.Antigravity&&purityCalls==callsBeforeSwitch,"zh-Hant switch keeps state without network reads");
 NoticeLimits();

 // Switch back to system (zh-Hans in this run).
 By<ComboBox>(settings,"language").SelectedIndex=0;Jobs();
 Check(c.Prefs.Language=="system"&&I18n.Current==runLang,"language restored to system");
 settings.Close();weekly.Close();analysis.Close();panel.Close();Jobs();
 app.PrepareVisualCheck();
}

// Behaviour that a still image cannot show. Everything runs on simulated data.
void Interactions(){
 var c=app.Controller;void Jobs(){Dispatcher.UIThread.RunJobs();}
 string? FocusId(Window w)=>w.FocusManager?.GetFocusedElement() is Control f?AutomationProperties.GetAutomationId(f):null;
 Button Find(Window w,string id)=>w.GetVisualDescendants().OfType<Button>().First(b=>AutomationProperties.GetAutomationId(b)==id);
 IEnumerable<string> Texts(Window w)=>w.GetVisualDescendants().OfType<TextBlock>().Select(t=>t.Text??"");
 void Press(Window w,string id){Find(w,id).Focus();w.KeyPress(Key.Enter,RawInputModifiers.None,PhysicalKey.Enter,null);w.KeyRelease(Key.Enter,RawInputModifiers.None,PhysicalKey.Enter,null);Jobs();}
 var w=new MeterWindow(app);w.Refresh();w.Show();Jobs();
 Check(w.TabsVisible&&w.Tool==QuotaToolId.Codex&&Texts(w).Contains("重置机会"),"codex page by default");
 Press(w,"tool-Antigravity");
 Check(w.Tool==QuotaToolId.Antigravity&&c.Prefs.SelectedTool=="antigravity","tab switches tool and is remembered");
 Check(!Texts(w).Any(t=>t.Contains("重置机会")||t.Contains("Token 分布"))&&Texts(w).Contains("Gemini 模型")&&Texts(w).Contains("Claude 与 GPT 模型")&&Texts(w).Contains("尚未开始计时"),"antigravity page content");
 Check(FocusId(w)=="tool-Antigravity","keyboard focus survives rebuild");
 // The first Tab after the shield must reach refresh, then the two tools.
 Find(w,"purity-open").Focus();var order=new List<string?>();for(int i=0;i<3;i++){w.KeyPress(Key.Tab,RawInputModifiers.None,PhysicalKey.Tab,null);Jobs();order.Add(FocusId(w));}
 Check(order.SequenceEqual(["refresh","tool-Antigravity","tool-Codex"]),"tab order "+string.Join(",",order));
 Press(w,"purity-open");Check(w.PurityOpen&&c.Purity.State==PurityState.Idle&&Texts(w).Any(t=>t.Contains("6 个 AI 相关网站")&&t.Contains("proxycheck.io")&&t.Contains("结果不保存")),"purity explains before first check");
 c.DemoCheck=()=>Task.FromResult<(PurityState,PurityResult?)>((PurityState.Ready,Demo.Purity(PurityGrade.F)));
 Press(w,"purity-check");Scenes.Until(()=>!c.Purity.Busy);w.Refresh();Jobs();
 Check(Texts(w).Contains("F")&&Texts(w).Contains("VPN 和代理（−32），滥用记录（−24），机房（−24）")&&Texts(w).Contains("16")&&Texts(w).Contains("满分 96，越高越干净")&&!Texts(w).Any(t=>t.Contains("/ 100")||t=="纯净度"||t=="网站风险分"),"every risk flag and the score");
 Check(new[]{"机房线路","美国 · 洛杉矶 · 支持","识别为 VPN 和代理","识别为 Tor，有滥用记录"}.All(x=>Texts(w).Contains(x))&&Texts(w).Any(t=>t.StartsWith("运营商 示例主机商 · 检测于 ")),"all facts shown without folding");
 Check(!w.GetVisualDescendants().OfType<Button>().Any(b=>AutomationProperties.GetAutomationId(b)=="purity-details"),"nothing left to unfold");
 Check(Texts(w).Contains("203.0.•••.•••")&&!Texts(w).Any(t=>t.Contains("203.0.113.90")),"address masked by default");
 Check(!Find(w,"purity-check").IsEnabled&&Texts(w).Any(t=>t.EndsWith("秒后可再次检测")),"wait shown on disabled button");
 Check(Texts(w).Contains("没查到"),"missing WARP flag shown as not found");
 Press(w,"purity-eye");Check(Texts(w).Contains("203.0.113.90")&&FocusId(w)=="purity-eye","eye shows address");
 Press(w,"purity-eye");Check(!w.AddressVisible&&Texts(w).Contains("203.0.•••.•••"),"eye hides it again");Press(w,"purity-eye");
 w.KeyPress(Key.Escape,RawInputModifiers.None,PhysicalKey.Escape,null);Jobs();Check(!w.PurityOpen&&w.IsVisible&&!w.AddressVisible,"escape returns from purity page");
 w.OpenPurity();Jobs();Check(Texts(w).Contains("203.0.•••.•••")&&!Texts(w).Any(t=>t.Contains("203.0.113.90")),"address masked again after leaving");
 w.ToggleAddress();w.Hide();Jobs();Check(!w.AddressVisible,"hiding the panel masks the address");
 // Rework #5: hiding stops countdown, showing during cooldown resumes countdown
 Check(!w.CountdownActive,"hiding stops purity countdown");
 w.Show();Jobs();Check(w.CountdownActive,"showing resumes purity countdown during cooldown");
 // Rework #6: network address change and wake mark purity result as previous with updated copy, no auto-recheck
 c.DemoClock+=TimeSpan.FromSeconds(20);
 c.DemoCheck=()=>Task.FromResult<(PurityState,PurityResult?)>((PurityState.Ready,Demo.Purity(PurityGrade.APlus)));
 Press(w,"purity-check");Scenes.Until(()=>!c.Purity.Busy);w.Refresh();Jobs();
 Check(!c.Purity.ResultIsPrevious,"fresh purity result is current");
 c.SimulateNetworkAddressChanged();w.Refresh();Jobs();
 Check(c.Purity.ResultIsPrevious&&Texts(w).Contains("需要重新检测")&&Texts(w).Contains("下面是上次结果，网络可能已经变化。"),"network address change marks previous with updated wording");
 c.DemoClock+=TimeSpan.FromSeconds(20);
 Press(w,"purity-check");Scenes.Until(()=>!c.Purity.Busy);w.Refresh();Jobs();
 c.SimulateWake();w.Refresh();Jobs();
 Check(c.Purity.ResultIsPrevious&&!c.Purity.Busy,"wake marks purity previous without auto-recheck");
 foreach(var b in w.GetVisualDescendants().OfType<Button>().Where(b=>b.Content is Avalonia.Controls.Shapes.Path))Check(!string.IsNullOrEmpty(AutomationProperties.GetName(b))&&ToolTip.GetTip(b) is not null,"icon button named");
 Check(Texts(w).Contains("上次结果")&&Texts(w).Contains("参考等级")&&Texts(w).Contains("纯净度")&&Texts(w).Contains("96"),"previous result keeps its label in the summary");
 Press(w,"purity-back");Check(!w.PurityOpen,"back button returns");
 IEnumerable<string?> Names(Window x)=>x.GetVisualDescendants().OfType<Button>().Select(b=>AutomationProperties.GetName(b));
 Check(!Names(w).Contains("退出")&&Names(w).Any(n=>n=="关于")&&Names(w).Any(n=>n?.EndsWith("设置")==true),"exit left the panel, settings and about stay");
 Check(Texts(w).Contains("网络")&&AutomationProperties.GetName(Find(w,"purity-open"))=="网络纯净度","network entry carries words");w.Close();
 Check(app.TrayMenu().Items.Select(i=>i is NativeMenuItemSeparator?"-":((NativeMenuItem)i).Header).SequenceEqual(["打开面板","用量分析…","分享周报…","设置…","-","退出"]),"tray menu entries");
 var s=new SettingsWindow(app);s.Show();Jobs();var box=s.GetVisualDescendants().OfType<TextBox>().First(t=>t.PasswordChar!=default);
 box.Text="sample-value-123";Press(s,"key-save");
 Check(c.HasPurityKey&&string.IsNullOrEmpty(box.Text)&&Texts(s).Contains("已保存")&&!Texts(s).Any(t=>t.Contains("sample-value")),"saved key never shown again");
 Press(s,"key-clear");Check(!c.HasPurityKey&&Texts(s).Contains("未填写"),"key cleared");s.Close();
 // Rework #3: unreadable key shows prompt in settings, allows clear, and sticky clear error survives RefreshStatus
 {
  var badStore=new MemoryPurityKeyStore{ForcedState=PurityKeyState.Unreadable,FailClear=true};
  app.PrepareVisualCheck(keyStore:badStore);
  var sw=new SettingsWindow(app);sw.Show();Jobs();
  Check(Texts(sw).Contains("密钥读不出来，请清除后重填")&&Find(sw,"key-clear").IsEnabled,"unreadable key prompts clear and enables clear button");
  Press(sw,"key-clear");
  Check(Texts(sw).Contains("没能清除，请重试"),"clear failure shows error prompt");
  sw.RefreshStatus();Jobs();
  Check(Texts(sw).Contains("没能清除，请重试"),"clear error survives ordinary RefreshStatus");
  badStore.FailClear=false;Press(sw,"key-clear");
  Check(!Texts(sw).Contains("没能清除，请重试")&&Texts(sw).Contains("未填写"),"clear retry succeeds and clears error");
  sw.Close();
  // Unreadable key blocks purity check and offers settings link
  badStore.ForcedState=PurityKeyState.Unreadable;
  var pw=new MeterWindow(app);pw.OpenPurity();pw.Show();Jobs();
  Press(pw,"purity-check");pw.Refresh();Jobs();
  Check(app.Controller.Purity.State==PurityState.KeyUnreadable&&Texts(pw).Contains("去设置填写密钥"),"purity unreadable key offers settings button");
  pw.Close();
 }
 // Rework #2: incomplete Antigravity snapshot displays neutral title and valid windows
 {
  var incSnap=new Snapshot([new("gemini-5h","Gemini Models","Gemini Models",82,300,DateTimeOffset.Now.AddHours(2))],DateTimeOffset.Now,false,null,Incomplete:true);
  app.PrepareVisualCheck(new AntigravityService(incSnap));
  app.Controller.Prefs.SelectedTool="antigravity";
  var iw=new MeterWindow(app);iw.Refresh();iw.Show();Jobs();
  Check(Texts(iw).Contains("额度资料不全")&&Texts(iw).Contains("Gemini 模型")&&app.Controller.TrayTool?.Id==QuotaToolId.Codex,"incomplete antigravity shows neutral headline, valid windows, and skips tray");
  iw.Close();
 }
 // Rework #7 & #8: background non-blocking agy probe, user toggle wins over late probe, save failure stops agy and shows prompt
 {
  var probeEntered=new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
  var probeRelease=new TaskCompletionSource<string?>(TaskCreationOptions.RunContinuationsAsynchronously);
  var swWatch=System.Diagnostics.Stopwatch.StartNew();
  var bg=new MeterController(
   preview:false,
   simulated:new AntigravityService(_=>Task.FromResult<string?>("agy.exe"),(_,_)=>Task.FromResult(Demo.Antigravity()),enabled:false),
   agyProbe:(_,ct)=>{probeEntered.TrySetResult();return probeRelease.Task.WaitAsync(ct).GetAwaiter().GetResult();},
   agyProbeTimeout:TimeSpan.FromSeconds(5),
   saveAction:_=>throw new IOException("disk full"),
   purityKeyStore:new MemoryPurityKeyStore(),
   codexService:new MeterService(Demo.Quota()),
   initialPrefs:new Preferences());
  try{
   swWatch.Stop();
   Check(swWatch.ElapsedMilliseconds<500,"MeterController ctor does not block on agy probe");
   bg.Prefs.AntigravityEnabled=null;
   var probeTask=bg.ProbeAntigravityAsync(null);
   probeEntered.Task.Wait(TimeSpan.FromSeconds(2));
   // User disables agy before probe finishes AND save fails -> agy must stay disabled, no crash, SaveError set
   bg.SetAntigravityEnabled(false);
   Check(!bg.Antigravity.Enabled&&bg.SaveError=="设置没能保存，这次改动只在本次运行有效","save failure does not crash and still disables agy");
   probeRelease.SetResult("agy.exe");
   Scenes.Until(()=>probeTask.IsCompleted);
   Check(!bg.Antigravity.Enabled,"user choice wins over late background agy probe");
  }finally{bg.DisposeAsync().AsTask().Wait(TimeSpan.FromSeconds(3));}
  // Open SettingsWindow displays the save warning when Save fails
  app.PrepareVisualCheck(saveAction:_=>throw new IOException("read only"));
  var swFail=new SettingsWindow(app);swFail.Show();Jobs();
  app.Controller.SetAntigravityEnabled(false);swFail.RefreshStatus();Jobs();
  Check(!app.Controller.Antigravity.Enabled&&Texts(swFail).Contains("设置没能保存，这次改动只在本次运行有效"),"open SettingsWindow shows save failure prompt");
  swFail.Close();
  // Timeout probe does not enable agy
  var timedOut=new MeterController(
   preview:false,
   simulated:new AntigravityService(_=>Task.FromResult<string?>(null),enabled:false),
   agyProbe:(_,ct)=>{ct.WaitHandle.WaitOne(TimeSpan.FromSeconds(5));return "agy.exe";},
   agyProbeTimeout:TimeSpan.FromMilliseconds(120),
   saveAction:_=>{},
   purityKeyStore:new MemoryPurityKeyStore(),
   codexService:new MeterService(Demo.Quota()),
   initialPrefs:new Preferences());
  try{
   timedOut.Prefs.AntigravityEnabled=null;
   var timedProbe=timedOut.ProbeAntigravityAsync(null);Scenes.Until(()=>timedProbe.IsCompleted);
   Check(!timedOut.Antigravity.Enabled,"timed-out background agy probe leaves agy disabled");
  }finally{timedOut.DisposeAsync().AsTask().Wait(TimeSpan.FromSeconds(3));}
 }
 ToolPath();
 // A background lookup that enables the tool must tick the open checkbox without saving or counting as the user's choice.
 {
  int saves=0;app.PrepareVisualCheck(new AntigravityService(Demo.Antigravity(),enabled:false),saveAction:_=>saves++);
  var sync=new SettingsWindow(app);sync.Show();Jobs();var box2=sync.GetVisualDescendants().OfType<CheckBox>().First(x=>x.Content as string=="读取 Antigravity 额度");
  Check(box2.IsChecked==false,"antigravity checkbox starts unticked");
  app.Controller.Antigravity.SetEnabled(true);sync.RefreshStatus();Jobs();
  Check(box2.IsChecked==true&&saves==0&&app.Controller.Prefs.AntigravityEnabled is null,"open settings tick the checkbox after background enable without saving");
  app.Controller.Antigravity.SetEnabled(false);sync.RefreshStatus();Jobs();
  Check(box2.IsChecked==false&&saves==0&&app.Controller.Prefs.AntigravityEnabled is null,"open settings untick the checkbox after background disable without saving");
  box2.IsChecked=true;Jobs();
  Check(saves==1&&app.Controller.Prefs.AntigravityEnabled==true&&app.Controller.Antigravity.Enabled,"a real click still saves once as the user's choice");
  sync.Close();
 }
 // Only a leftover temporary key file: it must still be possible to clear it.
 {
  var dir=Path.Combine(Path.GetTempPath(),"looppix-visual-"+Guid.NewGuid());Directory.CreateDirectory(dir);
  try{
   var leftover=Path.Combine(dir,"key.dat.tmp");File.WriteAllText(leftover,"simulated leftover");
   app.PrepareVisualCheck(keyStore:new DpapiPurityKeyStore(Path.Combine(dir,"key.dat")));
   var lw=new SettingsWindow(app);lw.Show();Jobs();
   Check(Texts(lw).Contains("未填写")&&Find(lw,"key-clear").IsEnabled,"leftover temporary key file can be cleared");
   if(Find(lw,"key-clear").IsEnabled)Press(lw,"key-clear");
   Check(!File.Exists(leftover)&&!Find(lw,"key-clear").IsEnabled,"clear removes the leftover and turns off the button");
   lw.Close();
  }finally{Directory.Delete(dir,true);}
 }
 // The save warning stays in view wherever the page is scrolled, and takes no room otherwise.
 {
  app.PrepareVisualCheck(saveAction:_=>throw new IOException("simulated"));
  var bw=new SettingsWindow(app);bw.Show();Jobs();var scroll=bw.GetVisualDescendants().OfType<ScrollViewer>().First();
  Check(Math.Abs(scroll.Bounds.Bottom-bw.Bounds.Height)<=1&&scroll.Bounds.Y==48,"no room reserved for the save warning");
  scroll.ScrollToEnd();Jobs();app.Controller.SetAntigravityEnabled(false);bw.RefreshStatus();Jobs();
  var note=bw.GetVisualDescendants().OfType<TextBlock>().FirstOrDefault(t=>t.IsEffectivelyVisible&&t.Text=="设置没能保存，这次改动只在本次运行有效");
  var at=note is null?default:new Rect(note.Bounds.Size).TransformToAABB(note.TransformToVisual(bw)!.Value);
  Check(note is not null&&note.FindAncestorOfType<ScrollViewer>() is null&&at.Height>0&&new Rect(bw.Bounds.Size).Contains(at),"save warning visible at the bottom of the page");
  bw.Close();
 }
 app.PrepareVisualCheck();
 c=app.Controller;
 c.SetAntigravityEnabled(false);w=new MeterWindow(app);w.Refresh();w.Show();Jobs();Check(!w.TabsVisible&&w.Tool==QuotaToolId.Codex&&Texts(w).Contains("CODEX")&&app.TrayTip.Contains("Antigravity：已关闭"),"disabled tool hides tabs");w.Close();
 app.PrepareVisualCheck(new AntigravityService(demo:null));w=new MeterWindow(app);w.Refresh();Check(!w.TabsVisible,"missing tool hides tabs");
 var signedOut=new AntigravityService(_=>Task.FromResult<string?>("agy.exe"),(_,_)=>throw new ReaderException(MeterState.Login));signedOut.Refresh();Scenes.Until(()=>!signedOut.Busy);
 app.PrepareVisualCheck(signedOut);app.Controller.Prefs.SelectedTool="antigravity";w=new MeterWindow(app);w.Refresh();w.Show();Jobs();Check(Texts(w).Contains("请先登录 Antigravity"),"signed-out antigravity page");w.Close();
 ClaudePages();
 ClaudeTokens();
 QuotaSettings();
 ReviewChecks.Run(app,Check);
 SettingsPage();
 SettingsBack();
 WeeklyPicture();
 WeeklySources();
 Keyboard();
 Folding();
 CodexSettings();
 Comparing();
 SettingsPlace();
 Updates();
 RunningCheck();
 app.PrepareVisualCheck();
 var ipv6=(MeterWindow)Scenes.All(app).First(x=>x.Name=="purity-ipv6").Open();ipv6.Show();Jobs();
 Check(Texts(ipv6).Contains("2001:db8:•••")&&!Texts(ipv6).Contains(app.Controller.Purity.Result!.Ip!),"IPv6 masked");
 Press(ipv6,"purity-eye");Check(Texts(ipv6).Contains(app.Controller.Purity.Result!.Ip!)&&!Layout.Problems(ipv6).Any(),"full IPv6 visible without clipping");
 app.Controller.DemoCheck=()=>Task.FromResult<(PurityState,PurityResult?)>((PurityState.Ready,Demo.Purity(PurityGrade.B)));
 Press(ipv6,"purity-check");Scenes.Until(()=>!app.Controller.Purity.Busy);ipv6.Refresh();Jobs();
 Check(!ipv6.AddressVisible&&Texts(ipv6).Contains("203.0.•••.•••"),"new check hides next address");
 // Even an eye pressed while the old result is still on screen must not reveal the next address.
 var slowCheck=new TaskCompletionSource<(PurityState,PurityResult?)>();app.Controller.DemoClock+=TimeSpan.FromMinutes(1);app.Controller.DemoCheck=()=>slowCheck.Task;ipv6.Refresh();Jobs();Press(ipv6,"purity-check");ipv6.Refresh();Jobs();
 Check(app.Controller.Purity.Busy&&Texts(ipv6).Contains("正在检测")&&Texts(ipv6).Contains("检测中…")&&!Texts(ipv6).Contains("上次结果")&&!ipv6.GetVisualDescendants().OfType<Button>().Any(b=>AutomationProperties.GetAutomationId(b)=="purity-eye"),"running check hides the old result and its eye");
 ipv6.ToggleAddress();Jobs();Check(!Texts(ipv6).Any(t=>t.Contains("203.0.")),"no address while checking");
 slowCheck.SetResult(Demo.PurityScene("two-exits"));Scenes.Until(()=>!app.Controller.Purity.Busy);ipv6.Refresh();Jobs();
 Check(!ipv6.AddressVisible&&Texts(ipv6).Contains("198.51.•••.•••")&&Texts(ipv6).Contains("5 个一致"),"late result starts masked");ipv6.Close();
 // Demo data covers all six grades, and a blue quota colour never turns a clean result blue.
 app.PrepareVisualCheck();app.Controller.Prefs.Accent="#3478F6";
 foreach(var (scene,grade) in new[]{("purity-very-clean",PurityGrade.APlus),("purity-clean",PurityGrade.A),("purity-moderate",PurityGrade.B),("purity-elevated",PurityGrade.C),("purity-d",PurityGrade.D),("purity-high",PurityGrade.F)}){
  var g=Scenes.All(app).First(x=>x.Name==scene).Open();app.Controller.Prefs.Accent="#3478F6";((MeterWindow)g).Refresh();g.Show();Jobs();Check(app.Controller.Purity.Result?.Grade==grade&&Texts(g).Contains(PurityText.GradeTitle(grade)),"demo grade "+grade);Score(g,"accent-"+scene);g.Close();
 }
 app.PrepareVisualCheck();service=app.Controller.Service;sample=service.Snapshot;
}

// Claude in the panel: which tabs there are, what each state says, and who may lift a pause.
void ClaudePages(){
 void Jobs()=>Dispatcher.UIThread.RunJobs();
 IEnumerable<string> Texts(Window w)=>w.GetVisualDescendants().OfType<TextBlock>().Where(t=>t.IsEffectivelyVisible).Select(t=>t.Text??"");
 string[] Tabs(Window w)=>w.GetVisualDescendants().OfType<Button>().Select(b=>AutomationProperties.GetAutomationId(b)??"").Where(x=>x.StartsWith("tool-")).ToArray();
 Button Find(Window w,string id)=>w.GetVisualDescendants().OfType<Button>().First(b=>AutomationProperties.GetAutomationId(b)==id);
 void Press(Window w,string id){Find(w,id).Focus(NavigationMethod.Tab);w.KeyPress(Key.Enter,RawInputModifiers.None,PhysicalKey.Enter,null);w.KeyRelease(Key.Enter,RawInputModifiers.None,PhysicalKey.Enter,null);Jobs();}
 MeterWindow Open(){var w=new MeterWindow(app);w.Refresh();w.Show();Jobs();return w;}
 Scenes.Claude(app,"ready");app.Controller.Prefs.SelectedTool=new Preferences().SelectedTool;var w=Open();Check(w.Tool==QuotaToolId.Codex&&Tabs(w).Length==3,"Codex stays the first page although its tab is last");w.Close();
 Check(MeterApp.AboutText.Contains("Claude、Antigravity 和 Codex")&&MeterApp.AboutText.Contains("只统计本机 Claude Code 和 Codex 的记录"),"about lists the tools in order");
 Scenes.Claude(app,"ready");w=Open();
 Check(w.Tool==QuotaToolId.Claude&&Texts(w).Contains("38.0")&&Texts(w).Contains("当前关注 · Claude · 5 小时额度")&&Texts(w).Contains("5 小时额度")&&Texts(w).Contains("每周额度")&&Texts(w).Contains("88.0%"),"claude page shows both limits");
 Check(!Texts(w).Any(t=>t.Contains("all models")||t.Contains("重置机会")||t.Contains("任务")||t.Contains("后用完")),"claude page has nothing of the other tools and no forecast without data");
 Check(AutomationProperties.GetName(Find(w,"tool-Claude"))=="Claude，留意用量，最低剩余 38.0%，已选中"&&AutomationProperties.GetName(Find(w,"refresh"))=="刷新 Claude 额度"&&(ToolTip.GetTip(Find(w,"refresh")) as string)!.Contains("Claude"),"claude tab and refresh are spoken");
 Find(w,"purity-open").Focus();var order=new List<string?>();for(var i=0;i<4;i++){w.KeyPress(Key.Tab,RawInputModifiers.None,PhysicalKey.Tab,null);Jobs();order.Add(AutomationProperties.GetAutomationId((Control)w.FocusManager!.GetFocusedElement()!));}
 Check(order.SequenceEqual(["refresh","tool-Claude","tool-Antigravity","tool-Codex"]),"tab order with three tools "+string.Join(",",order));
 Press(w,"tool-Codex");Check(w.Tool==QuotaToolId.Codex&&app.Controller.Prefs.SelectedTool=="codex"&&Texts(w).Contains("重置机会"),"to Codex");
 Press(w,"tool-Claude");Check(w.Tool==QuotaToolId.Claude&&app.Controller.Prefs.SelectedTool=="claude","to Claude, remembered");
 Check(app.TrayTip=="Looppix Meter\nClaude：38.0% 剩余 · 5 小时额度\nAntigravity：46.0% 剩余 · Claude 与 GPT 模型 · 5 小时额度\nCodex：72.0% 剩余 · 每周额度"&&app.Controller.TrayTool?.Id==QuotaToolId.Claude,"tray lists three tools: "+app.TrayTip);
 // Which tools have a tab.
 app.Controller.SetAntigravityEnabled(false);w.Refresh();Jobs();Check(Tabs(w).SequenceEqual(["tool-Claude","tool-Codex"])&&w.Tool==QuotaToolId.Claude,"two tabs without Antigravity");
 app.Controller.SetClaudeEnabled(false);w.Refresh();Jobs();Check(!w.TabsVisible&&Tabs(w).Length==0&&w.Tool==QuotaToolId.Codex&&Texts(w).Contains("CODEX"),"Codex alone keeps the old header");w.Close();
 Scenes.Claude(app,"missing");app.Controller.Prefs.ClaudePath=null;w=Open();Check(Tabs(w).SequenceEqual(["tool-Antigravity","tool-Codex"])&&w.Tool==QuotaToolId.Codex,"no tab while Claude cannot be found");w.Close();
 // Other weekly groups are named and follow the common one; a very long name is cut but complete in the tooltip.
 Scenes.Claude(app,"groups");w=Open();var all=Texts(w).ToList();Check(all.IndexOf("5 小时额度")<all.IndexOf("每周额度")&&all.IndexOf("每周额度")<all.IndexOf("每周额度 · Model A")&&all.Contains("当前关注 · Claude · 每周额度 · Model A"),"weekly groups in order and named");w.Close();
 // Every state has its own words, and none of them shows a number as if it were current.
 foreach(var (scene,title,part) in new[]{("paused","已暂停自动读取","可能会消耗额度"),("login","请先登录 Claude","请先在 Claude Code 登录"),("missing","未找到 Claude","恢复自动查找"),("unavailable","暂时读不到","配置文件夹（.claude）"),("stale","等待更新额度","这是之前的数据"),("incomplete","额度资料不全","只读到一部分"),("loading","正在连接","正在读取本机 Claude"),("offline","当前没有网络","恢复后会自动刷新")}){
  Scenes.Claude(app,scene);app.Controller.DemoEstimate=Demo.Estimate(40);w=Open();var said=Texts(w).ToArray();
  Check(w.Tool==QuotaToolId.Claude&&said.Contains(title)&&said.Any(t=>t.Contains(part))&&!said.Any(t=>t=="剩余"&&scene!="incomplete")&&!said.Any(t=>t.Contains("Codex 已登录")||t.Contains("agy")),"claude "+scene+" explains itself: "+string.Join("|",said));
  Check(said.Contains("上次读取 · 仅供参考")==(scene is "stale" or "offline")&&said.Any(t=>t.Contains("后用完"))==(scene=="incomplete"),"claude "+scene+" marks old values and forecasts only current ones");
  Check(AutomationProperties.GetName(Find(w,"tool-Claude"))=="Claude，"+title+"，已选中","claude "+scene+" is spoken");
  if(scene=="paused")Check(said.Any(t=>t.Contains("↻")&&t.Contains("关掉再打开")),"pause says how to go on");
  Press(w,"refresh");Check(!app.Controller.Claude.Busy&&app.Controller.Claude.State==(scene=="paused"?MeterState.Paused:app.Controller.Claude.State),"claude "+scene+" preview reads nothing");w.Close();
 }
 // A low but incomplete reading keeps its warning and still says that something is missing.
 app.PrepareVisualCheck(claude:new ClaudeService(new Snapshot([new("claude:session","Claude","Claude",12,300,null)],DateTimeOffset.Now,false,null,true)));app.Controller.Prefs.SelectedTool="claude";w=Open();
 Check(Texts(w).Contains("●  额度偏低")&&Texts(w).Contains("有一部分额度没读到")&&Texts(w).Contains("重置时间未提供"),"incomplete warning");w.Close();
 // Only refreshing on the Claude page reads Claude again after a pause. The reader is a stand-in; no program runs.
 var time=DateTimeOffset.Now;var reads=0;var paid=true;
 var claude=new ClaudeService(_=>Task.FromResult<string?>("claude.exe"),(_,_)=>{reads++;return paid?throw new ReaderException(MeterState.Paused):Task.FromResult(new Snapshot([new("claude:session","Claude","Claude",70,300,null)],time,false,null));},clock:()=>time);
 app.PrepareVisualCheck(claude:claude);claude.Refresh();Scenes.Until(()=>!claude.Busy);Check(claude.Paused&&reads==1,"paid turn pauses");
 w=Open();
 foreach(var tool in new[]{QuotaToolId.Codex,QuotaToolId.Antigravity}){
  time+=TimeSpan.FromHours(1);w.SelectTool(tool);Jobs();Press(w,"refresh");w.KeyPress(Key.R,RawInputModifiers.Control,PhysicalKey.R,null);w.KeyRelease(Key.R,RawInputModifiers.Control,PhysicalKey.R,null);Jobs();app.Controller.RefreshAll(opened:true);Jobs();
  Check(claude.Paused&&!claude.Busy&&reads==1,"refreshing "+tool+" leaves the pause alone");
 }
 time+=TimeSpan.FromHours(1);w.SelectTool(QuotaToolId.Claude);Jobs();Check(claude.Paused&&reads==1&&Texts(w).Contains("已暂停自动读取"),"looking at the page leaves the pause alone");
 paid=false;Press(w,"refresh");Scenes.Until(()=>!claude.Busy);w.Refresh();Jobs();Check(!claude.Paused&&reads==2&&Texts(w).Contains("70.0"),"refreshing on the Claude page reads again");w.Close();
 app.PrepareVisualCheck();
}

// Claude's records in the panel and in the analysis window: replies and days, never tasks, and a reason whenever there are no figures.
void ClaudeTokens(){
 void Jobs(){Dispatcher.UIThread.RunJobs();AvaloniaHeadlessPlatform.ForceRenderTimerTick(3);Dispatcher.UIThread.RunJobs();}
 string[] Texts(Window w)=>w.GetVisualDescendants().OfType<TextBlock>().Where(t=>t.IsEffectivelyVisible).Select(t=>t.Text??"").ToArray();
 T? By<T>(Window w,string id) where T:Control=>w.GetVisualDescendants().OfType<T>().FirstOrDefault(b=>AutomationProperties.GetAutomationId(b)==id);
 void Click(Button b){b.RaiseEvent(new Avalonia.Interactivity.RoutedEventArgs(Button.ClickEvent));Jobs();}
 Button Named(Window w,string name)=>w.GetVisualDescendants().OfType<Button>().First(b=>AutomationProperties.GetName(b)?.StartsWith(name)==true);
 // The panel: the same card as for Codex, by project only.
 Scenes.Claude(app,"ready");var c=app.Controller;var w=new MeterWindow(app);w.Refresh();w.Show();Jobs();
 Check(new[]{"Token 分布 ›","近 7 天","Looppix Meter","41.0%","内部工具","26.0%","其他（2 项）","16.0%","本机 Claude Code 记录，不等于会员额度"}.All(Texts(w).Contains)&&!Texts(w).Any(t=>t is "项目" or "✓ 项目"||t.Contains("任务")),"claude card: "+string.Join('|',Texts(w)));
 foreach(var (scene,says) in new[]{("busy","正在整理本机 Claude Code 记录…"),("none","没有找到 Claude Code 记录"),("quiet","近 7 天没有用量"),("unreadable","Claude Code 记录暂时读不到")}){
  c.DemoClaudeUsage=Demo.ClaudeUse(scene);w.Refresh();Jobs();Check(Texts(w).Contains(says)&&!Texts(w).Contains("Looppix Meter")&&Texts(w).Contains("38.0"),"claude card without figures, "+scene);}
 c.DemoClaudeUsage=Demo.ClaudeUse("partial");w.Refresh();Jobs();Check(Texts(w).Contains("部分记录读不到，只统计了已知用量")&&Texts(w).Contains("41.0%"),"known use stays with unreadable records");w.Close();
 // The quota may be out of reach while the records are not, and the other way round Antigravity gets no card at all.
 foreach(var state in new[]{"login","unavailable","paused","offline"}){Scenes.Claude(app,state);w=new MeterWindow(app);w.Refresh();w.Show();Jobs();Check(Texts(w).Contains("41.0%"),"claude card while the quota is "+state);w.Close();}
 Scenes.Claude(app,"ready");c=app.Controller;c.Prefs.SelectedTool="antigravity";w=new MeterWindow(app);w.Refresh();w.Show();Jobs();Check(!Texts(w).Any(t=>t.Contains("Token 分布"))&&Texts(w).Contains("只读额度，不统计 Token"),"no made-up card for Antigravity");w.Close();
 // The analysis opens on the tool it was opened from.
 c.Prefs.SelectedTool="claude";app.ShowPanel();Jobs();Click(Named(app.Panel!,"内部工具"));var a=app.Analysis!;
 Check(a.Tool==QuotaToolId.Claude&&new[]{"按项目和日期查看 Token","5,616,000 Token · 127 条回复 · 含缓存 82%","占当前项目 Token"}.All(Texts(a).Contains),"claude project opens its days: "+string.Join('|',Texts(a)));
 Click(Named(a,"全部项目"));Check(Texts(a).Contains("21,600,000 Token · 494 条回复 · 含缓存 82%")&&Texts(a).Contains("占全部项目 Token"),"back to all projects");
 Check(!Texts(a).Any(t=>t.Contains("任务")||t.Contains("按对话")||t.Contains("指令"))&&Texts(a).Any(t=>t.Contains("总量＝输入＋缓存写入＋缓存读取＋输出"))&&Texts(a).Contains("网页版和其他电脑不算"),"claude analysis has no tasks and says what counts");
 // Days newest first, days without records left out, spoken as one sentence, and adding up to the whole.
 var days=a.GetVisualDescendants().OfType<Spoken>().Select(s=>Avalonia.Automation.Peers.ControlAutomationPeer.CreatePeerForElement(s).GetName()).ToArray();var today=DateOnly.FromDateTime(DateTime.Today);
 Check(days.Length==6&&days[0].StartsWith("今天 · ")&&days[1].StartsWith("昨天 · ")&&days[0].EndsWith("3,050,000 Token，70 条回复，含缓存 82%")&&!days.Any(d=>d.Contains(AnalysisWindow.Date(today.AddDays(-3),today))),"days: "+string.Join(" / ",days));
 Check(AnalysisWindow.Date(new(2025,12,31),new(2026,1,2))=="2025年12月31日 周三"&&AnalysisWindow.Date(new(2025,12,31),new(2026,1,1))=="昨天 · 2025年12月31日 周三","dates of another year carry it");
 // Other ranges and the other tool. Codex is as before.
 a.GetVisualDescendants().OfType<ComboBox>().Single().SelectedIndex=0;Jobs();Check(Texts(a).Contains("3,050,000 Token · 70 条回复 · 含缓存 82%"),"today only");
 a.GetVisualDescendants().OfType<ComboBox>().Single().SelectedIndex=3;Jobs();Check(a.GetVisualDescendants().OfType<Spoken>().Count()==18,"all days");
 Click(By<Button>(a,"usage-Codex")!);Check(a.Tool==QuotaToolId.Codex&&Texts(a).Contains("按每次具体任务查看 Token")&&AutomationProperties.GetName(By<Button>(a,"usage-by-task")!)=="按任务，已选中"&&AutomationProperties.GetName(By<Button>(a,"usage-by-conversation")!)=="按对话"&&!Texts(a).Any(t=>t.Contains("✓"))&&Texts(a).Contains("按 Codex 工作目录")&&Texts(a).Any(t=>t.Contains("次任务已结束")),"over to Codex");
 Click(By<Button>(a,"usage-Claude")!);Check(a.Tool==QuotaToolId.Claude&&AutomationProperties.GetName(By<Button>(a,"usage-Claude")!)=="Claude，已选中"&&AutomationProperties.GetName(By<Button>(a,"usage-Codex")!)=="Codex","and back, spoken");
 foreach(var (scene,says) in new[]{("busy","正在整理本机 Claude Code 记录…"),("none","没有找到 Claude Code 记录"),("unreadable","Claude Code 记录暂时读不到")}){c.DemoClaudeUsage=Demo.ClaudeUse(scene);a.Refresh();Jobs();Check(Texts(a).Contains(says)&&!Texts(a).Any(t=>t.StartsWith("0 Token")),"claude analysis "+scene+" shows no zero");}
 c.DemoClaudeUsage=Demo.ClaudeUse("ready");c.SetClaudeEnabled(false);a.Refresh();Jobs();Check(Texts(a).Contains("已关闭 Claude 读取")&&!Texts(a).Contains("41.0%")&&By<Button>(a,"usage-settings") is not null,"switched off: nothing left on show, and the way to settings");a.Close();Jobs();
 // Entries without a tool page: the tray follows the page last looked at, Codex otherwise.
 app.ShowAnalysis();Jobs();Check(app.Analysis!.Tool==QuotaToolId.Codex,"tray opens Codex while Claude has no page");app.Analysis.Close();c.SetClaudeEnabled(true);c.Prefs.SelectedTool="claude";app.ShowAnalysis();Jobs();Check(app.Analysis!.Tool==QuotaToolId.Claude,"tray opens the tool last looked at");app.Analysis.Close();
 c.Prefs.SelectedTool="codex";app.ShowPanel();Jobs();if(app.Panel?.IsVisible!=true){app.ShowPanel();Jobs();}Click(Named(app.Panel!,"Token 分布"));Check(app.Analysis!.Tool==QuotaToolId.Codex,"Codex page opens Codex");app.Analysis.Close();app.Panel!.Close();Jobs();
 app.PrepareVisualCheck();Check(app.Controller.ClaudeUsageGap(app.Controller.ClaudeUsage,7,DateTimeOffset.Now)=="没有找到 Claude Code","never found is not the same as switched off");
}

// Quota notices and the Claude group in settings, with made-up paths and nothing but real folders of this check on disk.
void QuotaSettings(){
 void Jobs()=>Dispatcher.UIThread.RunJobs();
 T By<T>(Window w,string id) where T:Control=>w.GetVisualDescendants().OfType<T>().First(b=>AutomationProperties.GetAutomationId(b)==id);
 string? Says(Window w,string id)=>By<TextBlock>(w,id) is {IsEffectivelyVisible:true} t?t.Text:null;
 string Spoken(Window w,string id)=>Avalonia.Automation.Peers.ControlAutomationPeer.CreatePeerForElement(By<TextBlock>(w,id).FindAncestorOfType<Spoken>()!).GetName();
 void Press(Window w,string id){By<Button>(w,id).Focus(NavigationMethod.Tab);w.KeyPress(Key.Enter,RawInputModifiers.None,PhysicalKey.Enter,null);w.KeyRelease(Key.Enter,RawInputModifiers.None,PhysicalKey.Enter,null);Jobs();}
 void Toggle(Window w,string id){var b=By<CheckBox>(w,id);b.Focus(NavigationMethod.Tab);w.KeyPress(Key.Space,RawInputModifiers.None,PhysicalKey.Space,null);w.KeyRelease(Key.Space,RawInputModifiers.None,PhysicalKey.Space,null);Jobs();}
 var saves=0;app.PrepareVisualCheck(saveAction:_=>saves++);var p=app.Controller.Prefs;var s=new SettingsWindow(app);s.Show();Jobs();
 var (low,recovery)=(By<CheckBox>(s,"alert-low"),By<CheckBox>(s,"alert-recovery"));
 Check(low is {IsChecked:true,IsEnabled:true,Content:"额度快用完时提醒我"}&&recovery is {IsChecked:true,IsEnabled:true,Content:"用完后恢复时也提醒我"}&&AutomationProperties.GetHelpText(low)=="剩 20% 和 5% 时各提醒一次。"&&saves==0,"notices are on by default");
 Toggle(s,"alert-low");Check(!p.LowQuotaAlerts&&!p.RecoveryAlerts&&!recovery.IsEnabled&&saves==1,"disable default notices together");
 saves=0;
 Toggle(s,"alert-low");Check(p is {LowQuotaAlerts:true,RecoveryAlerts:false}&&recovery is {IsEnabled:true,IsChecked:false}&&saves==1,"first notice on, second available");
 Toggle(s,"alert-recovery");Check(p is {LowQuotaAlerts:true,RecoveryAlerts:true}&&saves==2,"second notice on");
 s.RefreshColors();s.RefreshStatus();Jobs();Check(By<CheckBox>(s,"alert-low").IsChecked==true&&By<CheckBox>(s,"alert-recovery") is {IsChecked:true,IsEnabled:true}&&saves==2,"rebuild keeps the choices without saving");
 Toggle(s,"alert-low");Check(p is {LowQuotaAlerts:false,RecoveryAlerts:false}&&By<CheckBox>(s,"alert-recovery") is {IsChecked:false,IsEnabled:false}&&saves==3,"no first notice, no second one");
 // Claude cannot be found: no tab in the panel, but the group with everything needed is here.
 Check(!app.Controller.ClaudeVisible&&By<CheckBox>(s,"claude-on").IsChecked==false&&Says(s,"claude-status")=="当前状态：没有找到 Claude Code。已安装的话，请在“高级”里选择 claude.exe。"&&s.IsOpen("Claude")&&By<Button>(s,"claude-pick").IsEffectivelyVisible&&By<Button>(s,"claude-folder-pick").IsEffectivelyVisible,"claude group is there without Claude");
 Check(AutomationProperties.GetHelpText(By<CheckBox>(s,"claude-on"))=="通过 Claude Code 读取，不读登录信息。若报告对话轮次或费用，会暂停自动读取。关闭后也不再统计本机 Claude Code 的 Token。"&&Says(s,"claude-path")=="自动查找"&&Says(s,"claude-folder")=="默认位置"&&Spoken(s,"claude-path")=="Claude Code 程序，自动查找"&&Says(s,"claude-path-problem") is null&&Says(s,"claude-folder-problem") is null,"claude group by default");
 Toggle(s,"claude-on");Check(p.ClaudeEnabled==true&&saves==4&&Says(s,"claude-status")!.StartsWith("当前状态：没有找到 Claude Code"),"switched on by hand, still not found");
 // Real files and folders of this check, then ones that cannot be used.
 var dir=Directory.CreateTempSubdirectory("looppix-visual-");
 try{
  var exe=Path.Combine(dir.FullName,"claude.exe");File.WriteAllText(exe,"not a program");var home=Directory.CreateDirectory(Path.Combine(dir.FullName,"登录资料")).FullName;var before=saves;
  foreach(var bad in new[]{"",@"D:\示例\没有\claude.exe",@"\\server\share\claude.exe",Path.Combine(dir.FullName,"claude.cmd")}){s.PickClaude(bad);Jobs();Check(p.ClaudePath is null&&saves==before&&Says(s,"claude-path-problem")!.StartsWith("这个文件不能用，设置没有改"),"unusable program changes nothing: "+bad);}
  s.PickClaude(exe);Jobs();Check(p.ClaudePath==exe&&saves==before+1&&Says(s,"claude-path")==exe&&ToolTip.GetTip(By<TextBlock>(s,"claude-path")) as string==exe&&Spoken(s,"claude-path")=="Claude Code 程序，"+exe,"chosen program is shown, in full for tooltip and reader");
  Check(Says(s,"claude-path-problem")!.StartsWith("所选程序打不开"),"a chosen program that is missing is explained in place");
  before=saves;foreach(var bad in new[]{"",@"D:\示例\没有这个文件夹","relative",exe}){s.PickClaudeFolder(bad);Jobs();Check(p.ClaudeConfigDir is null&&saves==before&&Says(s,"claude-folder-problem")!.StartsWith("这个文件夹不能用，设置没有改"),"unusable folder changes nothing: "+bad);}
  s.PickClaudeFolder(home);Jobs();Check(p.ClaudeConfigDir==home&&saves==before+1&&Says(s,"claude-folder")==home&&Says(s,"claude-folder-problem") is null&&Spoken(s,"claude-folder")=="Claude Code 配置文件夹（.claude），"+home,"chosen folder is shown");
  Directory.Delete(home);s.RefreshStatus();Jobs();Check(Says(s,"claude-folder-problem")!.StartsWith("所选文件夹打不开"),"a folder removed later is explained in place");
  Press(s,"claude-auto");Press(s,"claude-folder-auto");Check(p is {ClaudePath:null,ClaudeConfigDir:null}&&Says(s,"claude-path")=="自动查找"&&Says(s,"claude-folder")=="默认位置"&&Says(s,"claude-path-problem") is null&&Says(s,"claude-folder-problem") is null&&ToolTip.GetTip(By<TextBlock>(s,"claude-path")) is null,"both go back to automatic");
 }finally{dir.Delete(true);s.Close();}
 // Pictures of the other states, and a background change ticks the box without counting as a choice.
 foreach(var (scene,part) in new[]{("ready","当前状态：留意用量"),("paused","关掉再打开"),("login","请先在 Claude Code 登录"),("unavailable","暂时读不到")}){
  saves=0;Scenes.Claude(app,scene,_=>saves++);s=new SettingsWindow(app);s.Show();Jobs();Check(By<CheckBox>(s,"claude-on").IsChecked==true&&Says(s,"claude-status")!.Contains(part)&&saves==0,"claude settings "+scene+": "+Says(s,"claude-status"));
  // Trouble that the folded choices may help with opens them; otherwise they stay away. The user may fold them again.
  var trouble=scene is "login" or "unavailable";Check(s.IsOpen("Claude")==trouble&&By<Button>(s,"claude-pick").IsEffectivelyVisible==trouble&&By<Button>(s,"claude-folder-auto").IsEffectivelyVisible==trouble&&AutomationProperties.GetName(By<Button>(s,"more-Claude"))=="Claude 高级选项，"+(trouble?"已展开":"已收起"),"claude choices with "+scene);
  Check(!s.IsOpen("Codex")&&!s.IsOpen("Antigravity"),"claude "+scene+" leaves the other groups folded");
  Press(s,"more-Claude");s.RefreshStatus();s.RefreshColors();Jobs();Check(s.IsOpen("Claude")!=trouble&&By<Button>(s,"claude-pick").IsEffectivelyVisible!=trouble&&saves==0,"the user's folding stays with "+scene);
  s.SetOpen("Claude",false);app.Controller.Claude.SetEnabled(false,userAction:false);s.RefreshStatus();Jobs();Check(By<CheckBox>(s,"claude-on").IsChecked==false&&saves==0&&app.Controller.Prefs.ClaudeEnabled is null,"background change is not a choice");
  Check(s.IsOpen("Claude")!=trouble,"not found opens the choices, unless the user folded them during the trouble before");
  Toggle(s,"claude-on");Toggle(s,"claude-on");s.SetOpen("Claude",false);s.RefreshStatus();Jobs();Check(!s.IsOpen("Claude"),"switched off by hand stays folded");Check(saves==2&&app.Controller.Prefs.ClaudeEnabled==false&&Says(s,"claude-status")=="当前状态：已关闭","switched off by hand");s.Close();
  s=new SettingsWindow(app);s.Show();Jobs();Check(!s.IsOpen("Claude")&&!By<Button>(s,"claude-pick").IsEffectivelyVisible,"settings opened with Claude switched off stay folded");s.Close();
 }
 // The same from an open window: a chosen program or folder that goes missing, but not while Claude is switched off.
 foreach(var lost in new[]{"program","folder"}){
  Scenes.Claude(app,lost=="program"?"missing":"ready");var c=app.Controller;var gone=false;c.ConfigDirValid=_=>!gone;
  if(lost=="program"){c.SetClaudeEnabled(false);}else c.Prefs.ClaudeConfigDir=@"D:\示例\登录资料";
  s=new SettingsWindow(app);s.Show();Jobs();Check(!s.IsOpen("Claude"),"folded before the "+lost+" is lost");
  if(lost=="program")c.SetClaudeEnabled(true);else gone=true;
  s.RefreshStatus();Jobs();Check(s.IsOpen("Claude")&&Says(s,lost=="program"?"claude-path-problem":"claude-folder-problem") is not null,"lost "+lost+" opens the choices and is explained");
  Check(lost!="program"||Says(s,"claude-status")=="当前状态：没有找到 Claude Code。请在“高级”里重新选择。","status points to the folded part");
  c.SetClaudeEnabled(false);s.SetOpen("Claude",false);s.RefreshStatus();Jobs();Check(!s.IsOpen("Claude"),"lost "+lost+" is no trouble once switched off");s.Close();
 }
 app.PrepareVisualCheck();
}

// Groups, folded choices, colour choices and what survives a rebuild of the settings page.
void SettingsPage(){
 void Jobs()=>Dispatcher.UIThread.RunJobs();
 T By<T>(Window w,string id) where T:Control=>w.GetVisualDescendants().OfType<T>().First(b=>AutomationProperties.GetAutomationId(b)==id);
 void Key1(Window w,Control c,Key key,PhysicalKey physical){c.Focus(NavigationMethod.Tab);w.KeyPress(key,RawInputModifiers.None,physical,null);w.KeyRelease(key,RawInputModifiers.None,physical,null);Jobs();}
 app.PrepareVisualCheck();var s=new SettingsWindow(app);s.Show();Jobs();
 var titles=s.GetVisualDescendants().OfType<Border>().Select(b=>AutomationProperties.GetAutomationId(b)).Where(x=>x?.StartsWith("group-")==true).ToArray();
 Check(titles.SequenceEqual(["group-general","group-appearance","group-alerts","group-Claude","group-Antigravity","group-Codex","group-purity","group-updates"]),"settings groups "+string.Join(",",titles));
 // Fixed English automation ids on panel footer and color editor controls.
 {var pw=new MeterWindow(app);pw.Refresh();pw.Show();Jobs();Check(AutomationProperties.GetName(By<Button>(pw,"about-open"))=="关于","about button has fixed English id");pw.Close();Jobs();}
 {var ce=s.CreateColorEditor("测试颜色","#199A61",_=>{});ce.Show();Jobs();Check(By<TextBox>(ce,"color-hex").Text=="#199A61"&&AutomationProperties.GetName(By<Button>(ce,"color-apply"))=="应用"&&By<Button>(ce,"color-preset-0") is not null,"color editor controls have fixed English ids");ce.Close();Jobs();}
 Check(!s.IsOpen("Codex")&&!s.IsOpen("Antigravity")&&!By<Button>(s,"codex-pick").IsEffectivelyVisible&&!By<Button>(s,"records-pick").IsEffectivelyVisible&&!By<Button>(s,"agy-pick").IsEffectivelyVisible,"advanced choices start folded");
 var more=By<Button>(s,"more-Codex");Check(AutomationProperties.GetName(more)=="Codex 高级选项，已收起","folded state is spoken");
 Key1(s,more,Key.Enter,PhysicalKey.Enter);Check(s.IsOpen("Codex")&&new[]{"codex-pick","codex-auto","records-pick","records-auto"}.All(id=>By<Button>(s,id).IsEffectivelyVisible)&&AutomationProperties.GetName(more)=="Codex 高级选项，已展开"&&more.IsFocused,"advanced opens by keyboard and keeps focus");
 By<TextBox>(s,"key-input").Text="half typed";var scroll=s.GetVisualDescendants().OfType<ScrollViewer>().First();scroll.Offset=new Vector(0,60);Jobs();
 Key1(s,By<Button>(s,"accent-1"),Key.Space,PhysicalKey.Space);
 var blue=By<Button>(s,"accent-1");scroll=s.GetVisualDescendants().OfType<ScrollViewer>().First();
 Check(app.Controller.Prefs.Accent=="#3478F6"&&AutomationProperties.GetName(blue)=="蓝，已选中"&&AutomationProperties.GetName(By<Button>(s,"accent-0"))=="绿"&&ToolTip.GetTip(blue) as string=="蓝（已选）","colour choice names and selection");
 Check(blue.GetVisualDescendants().OfType<Avalonia.Controls.Shapes.Path>().Count()==1&&!By<Button>(s,"accent-0").GetVisualDescendants().OfType<Avalonia.Controls.Shapes.Path>().Any(),"selected colour carries a tick");
 Check(blue.IsFocused&&((IPseudoClasses)blue.Classes).Contains(":focus-visible"),"keyboard position survives a colour change");
 Check(Math.Abs(scroll.Offset.Y-60)<=1&&s.IsOpen("Codex")&&By<Button>(s,"codex-pick").IsEffectivelyVisible&&By<TextBox>(s,"key-input").Text=="half typed","scroll, open group and typed key survive a colour change");
 s.Close();
 app.Controller.Prefs.Accent="#123456";s=new SettingsWindow(app);s.Show();Jobs();Check(AutomationProperties.GetName(By<Button>(s,"accent-own"))=="自选颜色 #123456，已选中","own colour shown as the selected one");s.Close();
 // Only a program that cannot be found opens the matching part; ordinary failures leave it folded.
 MeterService Failing(MeterState state){var m=new MeterService(_=>throw new ReaderException(state));m.Refresh();Scenes.Until(()=>!m.Busy);return m;}
 app.PrepareVisualCheck(codex:Failing(MeterState.Missing));s=new SettingsWindow(app);s.Show();Jobs();
 Check(s.IsOpen("Codex")&&!s.IsOpen("Antigravity"),"missing Codex opens its advanced part only");
 s.SetOpen("Codex",false);s.RefreshStatus();Jobs();Check(!s.IsOpen("Codex"),"a part the user folded stays folded");s.Close();
 app.PrepareVisualCheck(codex:Failing(MeterState.Unavailable));s=new SettingsWindow(app);s.Show();Jobs();Check(!s.IsOpen("Codex"),"ordinary read failure keeps it folded");s.Close();
 app.PrepareVisualCheck(new AntigravityService(demo:null));s=new SettingsWindow(app);s.Show();Jobs();Check(s.IsOpen("Antigravity")&&!s.IsOpen("Codex"),"missing Antigravity opens its advanced part only");s.Close();
 app.PrepareVisualCheck();
}

// The update group: every state, every button, and what happens while the window is closed. Nothing leaves the machine.
void Updates(){
 void Jobs()=>Dispatcher.UIThread.RunJobs();
 var saves=0;app.PrepareVisualCheck(saveAction:_=>saves++);var u=app.Controller.Updates;var p=app.Controller.Prefs;
 IEnumerable<string> Texts(Window w)=>w.GetVisualDescendants().OfType<TextBlock>().Where(t=>t.IsEffectivelyVisible).Select(t=>t.Text??"");
 T? Maybe<T>(Window w,string id) where T:Control=>w.GetVisualDescendants().OfType<T>().FirstOrDefault(b=>AutomationProperties.GetAutomationId(b)==id&&b.IsEffectivelyVisible);
 string? Said(Window w,string id)=>Maybe<TextBlock>(w,id)?.Text;
 bool Has(Window w,params string[] ids)=>ids.All(id=>Maybe<Button>(w,id) is {IsEffectivelyEnabled:true});
 bool Lacks(Window w,params string[] ids)=>ids.All(id=>Maybe<Button>(w,id) is null);
 void Press(Window w,string id){Maybe<Button>(w,id)!.Focus(NavigationMethod.Tab);w.KeyPress(Key.Enter,RawInputModifiers.None,PhysicalKey.Enter,null);w.KeyRelease(Key.Enter,RawInputModifiers.None,PhysicalKey.Enter,null);Jobs();}
 string? Focus(Window w)=>w.FocusManager?.GetFocusedElement() is Control f?AutomationProperties.GetAutomationId(f):null;
 string?[] Tray()=>app.TrayMenu().Items.Select(i=>i is NativeMenuItemSeparator?"-":((NativeMenuItem)i).Header).ToArray();
 string?[] plain=["打开面板","用量分析…","分享周报…","设置…","-","退出"];
 SettingsWindow Open(){var w=new SettingsWindow(app);w.Show();Jobs();return w;}
 string[] actions=["update-install","update-later","update-skip","update-cancel","update-retry","update-web","update-show"];
 // No key: nothing to press and nothing that suggests otherwise.
 var s=Open();
 Check(!u.Enabled&&Said(s,"update-status")=="更新功能尚未启用"&&!Maybe<Button>(s,"update-check")!.IsEnabled&&Maybe<CheckBox>(s,"update-auto") is {IsEnabled:false,IsChecked:false}&&Lacks(s,actions),"updates not enabled");
 Check(Tray().SequenceEqual(plain)&&app.UpdateNotice is null&&p.AutoCheckUpdates&&saves==0,"no notice and no saved choice without a key");
 Check(Texts(s).Contains("启动后和每天各检查一次，不会自动安装。")&&Texts(s).Contains("当前版本")&&Texts(s).Contains(MeterVersion.Name),"explanation and current version");
 // Everything below happens in the same open window, driven only by the service.
 Demo.Update(u,"idle");Jobs();Check(Has(s,"update-check")&&Said(s,"update-status")=="本次启动后还没有检查"&&Maybe<CheckBox>(s,"update-auto") is {IsEnabled:true,IsChecked:true},"enabled but not checked yet");
 Maybe<CheckBox>(s,"update-auto")!.IsChecked=false;Jobs();Check(!p.AutoCheckUpdates&&saves==1,"automatic check switched off and saved once");
 Maybe<CheckBox>(s,"update-auto")!.IsChecked=true;Jobs();Check(p.AutoCheckUpdates&&saves==2,"automatic check switched on again");
 Demo.Update(u,"checking");Jobs();Check(Said(s,"update-status")=="正在检查更新…","checking");
 Demo.Update(u,"current");Jobs();Check(Said(s,"update-status")=="已是最新版本 · 上次检查：今天 10:20"&&Lacks(s,actions),"up to date with time");
 Check(SettingsWindow.When(DateTime.Today.AddDays(-1).AddHours(9))=="昨天 09:00"&&SettingsWindow.When(new DateTime(2020,3,5,8,1,0))=="3月5日 08:01","older check times");
 Demo.Update(u,"portable");Jobs();
 Check(Texts(s).Contains("此版本未登记安装，请到发布页下载安装包。")&&Has(s,"update-web","update-skip")&&Lacks(s,"update-install","update-retry"),"portable release only offers web download");
 Demo.Update(u,"available");Jobs();
 Check(Said(s,"update-title")=="新版本 1.0.0"&&Texts(s).Contains("大小约 49 MB")&&Said(s,"update-notes")=="新增软件内更新\n网络纯净度检测更快\n修复几处显示问题"&&Has(s,"update-install","update-later","update-skip")&&Lacks(s,"update-cancel","update-retry","update-show"),"new version details");
 Check(Tray().SequenceEqual(["打开面板","用量分析…","分享周报…","设置…","有新版本 1.0.0","-","退出"]),"tray offers the new version");
 var before=saves;Press(s,"update-later");
 Check(Lacks(s,"update-install","update-skip")&&Has(s,"update-show")&&saves==before&&p.SkippedUpdateBuild==0&&u.ShouldNotify,"later folds without skipping");
 Check(Focus(s)=="update-check","focus stays in the group and off the install button");
 Press(s,"update-show");Check(Has(s,"update-install"),"folded version opens again");
 Press(s,"update-later");Press(s,"update-check");Check(Has(s,"update-install"),"checking by hand shows it again");
 Press(s,"update-install");Check(u.State==UpdateState.Downloading&&Said(s,"update-title")=="正在下载 1.0.0"&&Texts(s).Contains("42%")&&Texts(s).Contains("21 / 49 MB")&&Has(s,"update-cancel")&&Lacks(s,"update-install","update-skip","update-later")&&!Maybe<Button>(s,"update-check")!.IsEnabled&&Focus(s)=="update-cancel","downloading shows progress and cancel");
 // More data moves the numbers but keeps the same button and its focus.
 var cancel=Maybe<Button>(s,"update-cancel");u.Simulate(UpdateState.Downloading,"正在下载安装包…",u.Release,u.Release!.Package.Bytes*3/4,install:true);Jobs();
 Check(ReferenceEquals(cancel,Maybe<Button>(s,"update-cancel"))&&cancel!.IsFocused&&Texts(s).Any(t=>t is "74%" or "75%"),"progress updates in place");
 // Closing leaves the download alone; the closed window hears nothing more; a new one shows the present state.
 var stale=Said(s,"update-title");var closed=s.GetVisualDescendants().OfType<TextBlock>().First(t=>AutomationProperties.GetAutomationId(t)=="update-title");
 int Listeners()=>((Delegate?)typeof(UpdateService).GetField("Changed",System.Reflection.BindingFlags.Instance|System.Reflection.BindingFlags.NonPublic)!.GetValue(u))?.GetInvocationList().Length??0;
 var listening=Listeners();s.Close();Jobs();Check(Listeners()==listening-1&&u.State==UpdateState.Downloading,"closing settings unsubscribes and keeps downloading");
 Demo.Update(u,"preparing");Jobs();Check(closed.Text==stale,"closed window is left alone");
 s=Open();Check(Said(s,"update-title")=="正在准备安装 1.0.0"&&Has(s,"update-cancel"),"reopened window shows the present state");
 Demo.Update(u,"installing");Jobs();Check(Said(s,"update-title")=="正在安装 1.0.0"&&Lacks(s,actions),"no cancel once the installer runs");
 Demo.Update(u,"downloading");Jobs();Press(s,"update-cancel");Check(u.State==UpdateState.Cancelled&&Said(s,"update-status")!.StartsWith("已取消")&&Has(s,"update-install")&&Focus(s)=="update-check","cancel returns to the version, focus off the install button");
 foreach(var scene in new[]{"failed","interrupted"}){
  Demo.Update(u,scene);Jobs();Check(Said(s,"update-title")=="没有更新成功"&&Said(s,"update-reason")!.Contains("网络")&&Said(s,"update-reason")!.EndsWith("现在的 "+MeterVersion.Name+" 不受影响。")&&Has(s,"update-retry","update-web"),scene+" explains itself");
  Press(s,"update-retry");Check(u.State==UpdateState.Downloading,scene+" retries the installation");
 }
 Demo.Update(u,"check-failed");Jobs();Check(Said(s,"update-title")=="没能检查更新"&&Has(s,"update-retry","update-web"),"failed check");
 Press(s,"update-retry");Check(u.State==UpdateState.Current,"a failed check only checks again");
 Demo.Update(u,"failed");u.Simulate(UpdateState.Failed,"更新请求超时，请重试。",u.Release);Jobs();Press(s,"update-retry");Check(u.State==UpdateState.Available,"a failed check never installs, even with a known version");
 Demo.Update(u,"restored");Jobs();Check(Said(s,"update-title")=="没有更新成功"&&Said(s,"update-reason")!.Contains("已保留原版本")&&Has(s,"update-retry","update-web"),"rolled-back installation is reported");
 // Rollback display follows structured IsRollbackFailure, never the wording of Message; ASCII trailing period is also trimmed.
 u.Simulate(UpdateState.Failed,"Rollback notice.",previousFailure:true,rollbackFailure:true);Jobs();
 Check(Said(s,"update-title")=="没有更新成功"&&Said(s,"update-reason")!.EndsWith("可以照常使用。"),"rollback view uses structured flag regardless of message wording");
 u.Simulate(UpdateState.Failed,"上次安装失败但这是一次检查失败。",previousFailure:true,rollbackFailure:false);Jobs();
 Check(Said(s,"update-title")=="没能检查更新"&&Said(s,"update-reason")!.EndsWith("不受影响。"),"non-rollback failure never matches message prefix");
 u.Simulate(UpdateState.Current,"Up to date.",checkedAt:(DateTimeOffset)DateTime.Today.AddHours(10).AddMinutes(20));Jobs();
 Check(Said(s,"update-status")=="Up to date · 上次检查：今天 10:20","status trims ASCII period as well as Chinese period");
 u.Simulate(UpdateState.Available,"可更新到 1.0.0",Scenes.Release(app),previousFailure:true);Jobs();Check(Said(s,"update-restored")?.Contains("已还原")==true&&Has(s,"update-install"),"rollback stays visible after the next check");
 // A long description scrolls inside its own box.
 Demo.Update(u,"long-notes");Jobs();var notes=s.GetVisualDescendants().OfType<ScrollViewer>().First(v=>AutomationProperties.GetAutomationId(v)=="update-notes-scroll");
 Check(notes.Bounds.Height<=170.5&&notes.Extent.Height>notes.Viewport.Height&&Has(s,"update-install"),"long notes stay in their box, and new notes for the same build appear");
 // A rebuild (theme or colour change) keeps the folded state.
 Demo.Update(u,"available");Jobs();Press(s,"update-later");s.RefreshColors();Jobs();Check(Has(s,"update-show")&&Lacks(s,"update-install"),"folded state survives a rebuild");
 Press(s,"update-show");before=saves;Press(s,"update-skip");
 Check(p.SkippedUpdateBuild==MeterVersion.Build+1&&saves==before+1&&!u.ShouldNotify&&Lacks(s,actions)&&Said(s,"update-status")!.StartsWith("已跳过此版本")&&Tray().SequenceEqual(plain),"skip is saved and silences the notice");
 p.SkippedUpdateBuild=0;s.Close();
 // The tray entry opens settings at the group.
 Demo.Update(u,"available");app.ShowUpdate();Jobs();Jobs();s=app.Settings!;
 var group=s.GetVisualDescendants().OfType<Border>().First(b=>AutomationProperties.GetAutomationId(b)=="group-updates");var box=new Rect(group.Bounds.Size).TransformToAABB(group.TransformToVisual(s)!.Value);
 Check(box.Y>=0&&box.Bottom<=s.Bounds.Height+.5,$"tray entry shows the whole group, {box.Y:F0} to {box.Bottom:F0}");
 Press(s,"update-later");app.ShowUpdate();Jobs();Check(ReferenceEquals(s,app.Settings)&&Has(s,"update-install"),"tray entry unfolds the open window");s.Close();Jobs();
 app.PrepareVisualCheck();
}

// The way back from settings: by arrow, Esc and X, for each way in. Counts every quota read and purity check.
void SettingsBack(){
 void Jobs()=>Scenes.Settle(app);
 var time=DateTimeOffset.Now;var reads=0;var checks=0;
 var agy=new AntigravityService(_=>Task.FromResult<string?>("agy.exe"),(_,_)=>{reads++;return Task.FromResult(new Snapshot([new("g","Gemini Models","Gemini Models",50,300,null)],time,false,null));},clock:()=>time);
 app.PrepareVisualCheck(agy);var c=app.Controller;c.DemoCheck=()=>{checks++;return Task.FromResult(Demo.PurityScene("needs-key"));};
 Button? Find(Window w,string id)=>w.GetVisualDescendants().OfType<Button>().FirstOrDefault(b=>AutomationProperties.GetAutomationId(b)==id&&b.IsEffectivelyVisible);
 string? FocusId(Window w)=>w.FocusManager?.GetFocusedElement() is Control f?AutomationProperties.GetAutomationId(f):null;
 void Press(Window w,string id){Find(w,id)!.Focus(NavigationMethod.Tab);w.KeyPress(Key.Enter,RawInputModifiers.None,PhysicalKey.Enter,null);if(w.IsVisible)w.KeyRelease(Key.Enter,RawInputModifiers.None,PhysicalKey.Enter,null);Jobs();}
 void Click(Window w,Button b){var at=b.TranslatePoint(new Point(b.Bounds.Width/2,b.Bounds.Height/2),w)!.Value;w.MouseDown(at,MouseButton.Left);w.MouseUp(at,MouseButton.Left);Jobs();}
 void Esc(Window w){w.KeyPress(Key.Escape,RawInputModifiers.None,PhysicalKey.Escape,null);if(w.IsVisible)w.KeyRelease(Key.Escape,RawInputModifiers.None,PhysicalKey.Escape,null);Jobs();}
 void Tray(){app.ShowSettings();Jobs();}
 // Old enough that opening the panel would read again.
 void Later(){time+=TimeSpan.FromMinutes(10);c.DemoClock+=TimeSpan.FromMinutes(10);}
 void Quiet(){Scenes.Until(()=>!agy.Busy);Jobs();}
 string Tip(){var b=Find(app.Settings!,"settings-back")!;return AutomationProperties.GetName(b)==ToolTip.GetTip(b) as string?AutomationProperties.GetName(b)!:"name and tooltip differ";}
 app.ShowPanel();Quiet();var panel=app.Panel!;Check(reads==1&&panel.IsVisible,"opening the panel reads the old quota");
 // From the quota page.
 foreach(var way in new[]{"arrow","mouse","esc"}){
  Later();var before=reads;Press(panel,"settings-open");var s=app.Settings!;
  Check(s.IsVisible&&!panel.IsVisible&&Tip()=="返回面板（Esc）","settings replace the panel, "+way);
  if(way=="arrow")Press(s,"settings-back");else if(way=="mouse")Click(s,Find(s,"settings-back")!);else Esc(s);Quiet();
  Check(app.Settings is null&&!s.IsVisible&&ReferenceEquals(panel,app.Panel)&&panel.IsVisible&&!panel.PurityOpen&&FocusId(panel)=="settings-open",$"{way} returns to the quota page and its settings button, focus {FocusId(panel)}, panel {panel.IsVisible} active {panel.IsActive}, settings {s.IsVisible} {app.Settings is null}");
  Check(reads==before&&checks==0,way+" back reads nothing");
 }
 // From the network page, by the key button: same page, same result, no new check.
 Press(panel,"purity-open");Press(panel,"purity-check");Scenes.Until(()=>!c.Purity.Busy);panel.Refresh();Jobs();var result=c.Purity.Result;
 foreach(var way in new[]{"arrow","esc"}){
  Later();var before=reads;Press(panel,"purity-settings");Jobs();var s=app.Settings!;Check(FocusId(s)=="key-input","key button leads to the key field");
  s.GetVisualDescendants().OfType<TextBox>().First(t=>t.PasswordChar!=default).Text="half typed";
  if(way=="arrow")Press(s,"settings-back");else Esc(s);Quiet();
  Check(app.Settings is null&&ReferenceEquals(panel,app.Panel)&&panel is {IsVisible:true,PurityOpen:true}&&FocusId(panel)=="purity-settings",way+" returns to the network page");
  Check(checks==1&&reads==before&&ReferenceEquals(result,c.Purity.Result)&&!c.Purity.ResultIsPrevious&&c.Purity.State==PurityState.NeedsKey,way+" keeps the result and checks nothing");
  Check(!c.HasPurityKey,"half-typed key is dropped like on closing");
 }
 // From the tray: the arrow and Esc open the panel on its present page.
 foreach(var way in new[]{"arrow","esc"}){
  panel.Hide();Later();var old=reads;Tray();Check(Tip()=="返回面板（Esc）","the arrow names Esc from the tray too");if(way=="arrow")Press(app.Settings!,"settings-back");else Esc(app.Settings!);Quiet();
  Check(app.Settings is null&&ReferenceEquals(panel,app.Panel)&&panel is {IsVisible:true,PurityOpen:true}&&checks==1&&reads==old+1,way+" from the tray opens the panel as the tray icon does");
 }
 // Alt+F4 only closes, whichever way in.
 Press(panel,"purity-settings");app.Settings!.Close();Jobs();Check(app.Settings is null&&!panel.IsVisible,"Alt+F4 after the panel leaves it hidden");
 Tray();app.Settings!.Close();Jobs();Check(app.Settings is null&&!panel.IsVisible,"Alt+F4 after the tray leaves the panel hidden");
 // No title bar: the free strip at the top moves the window, the arrow does not. Covered windows are found in the taskbar.
 Tray();{var s=app.Settings!;var drags=0;s.drag=_=>drags++;var top=s.GetVisualDescendants().OfType<Border>().First(b=>AutomationProperties.GetAutomationId(b)=="settings-top");
  Check(s.WindowDecorations==WindowDecorations.None&&s.ShowInTaskbar&&!s.Topmost&&s.Content is Border{CornerRadius.TopLeft:14,BorderThickness.Top:>0},"settings have the panel's edge and no title bar");
  void Down(Point at,MouseButton button=MouseButton.Left){s.MouseDown(at,button);s.MouseUp(at,button);Jobs();}
  Down(new(300,20));Down(new(60,24));Check(drags==2&&top.Bounds.Height==48,"free strip and heading move the window");Down(new(300,20),MouseButton.Right);Down(new(300,120));Check(drags==2,"nothing else moves it");
  Click(s,Find(s,"settings-back")!);Quiet();Check(drags==2&&app.Settings is null&&panel.IsVisible,"the arrow is still a button");}
 panel.Hide();
 // The latest way in counts, in the same window.
 Tray();var open=app.Settings!;app.ShowPanel();Jobs();Press(panel,"purity-settings");Check(ReferenceEquals(open,app.Settings)&&!panel.IsVisible&&Tip()=="返回面板（Esc）","panel entry takes over an open window");
 Later();var last=reads;Tray();Check(ReferenceEquals(open,app.Settings),"tray entry takes over an open window");Esc(open);Quiet();Check(app.Settings is null&&panel.IsVisible&&reads==last+1,"esc follows the latest entry");panel.Hide();
 // With the panel already open beside settings, the arrow must not hide it or make a second one.
 Tray();app.ShowPanel();Jobs();Press(app.Settings!,"settings-back");Check(app.Settings is null&&ReferenceEquals(panel,app.Panel)&&panel.IsVisible,"arrow keeps an already open panel");
 // Clicking twice, also on a window that is already gone.
 Press(panel,"purity-settings");open=app.Settings!;var arrow=Find(open,"settings-back")!;
 for(var i=0;i<3;i++)arrow.RaiseEvent(new Avalonia.Interactivity.RoutedEventArgs(Button.ClickEvent));Jobs();
 Check(app.Settings is null&&ReferenceEquals(panel,app.Panel)&&panel.IsVisible,"repeated clicks return once");
 for(var i=0;i<4;i++){app.ShowSettings(fromPanel:true);app.LeaveSettings();}Jobs();Check(app.Settings is null&&ReferenceEquals(panel,app.Panel)&&panel.IsVisible,"quick changes end on one panel");
 // A colour window on top is finished first.
 app.ShowSettings(fromPanel:true);Jobs();open=app.Settings!;Press(open,"accent-pick");Check(open.OwnedWindows.Count==1,"colour window opens");
 arrow=Find(open,"settings-back")!;arrow.RaiseEvent(new Avalonia.Interactivity.RoutedEventArgs(Button.ClickEvent));Jobs();Check(ReferenceEquals(open,app.Settings)&&open.IsVisible&&open.OwnedWindows.Count==1&&!panel.IsVisible,"arrow waits for the colour window");
 app.ShowSettings();Jobs();Check(ReferenceEquals(open,app.Settings)&&open.OwnedWindows.Count==1,"another entry leaves the colour window alone");
 open.OwnedWindows[0].Close();Jobs();Press(open,"settings-back");Check(app.Settings is null&&panel.IsVisible,"arrow works again afterwards");
 app.ShowSettings();Jobs();open=app.Settings!;Press(open,"accent-pick");open.Close();Jobs();Check(app.Settings is null,"closing settings takes the colour window along");
 // A rebuild keeps the arrow, its words and the keyboard on it.
 app.ShowSettings(fromPanel:true);Jobs();open=app.Settings!;Find(open,"settings-back")!.Focus(NavigationMethod.Tab);open.RefreshColors();Jobs();Check(FocusId(open)=="settings-back"&&Tip()=="返回面板（Esc）","rebuild keeps the arrow focused");
 Esc(open);
 // A panel closed for good is replaced by one new panel.
 app.ShowSettings(fromPanel:true);panel.Close();Jobs();Press(app.Settings!,"settings-back");Check(app.Panel is {IsVisible:true} fresh&&!ReferenceEquals(fresh,panel),"closed panel is made anew");panel=app.Panel!;
 // An update goes on by itself.
 foreach(var scene in new[]{"downloading","preparing","installing"}){
  Demo.Update(c.Updates,scene);Jobs();var state=c.Updates.State;app.ShowUpdate(fromPanel:true);Jobs();Jobs();Press(app.Settings!,"settings-back");
  Check(app.Settings is null&&panel.IsVisible&&c.Updates.State==state,"back during "+scene);Demo.Update(c.Updates,scene);Jobs();
 }
 Demo.Update(c.Updates,"available");Jobs();panel.Refresh();Jobs();Press(panel,"settings-open");Jobs();Check(app.Settings is not null&&Tip()=="返回面板（Esc）","notice entry counts as the panel");Esc(app.Settings!);Check(app.Settings is null&&panel.IsVisible,"esc after the notice entry");
 // Same arrow as on the network page.
 panel.OpenPurity();app.ShowSettings();Jobs();var (a,b)=(Find(app.Settings!,"settings-back")!,(Button?)null);app.ShowPanel();Jobs();b=Find(panel,"purity-back")!;
 string Shape(Button x)=>x.Bounds.Size+"|"+x.CornerRadius+"|"+x.Padding+"|"+((Avalonia.Controls.Shapes.Path)x.Content!).Bounds.Size+"|"+((Avalonia.Controls.Shapes.Path)x.Content!).Data!.Bounds+"|"+x.Focusable+x.IsTabStop;
 Check(Shape(a)==Shape(b),"both arrows look the same: "+Shape(a)+" / "+Shape(b));
 app.Settings!.Close();panel.Close();Jobs();Check(app.Panel is null&&app.Settings is null,"everything closed");
}

// The comparison on the network page: what a line says, and typing a name while everything around it goes on.
void Comparing(){
 void Jobs(){Dispatcher.UIThread.RunJobs();AvaloniaHeadlessPlatform.ForceRenderTimerTick(3);Dispatcher.UIThread.RunJobs();}
 app.PrepareVisualCheck();var c=app.Controller;c.CompareOpen=true;Scenes.Run(app,PurityState.Ready,Demo.Purity(PurityGrade.A) with{Ip="203.0.113.99",CountryCode=null,Region=null,City=null,Provider=null});
 var w=new MeterWindow(app);w.OpenPurity();w.Show();Jobs();
 void Changed(){w.Refresh();}c.Changed+=Changed;
 Control[] Part()=>w.GetVisualDescendants().OfType<Control>().Where(x=>Scenes.Compared(x)&&x.IsEffectivelyVisible).ToArray();
 string[] Texts()=>Part().OfType<TextBlock>().Select(t=>t.Text??"").ToArray();
 T By<T>(string id) where T:Control=>w.GetVisualDescendants().OfType<T>().First(x=>AutomationProperties.GetAutomationId(x)==id);
 TextBox? Box()=>w.GetVisualDescendants().OfType<TextBox>().SingleOrDefault();string? Focus()=>w.FocusManager?.GetFocusedElement() is Control f?AutomationProperties.GetAutomationId(f):null;
 void Hit(Key key,PhysicalKey physical){w.KeyPress(key,RawInputModifiers.None,physical,null);if(w.IsVisible)w.KeyRelease(key,RawInputModifiers.None,physical,null);Jobs();}
 void Pencil(string id){By<Button>("compare-rename-"+id).Focus(NavigationMethod.Tab);Hit(Key.Enter,PhysicalKey.Enter);}
 Point Middle(Control b)=>b.TranslatePoint(new Point(b.Bounds.Width/2,b.Bounds.Height/2),w)!.Value;
 // Addresses stay out of the texts, the tooltips and what is read out, even where the address is the only name.
 void NoAddress(string when){var all=Part().SelectMany(x=>new[]{(x as TextBlock)?.Text,ToolTip.GetTip(x) as string,Avalonia.Automation.Peers.ControlAutomationPeer.CreatePeerForElement(x).GetName(),(x as TextBox)?.Text}).OfType<string>().ToArray();
  Check(all.Length>5&&!all.Any(t=>t.Contains("203.")||t.Contains("•")||t.Contains('*')),"no address in the comparison, "+when);}
 Check(Texts().Contains("未知线路")&&Texts().Contains("地区未知")&&Texts().Contains("换节点后再检测一次，就会加到这里")&&!Texts().Contains("最干净"),"one unknown exit: "+string.Join('|',Texts()));NoAddress("unknown exit");
 // Unknown exit opens an empty rename box; literally typing "未知线路" saves it as a custom name and reopens filled.
 var unknownId=c.PurityComparisons.Single().Id;
 Pencil(unknownId);Check(Box()!.Text=="","unknown exit rename box starts empty");
 w.KeyTextInput("未知线路");Hit(Key.Enter,PhysicalKey.Enter);
 Check(c.PurityComparisons.Single() is {HasCustomName:true,CustomName:"未知线路"},"typing unknown-line label saves as custom name");
 Pencil(unknownId);Check(Box()!.Text=="未知线路","custom name equal to fallback wording reopens filled");Hit(Key.Escape,PhysicalKey.Escape);
 // Provider-only exit without a country keeps HasAutoName=true and prefills provider while showing "地区未知".
 Scenes.Run(app,PurityState.Ready,Demo.Purity(PurityGrade.A) with{Ip="203.0.113.98",CountryCode=null,Region=null,City=null,Provider="仅运营商节点"});Jobs();
 var providerOnly=c.PurityComparisons.Single(x=>x.Provider=="仅运营商节点");
 Check(providerOnly is {HasAutoName:true,RegionText:null}&&Texts().Contains("仅运营商节点")&&Texts().Contains("地区未知"),"provider-only exit shows provider name and unknown region");
 Pencil(providerOnly.Id);Check(Box()!.Text=="仅运营商节点","provider-only rename box prefills auto name");Hit(Key.Escape,PhysicalKey.Escape);
 c.ClearPurityComparisons();Jobs();Check(Part().Length==0,"nothing to compare, nothing shown");
 Demo.Compare(c,5);Jobs();var items=c.PurityComparisons;NoAddress("five exits");
 foreach(var text in new[]{"日本 1","美国家宽","新加坡 · 示例机房","备用线路 2","日本 · 东京","6/6 通","4/6 通","约 145 毫秒","不支持地区","最干净","A+","只留最近 5 条，不写入电脑，退出软件就清空"})Check(Texts().Contains(text),"comparison shows "+text);
 Check(items.Count==5&&Texts().Count(t=>t=="最干净")==1&&items[0].IsCleanest&&Part().OfType<TextBlock>().Where(t=>t.Text!.EndsWith("毫秒")).All(t=>ToolTip.GetTip(t) as string=="只测了一次，会有波动"),"one cleanest, delays explained");
 Check(Part().OfType<TextBlock>().Where(t=>AutomationProperties.GetAutomationId(t)?.StartsWith("compare-title-")==true).All(t=>ToolTip.GetTip(t) as string==t.Text&&t.TextTrimming!=TextTrimming.None),"long names are shortened, the tooltip has them whole");
 Check(Part().OfType<Spoken>().Select(s=>Avalonia.Automation.Peers.ControlAutomationPeer.CreatePeerForElement(s).GetName()).Contains("日本 1，最干净，日本 · 东京，6 个网站里有 6 个连得通，约 145 毫秒，96 分，等级 A+"),"a line is read out as one sentence");
 // Typing while quota, progress and a finished check come in: same box, same text, same caret, nothing moves.
 w.MaxHeight=520;Jobs();var second=items[1].Id;var height=w.Bounds.Height;var view=w.GetVisualDescendants().OfType<ScrollViewer>().First();var extent=view.Extent.Height;
 Pencil(second);var box=Box()!;Check(box.IsFocused&&box.Text==MeterWindow.ShownName(items[1])&&box.SelectedText==box.Text,"pencil opens the name, all selected");
 view=w.GetVisualDescendants().OfType<ScrollViewer>().First();Check(Math.Abs(view.Extent.Height-extent)<=.5&&w.Bounds.Height==height,$"editing keeps the height, {view.Extent.Height:F1} / {extent:F1}");NoAddress("while renaming");
 w.KeyTextInput("东京办公室");Jobs();box.CaretIndex=2;var place=view.Offset.Y;
 var hold=new TaskCompletionSource<(PurityState,PurityResult?)>();c.DemoClock+=TimeSpan.FromMinutes(5);c.DemoReport=null;c.DemoCheck=()=>hold.Task;_=c.CheckPurityAsync();Scenes.Until(()=>c.DemoReport is not null);Jobs();
 foreach(var i in new[]{0,1,2,3,4,5}){c.DemoReport!(Demo.Step(Demo.Purity(PurityGrade.A).Sites[i]));Jobs();}
 hold.SetResult(Demo.PurityScene("two-exits"));Scenes.Until(()=>!c.Purity.Busy);c.Save();w.Refresh();Jobs();
 Check(ReferenceEquals(box,Box())&&box is {IsFocused:true,Text:"东京办公室",CaretIndex:2}&&Math.Abs(view.Offset.Y-place)<=.5&&w.Bounds.Height==height,$"typing survives refreshes: {Box()?.Text} {box.CaretIndex} {view.Offset.Y:F0}/{place:F0}");
 // The new result pushed the oldest line out; the edited one is still there.
 Hit(Key.Enter,PhysicalKey.Enter);Check(Box() is null&&c.PurityComparisons.Any(x=>x.Id==second&&x.DisplayName=="东京办公室")&&Texts().Contains("东京办公室")&&Focus()=="compare-rename-"+second&&w.PurityOpen,"enter saves and the keyboard is back on the pencil, focus "+Focus());
 Check(w.GetVisualDescendants().OfType<TextBlock>().Any(t=>AutomationProperties.GetAutomationId(t)=="purity-score"),"and the finished result appears");
 // Esc gives up the name only; the next Esc leaves the page.
 Pencil(second);w.KeyTextInput("算了");Hit(Key.Escape,PhysicalKey.Escape);Check(Box() is null&&w is {IsVisible:true,PurityOpen:true}&&Texts().Contains("东京办公室")&&Focus()=="compare-rename-"+second,"esc keeps the old name and the page");
 // Home and End move in the text, not the page.
 Pencil(second);place=w.GetVisualDescendants().OfType<ScrollViewer>().First().Offset.Y;Hit(Key.Home,PhysicalKey.Home);Hit(Key.Up,PhysicalKey.ArrowUp);Hit(Key.PageUp,PhysicalKey.PageUp);Check(w.GetVisualDescendants().OfType<ScrollViewer>().First().Offset.Y==place&&Box() is not null,"keys in the name do not scroll the page");Hit(Key.Escape,PhysicalKey.Escape);
 // Clicking elsewhere saves, and the click still does its work.
 var checksBefore=0;c.DemoCheck=()=>{checksBefore++;return Task.FromResult(Demo.PurityScene("two-exits"));};c.DemoClock+=TimeSpan.FromMinutes(5);w.Refresh();Jobs();w.MaxHeight=2000;Jobs();
 Pencil(second);w.KeyTextInput("点别处");Jobs();var at=Middle(By<Button>("purity-check"));w.MouseDown(at,MouseButton.Left);Jobs();c.Save();Jobs();w.MouseUp(at,MouseButton.Left);Scenes.Until(()=>!c.Purity.Busy);Jobs();
 Check(checksBefore==1&&Box() is null&&c.PurityComparisons.Any(x=>x.DisplayName=="点别处")&&Texts().Contains("点别处"),$"a click elsewhere saves the name and still counts, {checksBefore}");
 // From one pencil to the next, Tab, hiding and leaving the page save as well.
 var third=c.PurityComparisons.First(x=>x.Id!=second).Id;Pencil(second);w.KeyTextInput("第一");at=Middle(By<Button>("compare-rename-"+third));w.MouseDown(at,MouseButton.Left);Jobs();w.MouseUp(at,MouseButton.Left);Jobs();
 Check(c.PurityComparisons.Any(x=>x.DisplayName=="第一")&&w.Renaming&&Box()!.IsFocused&&Box()!.Text==MeterWindow.ShownName(c.PurityComparisons.Single(x=>x.Id==third)),"straight on to another name");
 w.KeyTextInput("第二");Hit(Key.Tab,PhysicalKey.Tab);Check(!w.Renaming&&Box() is null&&c.PurityComparisons.Single(x=>x.Id==third).DisplayName=="第二"&&Focus() is not null,"tab saves, focus "+Focus());
 Pencil(third);w.KeyTextInput("收起");w.Hide();Jobs();w.Show();Jobs();Check(Box() is null&&Texts().Contains("收起"),"hiding the panel saves");
 Pencil(third);w.KeyTextInput("离开");at=Middle(By<Button>("purity-back"));w.MouseDown(at,MouseButton.Left);w.MouseUp(at,MouseButton.Left);Jobs();Check(!w.PurityOpen&&c.PurityComparisons.Any(x=>x.DisplayName=="离开"),"leaving the page saves");w.OpenPurity();Jobs();
 // Automatic names stay automatic, long ones are cut by characters, empty ones go back.
 var auto=c.PurityComparisons.First(x=>!x.HasCustomName);Pencil(auto.Id);Hit(Key.Enter,PhysicalKey.Enter);Check(!c.PurityComparisons.Single(x=>x.Id==auto.Id).HasCustomName,"unchanged automatic name stays automatic");
 Pencil(auto.Id);w.KeyTextInput(string.Concat(Enumerable.Repeat("👩‍💻",20)));Hit(Key.Enter,PhysicalKey.Enter);Check(new System.Globalization.StringInfo(c.PurityComparisons.Single(x=>x.Id==auto.Id).DisplayName).LengthInTextElements is >5 and <=16,"long names are cut between characters");
 Pencil(auto.Id);Box()!.Text="";Hit(Key.Enter,PhysicalKey.Enter);Check(!c.PurityComparisons.Single(x=>x.Id==auto.Id).HasCustomName,"empty name goes back to the automatic one");
 // Deleting one line and all of them.
 var last=c.PurityComparisons[^1].Id;var next=c.PurityComparisons[^2].Id;By<Button>("compare-remove-"+last).Focus(NavigationMethod.Tab);Hit(Key.Enter,PhysicalKey.Enter);Check(c.PurityComparisons.All(x=>x.Id!=last)&&Focus()=="compare-remove-"+next,"delete moves on to the next line, focus "+Focus());
 c.DemoClock+=TimeSpan.FromMinutes(5);w.Refresh();Jobs();By<Button>("compare-clear").Focus(NavigationMethod.Tab);Hit(Key.Enter,PhysicalKey.Enter);Check(c.PurityComparisons.Count==0&&Part().Length==0&&c.Purity.Result is not null&&Focus()=="purity-check","clear leaves the result, focus "+Focus());
 Hit(Key.Escape,PhysicalKey.Escape);Check(!w.PurityOpen&&w.IsVisible,"esc leaves the page as before");c.Changed-=Changed;w.Close();app.PrepareVisualCheck();
 // Always the last part, with only the disclaimer below it where there is one; folded or not makes no difference.
 foreach(var (scene,lines) in new[]{("one",1),("five",5),("running",5),("failed",5),("previous",5),("folded-one",0),("folded",0),("folded-running",0),("folded-failed",0),("folded-previous",0)}){
  w=(MeterWindow)Scenes.All(app).First(x=>x.Name=="purity-compare-"+scene).Open();w.Show();Jobs();
  var body=(StackPanel)w.GetVisualDescendants().OfType<StackPanel>().First(p=>AutomationProperties.GetAutomationId(p)=="compare").Parent!;var parts=body.Children.ToList();
  var at0=parts.FindIndex(p=>AutomationProperties.GetAutomationId(p)=="compare");var button=parts.FindIndex(p=>p.GetSelfAndVisualDescendants().Any(b=>b is Button&&AutomationProperties.GetAutomationId((Button)b)=="purity-check"));
  var bare=scene.EndsWith("running")||scene.EndsWith("failed");
  Check((!bare||at0==button+(scene.EndsWith("running")?2:1))&&Math.Abs(parts[at0].Bounds.Top-parts[at0-1].Bounds.Bottom-12)<=.5,$"comparison place while {scene}: {button} {at0} {parts[at0].Bounds.Top-parts[at0-1].Bounds.Bottom:F1}");
  Check(bare?at0==parts.Count-1:at0==parts.Count-2&&at0>button+2&&parts[at0-1] is TextBlock{Text:{} fine}&&fine.StartsWith("运营商")&&parts[^1] is TextBlock{Text:{} end}&&end.StartsWith("结果仅供参考"),"what is around the comparison while "+scene);
  var tools=w.GetVisualDescendants().OfType<Button>().Where(b=>AutomationProperties.GetAutomationId(b) is {} id&&(id.StartsWith("compare-rename-")||id.StartsWith("compare-remove-"))).ToArray();
  Rect At(Visual v)=>new Rect(v.Bounds.Size).TransformToAABB(v.TransformToVisual(w)!.Value);
  Check(tools.Length==lines*2&&tools.All(b=>b.Bounds.Width>=28&&b.Bounds.Height>=32)&&tools.Zip(tools.Skip(1)).All(p=>!At(p.First).Inflate(-.1).Intersects(At(p.Second))),"every line shown, its buttons large and apart: "+scene);
  // By keyboard: the line itself, clear, then line by line. Folded, Tab goes on to the start of the page.
  w.FocusById("compare-toggle");var order=new List<string>();for(var i=0;i<(lines==0?1:lines*2+1);i++){Hit(Key.Tab,PhysicalKey.Tab);order.Add(Focus()??"");}
  Check(lines==0?!order[0].StartsWith("compare-"):order.SequenceEqual(app.Controller.PurityComparisons.SelectMany(x=>new[]{"compare-rename-"+x.Id,"compare-remove-"+x.Id}).Prepend("compare-clear")),"keyboard order while "+scene+": "+string.Join(' ',order.Take(4)));
  w.Close();Jobs();
 }
 app.PrepareVisualCheck();
}
// The comparison folds into one line, remembered while the program runs and nowhere else.
void Folding(){
 void Jobs(){Dispatcher.UIThread.RunJobs();AvaloniaHeadlessPlatform.ForceRenderTimerTick(3);Dispatcher.UIThread.RunJobs();}
 var saves=0;app.PrepareVisualCheck(saveAction:_=>saves++);var c=app.Controller;Scenes.Run(app,PurityState.Ready,Demo.PurityScene("partial").Result! with{Ip="203.0.113.11"});c.ClearPurityComparisons();
 var w=new MeterWindow(app);w.OpenPurity();w.Show();w.MaxHeight=420;Jobs();void Changed()=>w.Refresh();c.Changed+=Changed;
 Control? Find(string id)=>w.GetVisualDescendants().OfType<Control>().FirstOrDefault(x=>AutomationProperties.GetAutomationId(x)==id);
 string? Focus()=>w.FocusManager?.GetFocusedElement() is Control f?AutomationProperties.GetAutomationId(f):null;string Said()=>AutomationProperties.GetName(Find("compare-toggle")!)!;
 string[] Texts()=>Find("compare")!.GetVisualDescendants().OfType<TextBlock>().Where(t=>t.IsEffectivelyVisible).Select(t=>t.Text??"").ToArray();
 void Hit(Key key,PhysicalKey physical){w.KeyPress(key,RawInputModifiers.None,physical,null);w.KeyRelease(key,RawInputModifiers.None,physical,null);Jobs();}
 ScrollViewer View()=>w.GetVisualDescendants().OfType<ScrollViewer>().First();Rect At(Control x)=>new Rect(x.Bounds.Size).TransformToAABB(x.TransformToVisual(w)!.Value);
 void Click(Control x){var at=At(x).Center;w.MouseDown(at,MouseButton.Left);w.MouseUp(at,MouseButton.Left);Jobs();}
 Check(Find("compare") is null,"nothing compared, no line");Demo.Compare(c,1);Jobs();
 Check(!c.CompareOpen&&Texts().SequenceEqual(["本次检测对比","1 条","展开","日本 1","96"])&&Said()=="本次检测对比，1 条，日本 1，96 分，已收起","one exit: "+Said()+" "+string.Join('|',Texts()));
 c.ClearPurityComparisons();Demo.Compare(c,5);Jobs();var best=c.PurityComparisons.First(x=>x.IsCleanest);
 Check(Texts().SequenceEqual(["本次检测对比","5 条","展开","日本 1","最干净 96"])&&Said()=="本次检测对比，5 条，最干净的是 日本 1，96 分，已收起"&&Find("compare-clear") is null&&Find("compare-rename-"+best.Id) is null,"folded: "+Said()+" "+string.Join('|',Texts()));
 // The whole line is the button, also by Enter and Space; the list comes into view and the line stays there.
 Check(Math.Abs(Find("compare-toggle")!.Bounds.Width-296)<=.5&&Find("compare-toggle")!.Bounds.Height>=32,"the whole line can be pressed");
 foreach(var (key,physical) in new[]{(Key.Enter,PhysicalKey.Enter),(Key.Space,PhysicalKey.Space)}){
  View().Offset=default;Jobs();((Button)Find("compare-toggle")!).Focus(NavigationMethod.Tab);Hit(key,physical);
  Check(c.CompareOpen&&Focus()=="compare-toggle"&&Said().EndsWith("，已展开")&&Texts().Contains("收起")&&Find("compare-clear") is not null,key+" opens, "+Focus()+" "+Said());
  var line=At(Find("compare-toggle")!);var row=At(Find("compare-rename-"+best.Id)!);var whole=At(Find("compare")!);Check(line.Top>=0&&row.Bottom<=w.Bounds.Height&&(whole.Bottom<=w.Bounds.Height||line.Top<=12),$"{key}: the list is in view, {line.Top:F0} {row.Bottom:F0} {whole.Bottom:F0}/{w.Bounds.Height:F0}");
  Hit(key,physical);Check(!c.CompareOpen&&Focus()=="compare-toggle"&&Find("compare-clear") is null&&At(Find("compare-toggle")!).Bottom<=w.Bounds.Height,key+" folds again");}
 // By mouse, and with room for everything the page does not scroll.
 Find("compare-toggle")!.BringIntoView();Jobs();Click(Find("compare-toggle")!);Check(c.CompareOpen,"a click opens");
 // Remembered over the page, the panel, a new panel and a new check; the settings hear nothing of it.
 w.ClosePurity();Jobs();w.OpenPurity();Jobs();Check(Find("compare-clear") is not null,"open after leaving the page");w.Hide();Jobs();w.Show();Jobs();Check(Find("compare-clear") is not null,"open after hiding the panel");
 c.DemoClock+=TimeSpan.FromMinutes(5);c.DemoCheck=()=>Task.FromResult(Demo.PurityScene("two-exits"));_=c.CheckPurityAsync();Scenes.Until(()=>!c.Purity.Busy);Jobs();Check(Find("compare-clear") is not null,"open after another check");
 var other=new MeterWindow(app);other.OpenPurity();other.Show();Jobs();Check(other.GetVisualDescendants().OfType<Button>().Any(b=>AutomationProperties.GetAutomationId(b)=="compare-clear"),"open in a new panel");other.Close();Jobs();Check(saves==0&&!System.Text.Json.JsonSerializer.Serialize(c.Prefs).Contains("ompare"),"not written down");
 // Folding while a name is typed keeps the name, by mouse as by code.
 w.MaxHeight=2000;Jobs();var id=c.PurityComparisons[1].Id;w.BeginRename(c.PurityComparisons[1]);Jobs();w.KeyTextInput("收起前");Jobs();Click(Find("compare-toggle")!);
 Check(!c.CompareOpen&&!w.Renaming&&c.PurityComparisons.Single(x=>x.Id==id).DisplayName=="收起前"&&Find("compare-name") is null&&Focus()=="compare-toggle","folding saves the name, focus "+Focus());
 // A name that does not fit is left out or shortened, the score never; the tooltip has it whole.
 c.RenamePurityComparison(c.PurityComparisons.First(x=>x.IsCleanest).Id,"名字特别特别长的一条备用线路甲");Jobs();
 Check(Texts().Any(t=>t.StartsWith("最干净 "))&&(ToolTip.GetTip(Find("compare-toggle")!) as string)!.StartsWith("名字特别特别长的一条备用线路甲，"),"long name: "+ToolTip.GetTip(Find("compare-toggle")!));
 Check(!Said().Contains("203.")&&!Texts().Any(t=>t.Contains("203.")),"no address in the line");
 c.Changed-=Changed;w.Close();app.PrepareVisualCheck();Check(!app.Controller.CompareOpen,"folded at the next start");
}
// Codex not found: from the page straight to where its program is chosen.
void CodexSettings(){
 void Jobs(){Dispatcher.UIThread.RunJobs();AvaloniaHeadlessPlatform.ForceRenderTimerTick(3);Dispatcher.UIThread.RunJobs();}
 foreach(var state in new[]{MeterState.Missing,MeterState.Login}){
  var m=new MeterService(_=>throw new ReaderException(state));m.Refresh();Scenes.Until(()=>!m.Busy);app.PrepareVisualCheck(codex:m);app.Controller.Prefs.SelectedTool="codex";app.Controller.Prefs.ToolChosen=true;
  app.ShowPanel();Jobs();if(app.Panel?.IsVisible!=true){app.ShowPanel();Jobs();}
  var open=app.Panel!.GetVisualDescendants().OfType<Button>().FirstOrDefault(b=>AutomationProperties.GetName(b)=="打开设置");Check((open is not null)==(state==MeterState.Missing),"way to settings when Codex is "+state);
  if(open is not null){
   open.RaiseEvent(new Avalonia.Interactivity.RoutedEventArgs(Button.ClickEvent));Jobs();var s=app.Settings!;
   var pick=s.GetVisualDescendants().OfType<Button>().First(b=>AutomationProperties.GetAutomationId(b)=="codex-pick");var at=new Rect(pick.Bounds.Size).TransformToAABB(pick.TransformToVisual(s)!.Value);
   Check(s.IsOpen("Codex")&&pick.IsEffectivelyVisible&&new Rect(s.Bounds.Size).Contains(at)&&s.FocusManager?.GetFocusedElement() is Button f&&AutomationProperties.GetAutomationId(f)=="more-Codex","settings show the choice of codex.exe, "+at);
   app.LeaveSettings();Jobs();Scenes.Until(()=>app.Settings is null);Jobs();
  }
  app.Panel?.Close();Jobs();
 }
 app.PrepareVisualCheck();
}
// Rebuilding a window must not take the keyboard away from where it was.
void Keyboard(){
 void Jobs(){Dispatcher.UIThread.RunJobs();AvaloniaHeadlessPlatform.ForceRenderTimerTick(3);Dispatcher.UIThread.RunJobs();}
 string? On(Window w)=>w.FocusManager?.GetFocusedElement() is Control f?AutomationProperties.GetAutomationId(f):null;
 Control Id(Window w,string id)=>w.GetVisualDescendants().OfType<Control>().First(c=>AutomationProperties.GetAutomationId(c)==id);
 void Hit(Window w,Key key,PhysicalKey physical){w.KeyPress(key,RawInputModifiers.None,physical,null);if(w.IsVisible)w.KeyRelease(key,RawInputModifiers.None,physical,null);Jobs();}
 void Enter(Window w,string id){Id(w,id).Focus(NavigationMethod.Tab);Hit(w,Key.Enter,PhysicalKey.Enter);}
 app.PrepareVisualCheck();var c=app.Controller;c.Usage=Demo.Tasks();var a=new AnalysisWindow(app);a.Select(null,null);a.Show();Jobs();
 foreach(var id in new[]{"usage-by-conversation","usage-by-task","usage-Claude","usage-Codex"}){Enter(a,id);Check(On(a)==id,"analysis keeps the keyboard on "+id+", now "+On(a));}
 var project=a.GetVisualDescendants().OfType<Button>().Select(b=>AutomationProperties.GetAutomationId(b)).First(x=>x?.StartsWith("usage-project-")==true&&x!="usage-project-")!;Enter(a,project);Check(On(a)==project,"and on the project");
 var rank=a.GetVisualDescendants().OfType<Button>().Select(b=>AutomationProperties.GetAutomationId(b)).First(x=>x?.StartsWith("usage-rank-")==true)!;Enter(a,rank);Check(On(a)==rank&&Id(a,"usage-detail-close").IsVisible,"and on the opened task");
 Enter(a,"usage-detail-close");Check(On(a)==rank,"closing the details goes back to the task, now "+On(a));
 Enter(a,rank);Id(a,"usage-detail-close").Focus(NavigationMethod.Tab);Hit(a,Key.Escape,PhysicalKey.Escape);Check(a.IsVisible&&On(a)==rank,"so does Esc");
 a.Refresh();Jobs();Check(On(a)==rank,"new records leave it there");
 var range=(ComboBox)Id(a,"usage-range");range.Focus(NavigationMethod.Tab);Hit(a,Key.Down,PhysicalKey.ArrowDown);Check(((ComboBox)Id(a,"usage-range")).SelectedIndex==2&&On(a)=="usage-range","ranges by arrow keys, now "+On(a));
 range=(ComboBox)Id(a,"usage-range");range.IsDropDownOpen=true;Jobs();a.Refresh();Jobs();Check(ReferenceEquals(range,Id(a,"usage-range"))&&range.IsDropDownOpen,"an open list stays open");
 range.IsDropDownOpen=false;Jobs();Check(!ReferenceEquals(range,Id(a,"usage-range"))&&((ComboBox)Id(a,"usage-range")).SelectedIndex==2,"and is brought up to date when closed");a.Close();
 // Without records there is a reason and no zeros, as for Claude.
 string[] Words()=>a.GetVisualDescendants().OfType<TextBlock>().Where(t=>t.IsEffectivelyVisible).Select(t=>t.Text??"").ToArray();
 var records=c.Usage;foreach(var (files,says) in new[]{(0,"暂未找到可读取的任务记录"),(3,"这段时间没有已结束的任务，可切换时间范围。")}){c.Usage=new([],files,0,0,0,0);a=new AnalysisWindow(app);a.Select(null,null);a.Show();Jobs();Check(Words().Contains(says)&&!Words().Any(t=>t.StartsWith("0 Token")||t.StartsWith("占全部")),"empty Codex analysis: "+string.Join('|',Words()));a.Close();}c.Usage=records;
 var w=new MeterWindow(app);w.SelectTool(QuotaToolId.Codex);w.Show();Jobs();
 foreach(var id in new[]{"by-task","by-project"}){Enter(w,id);Check(On(w)==id,"panel keeps the keyboard on "+id+", now "+On(w));}w.Close();
 // The small dialogs: text in the chosen size, closed by Enter or Esc, the button in view on a low screen.
 foreach(var size in new[]{"standard","extraLarge"})foreach(var key in new[]{Key.Escape,Key.Enter}){
  c.Prefs.FontSize=size;var d=app.About();d.Show();d.MaxHeight=300;Jobs();foreach(var problem in Layout.Problems(d,true))Check(false,"about "+size+": "+problem);
  var close=Id(d,"dialog-close");Check(new Rect(d.Bounds.Size).Contains(new Rect(close.Bounds.Size).TransformToAABB(close.TransformToVisual(d)!.Value)),"about: button in view");
  Hit(d,key,key==Key.Enter?PhysicalKey.Enter:PhysicalKey.Escape);Check(!d.IsVisible,"about closes by "+key);if(d.IsVisible)d.Close();}
 app.PrepareVisualCheck();
}
// Whose records the weekly picture is about: both, Claude or Codex. What is chosen counts for this window only.
void WeeklySources(){
 void Jobs(){Dispatcher.UIThread.RunJobs();AvaloniaHeadlessPlatform.ForceRenderTimerTick(3);Dispatcher.UIThread.RunJobs();}
 var c=app.Controller;WeeklyWindow w=null!;RadioButton From(string id)=>w.GetVisualDescendants().OfType<RadioButton>().First(b=>AutomationProperties.GetAutomationId(b)=="weekly-from-"+id);
 string State()=>string.Join(' ',new[]{"All","Claude","Codex"}.Select(id=>id+(From(id).IsEnabled?"":"-")+(From(id).IsChecked==true?"*":"")));
 string Said()=>AutomationProperties.GetName(w.GetVisualDescendants().OfType<Image>().First(i=>AutomationProperties.GetAutomationId(i)=="weekly-picture"))??"";
 string? Text(string id)=>w.GetVisualDescendants().OfType<TextBlock>().First(t=>AutomationProperties.GetAutomationId(t)==id) is {IsVisible:true} t?t.Text:null;
 void Open(string codex,string? claude){w=Scenes.Weekly(app,codex,claude:claude);c=app.Controller;w.Show();Jobs();}
 string[] Words(WeeklyReport r)=>WeeklyCard.Build(r,false).GetLogicalDescendants().OfType<TextBlock>().Select(t=>t.Text??"").ToArray();
 // The start depends on who has figures; what has none cannot be chosen and says why.
 foreach(var (codex,claude,state) in new[]{("weekly","ready","All* Claude Codex"),("weekly","quiet","All- Claude- Codex*"),("weekly","none","All- Claude- Codex*"),("weekly","busy","All- Claude- Codex*"),("weekly-none","ready","All- Claude* Codex-"),("weekly-none","quiet","All- Claude- Codex-")}){
  Open(codex,claude);Check(State()==state,$"weekly sources with {codex}/{claude}: {State()}");
  Check(new[]{"All","Claude","Codex"}.All(id=>From(id).IsEnabled==(ToolTip.GetTip(From(id)) is null)&&(From(id).IsEnabled||ToolTip.GetShowOnDisabled(From(id)))),"what cannot be chosen says why");w.Close();}
 Open("weekly",null);Check(State()=="All- Claude- Codex*"&&ToolTip.GetTip(From("Claude")) as string=="Claude：没有找到 Claude Code","without Claude it is the Codex picture as before");w.Close();
 // Nothing at all, and nothing yet.
 Open("weekly-none","quiet");Check(Text("weekly-reason")=="近 7 天没有用量，还不能做周报。","neither has figures");c.DemoClaudeUsage=Demo.ClaudeUse("busy");w.Refresh();Jobs();Check(Text("weekly-reason")!.StartsWith("正在整理"),"still reading");
 c.DemoClaudeUsage=Demo.ClaudeUse("ready");w.Refresh();Jobs();Check(State()=="All- Claude* Codex-"&&Text("weekly-reason") is null,"figures arriving in the open window");w.Close();
 // Choosing: each source has its own picture and file name; the choice stays while records change and is gone with the window.
 Open("weekly","ready");var saved=new List<(string Name,byte[] Png)>();w.ToFile=(n,b)=>{saved.Add((n,b));return Task.FromResult(true);};
 foreach(var id in new[]{"All","Claude","Codex"}){From(id).IsChecked=true;Jobs();w.Save();}
 Check(saved.Select(s=>s.Name).SequenceEqual(new[]{"claude-codex","claude","codex"}.Select(x=>$"looppix-{x}-weekly-{DateTime.Today:yyyyMMdd}.png"))&&saved.Select(s=>Convert.ToHexString(System.Security.Cryptography.SHA256.HashData(s.Png))).Distinct().Count()==3,"file names "+string.Join(",",saved.Select(s=>s.Name)));
 var codexAlone=WeeklyCard.Png(WeeklyCard.Draw(WeeklyReportBuilder.Build(c.Usage).Report!,app.Dark));Check(saved[2].Png.SequenceEqual(codexAlone),"the Codex picture is the one it was before");
 From("Claude").IsChecked=true;Jobs();Check(Said().Contains("，Claude，2160 万 Token")&&!Said().Contains("任务"),"claude spoken without tasks: "+Said());
 c.Usage=Demo.Tasks();w.Refresh();Jobs();Check(State()=="All Claude* Codex","new records keep the choice");
 c.DemoClaudeUsage=Demo.ClaudeUse("busy");w.Refresh();Jobs();Check(State()=="All- Claude- Codex*","a choice without figures gives way");c.DemoClaudeUsage=Demo.ClaudeUse("ready");w.Refresh();Jobs();Check(State()=="All Claude* Codex","and comes back with them");
 c.SetClaudeEnabled(false);w.Refresh();Jobs();Check(State()=="All- Claude- Codex*"&&ToolTip.GetTip(From("Claude")) as string=="Claude：已关闭 Claude 读取","switched off in between");w.Close();
 Open("weekly","ready");Check(State()=="All* Claude Codex"&&w.GetVisualDescendants().OfType<CheckBox>().Single().IsChecked==true,"next time both again, names hidden");
 // A text size change rebuilds the window and keeps the choice.
 From("Claude").IsChecked=true;Jobs();c.Prefs.FontSize="extraLarge";w.Refresh();Jobs();Check(State()=="All Claude* Codex","choice survives a rebuild");c.Prefs.FontSize="standard";
 c.DemoClaudeUsage=Demo.ClaudeUse("partial");w.Refresh();Jobs();Check(Text("weekly-hint")=="部分记录不完整，只统计了已知用量，图上也写明了。","incomplete Claude records");
 From("Codex").IsChecked=true;Jobs();Check(Text("weekly-hint") is null,"which do not touch the Codex picture");w.Close();
 // The words on the picture, also with the longest possible line at the bottom.
 var use=Demo.ClaudeUse("partial").Result!;var tasks=Demo.Weekly();
 foreach(var (r,name,records) in new[]{(WeeklyReportBuilder.Build(use,tasks).Report!,"Claude 和 Codex","Claude Code 和 Codex"),(WeeklyReportBuilder.Build(use,null).Report!,"Claude","Claude Code"),(WeeklyReportBuilder.Build(null,tasks).Report!,"Codex","Codex")}){
  var words=Words(r);var alone=name=="Codex";Check(words.Contains($"我这周用 {name} 处理了")&&words.Contains($"只统计本机 {records}，含缓存 {r.CachedShareText}，不等于会员额度")&&words.Contains("次任务")==alone&&words.Contains("天在用")&&words.Contains("部分记录不完整，只统计了已知用量")!=alone,"weekly words "+name);
  foreach(var dark in new[]{false,true}){var host=new Window{Width=1080,Height=1350,SizeToContent=SizeToContent.Manual,Content=WeeklyCard.Build(r with{CachedSharePercent=100},dark)};host.Show();Jobs();foreach(var problem in Layout.Problems(host))Check(false,$"weekly card {name} {dark}: {problem}");checks++;host.Close();}
 }
 app.PrepareVisualCheck();
}
// The weekly picture: always the same pixels, hidden names by default, nothing private in the file, and both ways out.
void WeeklyPicture(){
 void Jobs(){Dispatcher.UIThread.RunJobs();AvaloniaHeadlessPlatform.ForceRenderTimerTick(3);Dispatcher.UIThread.RunJobs();}
 var saves=0;app.PrepareVisualCheck(saveAction:_=>saves++);var c=app.Controller;var prefs=c.Prefs;c.Usage=Demo.Weekly();
 string[] secrets=["示例","Looppix Meter","品牌官网","设计资源","名字特别长","demo",@"C:\"];
 T By<T>(Window w,string id) where T:Control=>w.GetVisualDescendants().OfType<T>().First(x=>AutomationProperties.GetAutomationId(x)==id);
 string? Status(Window w)=>By<TextBlock>(w,"weekly-status").Text;
 string[] Words(Control card)=>card.GetLogicalDescendants().OfType<TextBlock>().Select(t=>t.Text??"").ToArray();
 WeeklyReport Report(IndexResult use,bool names=false,DateTimeOffset? at=null)=>WeeklyReportBuilder.Build(use,names,at).Report!;
 // Reached from the analysis window and from the tray, right below the analysis entry.
 var menu=app.TrayMenu().Items.OfType<NativeMenuItem>().Select(i=>i.Header).ToArray();Check(Array.IndexOf(menu,"分享周报…")==Array.IndexOf(menu,"用量分析…")+1,"tray entry for the weekly picture");
 app.ShowAnalysis();Jobs();var analysis=app.Analysis!;By<Button>(analysis,"weekly-open").RaiseEvent(new Avalonia.Interactivity.RoutedEventArgs(Button.ClickEvent));Jobs();analysis.Close();
 var w=app.Weekly!;Check(w is {IsVisible:true}&&ReferenceEquals(By<Image>(w,"weekly-picture").Source,w.Picture),"analysis button opens the preview, which shows the exported picture itself");
 app.ShowWeekly();Jobs();Check(ReferenceEquals(w,app.Weekly),"one preview window");
 // Same pixels whatever the user's text size, colours or screen scale.
 var plain=WeeklyCard.Png(w.Picture!);Check(w.Picture!.PixelSize==new PixelSize(1080,1350)&&w.Picture.Dpi==new Vector(96,96),"picture size "+w.Picture.PixelSize);
 Check(System.Buffers.Binary.BinaryPrimitives.ReadInt32BigEndian(plain.AsSpan(16))==1080&&System.Buffers.Binary.BinaryPrimitives.ReadInt32BigEndian(plain.AsSpan(20))==1350,"file size in pixels");
 var before=w.Picture;w.Refresh();Check(ReferenceEquals(before,w.Picture),"nothing new, nothing redrawn");
 prefs.FontSize="extraLarge";prefs.Accent="#3478F6";prefs.UsagePalette="colorful";w.SetRenderScaling(2);w.Refresh();Jobs();Check(!ReferenceEquals(before,w.Picture)&&WeeklyCard.Png(w.Picture!).SequenceEqual(plain),"text size, colours and screen scale leave the picture alone");prefs.FontSize="standard";prefs.Accent="#199A61";prefs.UsagePalette="green";w.Refresh();
 // Hidden by default, every time, and never stored.
 var hide=By<CheckBox>(w,"weekly-hide");Check(hide.IsChecked==true&&!Report(c.Usage).ProjectNamesShown&&Words(WeeklyCard.Build(Report(c.Usage),false)).All(t=>!secrets.Any(t.Contains)),"names are hidden at first");
 hide.IsChecked=false;Jobs();var named=WeeklyCard.Png(w.Picture!);Check(!named.SequenceEqual(plain),"names can be shown");hide.IsChecked=true;Jobs();Check(WeeklyCard.Png(w.Picture!).SequenceEqual(plain),"and hidden again");hide.IsChecked=false;Jobs();
 // Tone: the theme's own first, then the user's choice.
 Check(By<RadioButton>(w,app.Dark?"weekly-dark":"weekly-light").IsChecked==true,"tone starts with the theme");
 By<RadioButton>(w,app.Dark?"weekly-light":"weekly-dark").IsChecked=true;Jobs();var other=WeeklyCard.Png(w.Picture!);Check(!other.SequenceEqual(named),"other tone");
 w.KeyPress(Key.Escape,RawInputModifiers.None,PhysicalKey.Escape,null);Jobs();Check(app.Weekly is null&&!w.IsVisible,"esc closes the preview");
 app.ShowWeekly();Jobs();w=app.Weekly!;Check(By<CheckBox>(w,"weekly-hide").IsChecked==true&&WeeklyCard.Png(w.Picture!).SequenceEqual(plain)&&saves==0,"next time hidden and in the theme's tone again, nothing saved");
 // The file holds pixels only.
 foreach(var file in new[]{plain,named,other}){
  var kinds=new List<string>();for(var at=8;at<file.Length;){kinds.Add(System.Text.Encoding.ASCII.GetString(file,at+4,4));at+=System.Buffers.Binary.BinaryPrimitives.ReadInt32BigEndian(file.AsSpan(at))+12;}
  Check(kinds[0]=="IHDR"&&kinds[^1]=="IEND"&&kinds.All(k=>k is "IHDR" or "sRGB" or "IDAT" or "IEND"),"file parts "+string.Join(' ',kinds.Distinct()));
  foreach(var encoding in new System.Text.Encoding[]{System.Text.Encoding.UTF8,System.Text.Encoding.Unicode})foreach(var word in secrets.Append(Environment.UserName).Append("Avalonia").Where(x=>x.Length>4))Check(file.AsSpan().IndexOf(encoding.GetBytes(word))<0,"file contains "+word);
 }
 // The classic bitmap has the same pixels.
 var dib=ImageClipboard.Dib(plain);using(var decoded=WriteableBitmap.Decode(new MemoryStream(plain))){
  var same=true;foreach(var (x,y) in new[]{(0,0),(1079,1349),(75,75),(90,90),(500,800),(160,1130),(1000,1130)}){var at=40+(1349-y)*3240+x*3;same&=Pixels.At(decoded,x,y)==Color.FromRgb(dib[at+2],dib[at+1],dib[at]);}
  Check(same&&dib.Length==40+3240*1350&&BitConverter.ToInt32(dib,8)==1350&&dib[14]==24,"clipboard bitmap");}
 // Copy and save hand out the picture on show and say what happened.
 byte[]? got=null;string? name=null;Func<Exception?> trouble=()=>null;w.ToClipboard=b=>{if(trouble() is {} e)throw e;got=b;return Task.CompletedTask;};w.ToFile=(n,b)=>{if(trouble() is {} e)throw e;name=n;got=b;return Task.FromResult(true);};
 void Click(string id){By<Button>(w,id).RaiseEvent(new Avalonia.Interactivity.RoutedEventArgs(Button.ClickEvent));Jobs();}
 w.FadeAfter=TimeSpan.FromMilliseconds(60);Click("weekly-copy");Check(got!.SequenceEqual(plain)&&Status(w)=="已复制","copy");
 Thread.Sleep(80);var frame=new DispatcherFrame();_=Task.Delay(40).ContinueWith(_=>Dispatcher.UIThread.Post(()=>frame.Continue=false));Dispatcher.UIThread.PushFrame(frame);Check(Status(w)=="","the word goes away by itself");w.FadeAfter=TimeSpan.FromMinutes(1);got=null;Click("weekly-save");Check(got!.SequenceEqual(plain)&&Status(w)=="已保存"&&name==$"looppix-codex-weekly-{DateTime.Today:yyyyMMdd}.png","save as "+name);
 trouble=()=>new IOException("剪贴板正被别的软件占用，请稍后再试");Click("weekly-copy");Check(Status(w)=="剪贴板正被别的软件占用，请稍后再试","copy names the reason");Click("weekly-save");Check(Status(w)!.StartsWith("没能保存"),"save failure");
 trouble=()=>new UnauthorizedAccessException();Click("weekly-save");Check(Status(w)!.StartsWith("没有权限"),"save without permission");
 trouble=()=>null;w.ToFile=(_,_)=>Task.FromResult(false);Click("weekly-save");Check(Status(w)=="","cancelled save says nothing");w.Close();Jobs();
 app.ShowWeekly();Jobs();w=app.Weekly!;Click("weekly-copy");Check(Status(w)=="检查时不使用剪贴板","checks never reach the real clipboard");
 // Data arriving, going and being incomplete while the window is open.
 string? Reason()=>By<TextBlock>(w,"weekly-reason") is {IsVisible:true} t?t.Text:null;string? Hint()=>By<TextBlock>(w,"weekly-hint") is {IsVisible:true} t?t.Text:null;
 Check(Reason() is null&&Hint() is null&&By<Button>(w,"weekly-copy").IsEnabled,"complete week needs no remark");
 foreach(var (use,words) in new[]{(Demo.Weekly("weekly-none"),"近 7 天没有"),(new IndexResult([],0,0,0,0,0),"暂未找到可读取")}){
  c.Usage=use;w.Refresh();Jobs();Check(Reason()?.StartsWith(words)==true&&!By<Button>(w,"weekly-copy").IsEnabled&&!By<Button>(w,"weekly-save").IsEnabled&&!By<Image>(w,"weekly-picture").IsEffectivelyVisible,"no data: "+Reason());got=null;w.Copy();Check(got is null,"nothing to copy");}
 c.Usage=Demo.Weekly("weekly-partial");w.Refresh();Jobs();Check(Reason() is null&&Hint()!.StartsWith("部分任务记录不完整")&&Words(WeeklyCard.Build(Report(c.Usage),true)).Any(t=>t.Contains("不完整")),"incomplete week is marked in the window and on the picture");
 // Two tasks are few at any hour; the six of the demo fall on two days when this runs before six in the morning.
 c.Usage=Demo.Tasks() with{Tasks=Demo.Tasks().Tasks.Take(2).ToList()};w.Refresh();Jobs();Check(Hint()?.Contains("记录还比较少")==true,"few records: "+Hint());w.Close();Jobs();
 // The card itself, with ordinary and extreme contents: nothing cut, overlapping or faint.
 var noon=new DateTimeOffset(new DateTime(2026,1,3,12,0,0));SettledTask Task1(string project,long tokens,int ago=0)=>new(project+ago,"x",project,noon.AddDays(-ago).AddHours(-1),noon.AddDays(-ago),new(tokens));
 IndexResult Of(params SettledTask[] tasks)=>new([..tasks],1,0,0,0,0);
 foreach(var tone in new[]{false,true})foreach(var (tag,r) in new[]{
  ("usual",Report(Demo.Weekly())),("names",Report(Demo.Weekly(),true)),("partial",Report(Demo.Weekly("weekly-partial"))),("one task",Report(Of(Task1("a",7)),at:noon)),
  ("huge",Report(Of(Task1("a",987_654_321_000),Task1(new string('W',80),12_345,1),Task1("c",1,2),Task1("d",1,3),Task1("e",1,4),Task1("a",1,8),Task1("a",1,14)),true,noon)),
  ("even",Report(Of(Enumerable.Range(0,7).Select(i=>Task1("p"+i%2,99_994_999,i)).ToArray()),at:noon))}){
  var host=new Window{Width=1080,Height=1350,SizeToContent=SizeToContent.Manual,Content=WeeklyCard.Build(r,tone)};host.Show();Jobs();
  foreach(var problem in Layout.Problems(host))Check(false,$"weekly card {tag} {tone}: {problem}");checks++;
  var words=Words((Control)host.Content);Check(words.Contains(r.DateRangeText)&&words.Contains("我这周用 Codex 处理了")&&words.Contains("比上周")==(r.Comparison is not null)&&words.Contains(WeeklyCard.Address)&&words.Contains($"只统计本机 Codex，含缓存 {r.CachedShareText}，不等于会员额度"),"weekly card words "+tag);
  var margin=new Rect(host.Bounds.Size).Deflate(48);Check(host.GetVisualDescendants().Where(v=>v is TextBlock{Text.Length:>0} or Border&&v!=((Visual)host.Content!)&&v.FindAncestorOfType<Grid>() is not null).All(v=>margin.Contains(new Rect(v.Bounds.Size).TransformToAABB(v.TransformToVisual(host)!.Value))),"weekly card stays inside its margins "+tag);
  host.Close();
 }
 app.PrepareVisualCheck();
}

// Where settings open: the sums for several screens, then the real windows on the simulated screen.
void SettingsPlace(){
 void Sum(string name,PixelRect panel,PixelRect area,double scale,PixelRect expected,bool whole=true){
  // Title bar 31 and borders 1 at 100 %, with invisible edges of 7 at the left, as Windows reports them.
  var chrome=new PixelSize((int)Math.Round(2*scale),(int)Math.Round(32*scale));var hidden=new PixelPoint((int)Math.Round(7*scale),0);
  var (at,content)=Placement.Beside(panel,area,scale,SettingsWindow.FullSize,chrome,hidden);
  var seen=new PixelRect(new PixelPoint(at.X+hidden.X,at.Y+hidden.Y),new PixelSize((int)Math.Ceiling(content.Width*scale)+chrome.Width,(int)Math.Ceiling(content.Height*scale)+chrome.Height));
  Check(seen==expected&&area.Contains(seen.TopLeft)&&seen.Right<=area.Right&&seen.Bottom<=area.Bottom&&(content==SettingsWindow.FullSize)==whole,$"settings place {name}: {seen} content {content}");
 }
 Sum("normal",new(1568,440,340,578),new(0,0,1920,1032),1,new(1486,366,422,652));
 Sum("125 %",new(3400,1353,425,722),new(0,0,3840,2090),1.25,new(3298,1260,527,815));
 Sum("150 %",new(2032,1059,510,867),new(0,0,2560,1944),1.5,new(1909,948,633,978));
 Sum("150 % on a small screen",new(1392,143,510,867),new(0,0,1920,888),1.5,new(1269,0,633,888),whole:false);
 Sum("small",new(928,8,340,680),new(0,0,1280,600),1,new(846,0,422,600),whole:false);
 Sum("narrow",new(8,100,340,480),new(0,0,400,700),1,new(0,0,400,652),whole:false);
 Sum("second screen on the left",new(-352,400,340,620),new(-1920,0,1920,1040),1,new(-434,368,422,652));
 Sum("second screen up left, 150 %",new(-538,-900,510,867),new(-2560,-1440,2560,1400),1.5,new(-661,-1018,633,978));
 // Settings today have no title bar.
 Bare("no title bar",new(1568,440,340,578),new(0,0,1920,1032),1,new(1488,398,420,620));
 Bare("no title bar, 125 %",new(3400,1353,425,722),new(0,0,3840,2090),1.25,new(3300,1300,525,775));
 Bare("no title bar, small",new(928,8,340,680),new(0,0,1280,600),1,new(848,0,420,600));
 void Bare(string name,PixelRect panel,PixelRect area,double scale,PixelRect expected){var (at,content)=Placement.Beside(panel,area,scale,SettingsWindow.FullSize,default,default);var seen=new PixelRect(at,PixelSize.FromSize(content,scale));Check(seen==expected,$"settings place {name}: {seen}");}
 Sum("taskbar on the left",new(70,700,340,300),new(60,0,1860,1080),1,new(60,348,422,652));

 void Jobs()=>Scenes.Settle(app);
 void Click(Window w,string id){w.GetVisualDescendants().OfType<Button>().First(b=>AutomationProperties.GetAutomationId(b)==id).RaiseEvent(new Avalonia.Interactivity.RoutedEventArgs(Button.ClickEvent));}
 app.PrepareVisualCheck();app.ShowPanel();Jobs();var panel=app.Panel!;var home=Placement.Visible(panel);
 bool Beside(Window w){var box=Placement.Visible(w);return box.Right==home.Right&&box.Bottom==home.Bottom;}
 Click(panel,"settings-open");var s=app.Settings!;
 Check(s.IsVisible&&panel is {IsVisible:true,StayOpen:true}&&Beside(s),$"settings are up at their place before the panel goes: {Placement.Visible(s)} / {home}");
 Jobs();Check(!panel.IsVisible&&!panel.StayOpen&&Beside(s),"then the panel goes");
 // The user moves it: refreshes, font size and theme leave it there, coming in again from the panel does not.
 var moved=new PixelPoint(100,40);s.Position=moved;var prefs=app.Controller.Prefs;var (size,theme)=(prefs.FontSize,prefs.Theme);
 foreach(var change in new Action[]{()=>s.RefreshStatus(),()=>s.RefreshColors(),()=>{prefs.FontSize="extraLarge";app.Controller.Save();s.RefreshColors();},()=>{prefs.Theme=theme=="dark"?"light":"dark";app.ApplyTheme();s.RefreshColors();},()=>app.ShowSettings()}){change();Jobs();Check(s.Position==moved&&s.IsVisible,"settings stay where the user put them, now "+s.Position);}
 prefs.FontSize=size;prefs.Theme=theme;app.ApplyTheme();
 app.ShowPanel();Jobs();home=Placement.Visible(panel);Click(panel,"settings-open");Jobs();Check(ReferenceEquals(s,app.Settings)&&Beside(s)&&!panel.IsVisible,"open settings come to the panel's place");
 // Back: the panel is there before settings go, and at the same place.
 Click(s,"settings-back");Check(panel.IsVisible&&s.IsVisible&&app.Settings is null,"panel is up before settings go");Jobs();
 Check(panel.IsVisible&&!s.IsVisible&&Placement.Visible(panel)==home,"panel returns to its place");
 // Everything that can happen in the few frames of the change.
 Click(panel,"settings-open");Click(panel,"settings-open");Jobs();Check(app.Settings is {IsVisible:true}&&!panel.IsVisible&&!panel.StayOpen,"double click opens settings once");
 app.Settings!.Close();Jobs();Check(!panel.IsVisible,"closed settings leave the panel hidden");
 app.ShowPanel();Jobs();Click(panel,"settings-open");app.Settings!.Close();Jobs();Check(app.Settings is null&&!panel.IsVisible&&!panel.StayOpen,"closed at once: the panel is not left behind");
 app.ShowPanel();Jobs();Click(panel,"settings-open");app.LeaveSettings();Jobs();Check(app.Settings is null&&panel is {IsVisible:true,StayOpen:false},"back at once: a late step does not hide the panel");
 Click(panel,"settings-open");app.ShowPanel();Jobs();Check(panel.IsVisible&&app.Settings is {IsVisible:true},"tray click during the change opens the panel");
 app.LeaveSettings();app.ShowSettings(fromPanel:true);Jobs();Check(app.Settings is {IsVisible:true}&&!panel.IsVisible,"opened again while the old window closes");
 app.Settings!.Close();Jobs();
 // Outside the preview the panel hides when it loses the focus: not during the change, but right after it as usual.
 app.ShowPanel();Jobs();panel.HideOnBlur=true;
 for(var i=0;i<3;i++){
  Click(panel,"settings-open");panel.Blurred();Check(panel.IsVisible&&app.ChangingWindows,"losing the focus to settings does not hide the panel early");Jobs();Check(!panel.IsVisible&&app.Settings is {IsVisible:true},"panel gone after the change");
  Click(app.Settings!,"settings-back");Jobs();Check(panel is {IsVisible:true,StayOpen:false},"closing settings does not hide the returning panel");
 }
 panel.Blurred();Check(!panel.IsVisible,"another window still hides the panel");panel.HideOnBlur=false;
 // A minimised settings window comes back at its place.
 app.ShowPanel();Jobs();Click(panel,"settings-open");Jobs();s=app.Settings!;s.WindowState=WindowState.Minimized;app.ShowPanel();Jobs();Click(panel,"settings-open");Jobs();
 Check(s.WindowState==WindowState.Normal&&Beside(s),"minimised settings are restored beside the panel");s.Close();Jobs();
 // From the tray: the middle of the screen as before.
 app.ShowSettings();Jobs();s=app.Settings!;Check(s.WindowStartupLocation==WindowStartupLocation.CenterScreen&&!Beside(s),"settings from the tray are centred");
 s.Close();panel.Close();Jobs();
}

// Automatic mode (the user never touched the switch): changing the agy path must drop everything from the old one.
void ToolPath(){
 bool Soon(Func<bool> done){var stop=DateTime.UtcNow.AddSeconds(5);while(!done()&&DateTime.UtcNow<stop){Dispatcher.UIThread.RunJobs();Thread.Sleep(2);}return done();}
 // The lookup returns to the interface thread, so waiting must keep that thread working.
 void Pause(){var stop=DateTime.UtcNow.AddMilliseconds(60);while(DateTime.UtcNow<stop){Dispatcher.UIThread.RunJobs();Thread.Sleep(2);}}
 Snapshot Quota(double left)=>new([new("g","Gemini Models","Gemini Models",left,300,null)],DateTimeOffset.Now,false,null);
 void With(bool? choice,Action<MeterController,List<string>,Queue<TaskCompletionSource<string?>>,Queue<Func<Task<Snapshot>>>> run){
  var paths=new List<string>();var lookups=new Queue<TaskCompletionSource<string?>>();var reads=new Queue<Func<Task<Snapshot>>>();MeterController ctl=null!;
  var agy=new AntigravityService(_=>Task.FromResult<string?>(ctl.Prefs.AntigravityPath??"auto.exe"),(path,_)=>{Func<Task<Snapshot>> next;lock(paths){paths.Add(path);next=reads.Count>0?reads.Dequeue():()=>Task.FromResult(Quota(50));}return next();},enabled:choice==true);
  ctl=new MeterController(preview:false,simulated:agy,agyProbe:(custom,ct)=>{TaskCompletionSource<string?>? wait=null;lock(lookups)if(lookups.Count>0)wait=lookups.Dequeue();return wait is null?custom??"auto.exe":wait.Task.WaitAsync(ct).GetAwaiter().GetResult();},
   agyProbeTimeout:TimeSpan.FromSeconds(10),saveAction:_=>{},purityKeyStore:new MemoryPurityKeyStore(),codexService:new MeterService(Demo.Quota()),initialPrefs:new Preferences{AntigravityEnabled=choice});
  try{run(ctl,paths,lookups,reads);}finally{ctl.DisposeAsync().AsTask().Wait(TimeSpan.FromSeconds(5));}
 }
 int Count(List<string> paths){lock(paths)return paths.Count;}
 TaskCompletionSource<string?> Lookup(Queue<TaskCompletionSource<string?>> lookups){var t=new TaskCompletionSource<string?>(TaskCreationOptions.RunContinuationsAsynchronously);lock(lookups)lookups.Enqueue(t);return t;}
 void Enable(MeterController ctl){var lookup=ctl.ProbeAntigravityAsync(ctl.Prefs.AntigravityPath);Soon(()=>lookup.IsCompleted);Soon(()=>!ctl.Antigravity.Busy);}
 With(null,(ctl,paths,lookups,reads)=>{
  var agy=ctl.Antigravity;Enable(ctl);
  Check(agy.Enabled&&agy.Snapshot?.Tightest?.Remaining==50,"automatic lookup enables and reads");
  // A read of the old path is still running when the path changes; the new lookup is held back.
  var oldRead=new TaskCompletionSource<Snapshot>(TaskCreationOptions.RunContinuationsAsynchronously);lock(paths)reads.Enqueue(()=>oldRead.Task);
  agy.Reconnect();Soon(()=>Count(paths)==2);
  var lookup=Lookup(lookups);ctl.SetAntigravityPath("new.exe");
  Check(!agy.Busy&&agy.Snapshot is null&&agy.State==MeterState.Loading,"path change cancels the old read and drops the old quota");
  oldRead.SetResult(Quota(99));Pause();
  Check(agy.Snapshot is null,"old read never writes back after a path change");
  agy.Refresh();agy.Network(true);agy.Wake();Pause();
  Check(Count(paths)==2,"nothing is read while the new lookup is running");
  lookup.SetResult("new.exe");
  Check(Soon(()=>Count(paths)==3&&!agy.Busy&&agy.Snapshot is not null)&&paths[2]=="new.exe","new path is read right after the lookup");
  agy.Refresh();Pause();Check(Count(paths)==3&&ctl.Prefs.AntigravityEnabled is null,"new path is read only once and stays automatic");
 });
 With(null,(ctl,paths,lookups,reads)=>{
  var agy=ctl.Antigravity;lock(paths)reads.Enqueue(()=>throw new ReaderException(MeterState.Unavailable));Enable(ctl);
  Check(agy.ConsecutiveFailures==1,"failing path starts the back-off");
  ctl.SetAntigravityPath(null);
  Check(Soon(()=>Count(paths)==2&&!agy.Busy&&agy.State==MeterState.Yellow)&&agy.ConsecutiveFailures==0,"automatic lookup again skips the back-off");
  // Two quick changes: the older lookup finishes last-but-one and must not start a read of its own.
  var first=Lookup(lookups);ctl.SetAntigravityPath("one.exe");Soon(()=>{lock(lookups)return lookups.Count==0;});
  var second=Lookup(lookups);ctl.SetAntigravityPath("two.exe");Soon(()=>{lock(lookups)return lookups.Count==0;});
  first.SetResult("one.exe");Pause();Check(Count(paths)==2,"outdated lookup is ignored");
  second.SetResult("two.exe");Check(Soon(()=>Count(paths)==3&&!agy.Busy)&&paths[2]=="two.exe","latest lookup reads once");
  var none=Lookup(lookups);ctl.SetAntigravityPath("gone.exe");none.SetResult(null);
  Check(Soon(()=>!agy.Enabled)&&agy.Snapshot is null&&Count(paths)==3,"lookup without a result turns the tool off");
  // The user's own switch wins while a lookup is still running.
  Enable(ctl);var before=Count(paths);var slow=Lookup(lookups);ctl.SetAntigravityPath("slow.exe");ctl.SetAntigravityEnabled(true);
  Check(Soon(()=>Count(paths)==before+1&&!agy.Busy&&agy.Snapshot is not null),"switching on during a lookup reads at once");
  slow.SetResult(null);Pause();Check(agy.Enabled,"late lookup never overrides the user's switch");
 });
 With(true,(ctl,paths,lookups,reads)=>{
  var agy=ctl.Antigravity;agy.Refresh();Soon(()=>agy.Snapshot is not null&&!agy.Busy);
  var slowRead=new TaskCompletionSource<Snapshot>(TaskCreationOptions.RunContinuationsAsynchronously);lock(paths)reads.Enqueue(()=>slowRead.Task);
  ctl.SetAntigravityPath("new.exe");Check(agy.Snapshot is null&&Soon(()=>Count(paths)==2)&&paths[1]=="new.exe","chosen tool drops the old quota and reads the new path");
  slowRead.SetResult(Quota(40));Check(Soon(()=>agy.Snapshot?.Tightest?.Remaining==40),"chosen tool shows the new quota");
 });
}

static class Scenes {
 // Lets the dispatcher really run until settings and panel have changed places: frames and timers follow the clock there.
 public static void Settle(MeterApp app){
  void Draw(){Dispatcher.UIThread.RunJobs();AvaloniaHeadlessPlatform.ForceRenderTimerTick(3);Dispatcher.UIThread.RunJobs();}
  Draw();var stop=DateTime.UtcNow.AddSeconds(5);
  while(app.ChangingWindows){
   if(DateTime.UtcNow>stop)throw new Exception("Settings and panel did not change places");
   var frame=new DispatcherFrame();_=Task.Delay(5).ContinueWith(_=>Dispatcher.UIThread.Post(()=>frame.Continue=false));Dispatcher.UIThread.PushFrame(frame);Draw();
  }
 }
 public static void Until(Func<bool> done){var stop=DateTime.UtcNow.AddSeconds(5);while(!done()&&DateTime.UtcNow<stop){Dispatcher.UIThread.RunJobs();Thread.Sleep(2);}if(!done())throw new Exception("Simulated check did not finish");Dispatcher.UIThread.RunJobs();}
 static void Check(MeterApp app,PurityState state,PurityResult? result){var c=app.Controller;c.DemoClock+=TimeSpan.FromMinutes(5);c.DemoCheck=()=>Task.FromResult((state,result));_=c.CheckPurityAsync();Until(()=>!c.Purity.Busy);if(c.Purity.State!=state)throw new Exception("Expected "+state);c.DemoClock+=TimeSpan.FromMinutes(1);}
 static MeterWindow Panel(MeterApp app,bool purity=false,string tool="codex"){app.Controller.Prefs.SelectedTool=tool;var w=new MeterWindow(app);if(purity)w.OpenPurity();else w.Refresh();return w;}
 public static void Fresh(MeterApp app,Action<Preferences>? saveAction=null,ClaudeService? claude=null,MeterService? codex=null,AntigravityService? antigravity=null){var old=app.Controller.Prefs;app.PrepareVisualCheck(antigravity,saveAction:saveAction,codex:codex,claude:claude);var p=app.Controller.Prefs;p.Theme=old.Theme;p.FontSize=old.FontSize;p.Background=old.Background;p.UsagePalette=old.UsagePalette;p.CustomColors=old.CustomColors;app.ApplyTheme();Dispatcher.UIThread.RunJobs();}
 public static void Claude(MeterApp app,string scene,Action<Preferences>? saveAction=null){Fresh(app,saveAction,Demo.Claude(scene));app.Controller.Prefs.SelectedTool="claude";if(scene=="missing")app.Controller.Prefs.ClaudePath=Demo.ClaudePath;}
 static T After<T>(MeterApp app,T w) where T:Window{w.Closed+=(_,_)=>Fresh(app);return w;}
 static MeterWindow ClaudePanel(MeterApp app,string scene,double? minutes=null,string tool="claude"){Claude(app,scene);if(minutes is {} m)app.Controller.DemoEstimate=Demo.Estimate(m);return After(app,Panel(app,tool:tool));}
 // Longer than any line, to show how names and paths are shortened.
 static MeterWindow LongGroup(MeterApp app){var s=Demo.Claude("groups").Snapshot!;Fresh(app,claude:new ClaudeService(s with{Windows=s.Windows.Select(w=>w.Bucket=="Model A"?w with{Bucket="A model family with an unusually long display name"}:w).ToList()}));return After(app,Panel(app,tool:"claude"));}
 public static SettingsWindow ClaudeSettings(MeterApp app,string scene,bool chosen,bool alerts,bool open=false){
  Claude(app,scene);var c=app.Controller;
  if(chosen){c.ConfigDirValid=_=>true;c.Prefs.ClaudePath=@"D:\示例软件\命令行工具\Claude Code\versions\2.1.0\claude.exe";c.Prefs.ClaudeConfigDir=@"D:\示例资料\工作账号\Claude Code\一个名字很长的配置文件夹\.claude";}
  if(alerts)c.SetQuotaAlerts(true,true);
  var w=new SettingsWindow(app);if(open)w.SetOpen("Claude",true);return After(app,w);
 }
 // Shows the whole page at once, so nothing is skipped for being below the fold.
 public static void Stretch(Window w){w.MaxHeight=double.PositiveInfinity;var view=w.GetVisualDescendants().OfType<ScrollViewer>().First();w.Height=view.TranslatePoint(default,w)!.Value.Y+((Control)view.Content!).DesiredSize.Height;Dispatcher.UIThread.RunJobs();}
 public static void Run(MeterApp app,PurityState state,PurityResult? result)=>Check(app,state,result);
 // A check over an existing old result, stopped in the middle.
 static MeterWindow Running(MeterApp app,int done,string? country=null){
  Fresh(app);Check(app,PurityState.Ready,Demo.Purity(PurityGrade.F));var c=app.Controller;var never=new TaskCompletionSource<(PurityState,PurityResult?)>();c.DemoReport=null;c.DemoCheck=()=>never.Task;_=c.CheckPurityAsync();Until(()=>c.DemoReport is not null);
  var sites=Demo.PurityScene("partial").Result!.Sites;foreach(var i in new[]{4,0,3,5,1,2}.Take(done)){var step=Demo.Step(sites[i]);c.DemoReport!(country is null||step.LatencyMs is null?step:step with{LatencyMs=4999,CountryCode=country});}
  return Panel(app,true);
 }
 // claude: which made-up Claude records there are besides those of Codex; from: the source chosen by the user.
 public static WeeklyWindow Weekly(MeterApp app,string scene,bool names=false,string? claude=null,string? from=null){
  if(claude is null)Fresh(app);else{Claude(app,"ready");app.Controller.DemoClaudeUsage=Demo.ClaudeUse(claude);}
  app.Controller.Usage=Demo.Weekly(scene);var w=new WeeklyWindow(app);if(from is not null)w.GetLogicalDescendants().OfType<RadioButton>().Single(b=>AutomationProperties.GetAutomationId(b)=="weekly-from-"+from).IsChecked=true;if(names)w.GetLogicalDescendants().OfType<CheckBox>().Single().IsChecked=false;return After(app,w);}
 // One tool's records in the analysis window, or a Claude page with other records than usual.
 public static AnalysisWindow Analysis(MeterApp app,string scene,QuotaToolId tool=QuotaToolId.Claude,string? project=null){
  Claude(app,"ready");var c=app.Controller;if(scene=="off")c.SetClaudeEnabled(false);else c.DemoClaudeUsage=Demo.ClaudeUse(scene);c.Usage=Demo.Weekly(scene=="partial"?"weekly-partial":"weekly");
  var w=new AnalysisWindow(app);w.Select(project,null,tool);return After(app,w);
 }
 static MeterWindow Tokens(MeterApp app,string scene){Claude(app,"ready");app.Controller.DemoClaudeUsage=Demo.ClaudeUse(scene);return After(app,Panel(app,tool:"claude"));}
 public static bool Compared(Visual v)=>v.GetSelfAndVisualAncestors().OfType<Control>().Any(c=>AutomationProperties.GetAutomationId(c)=="compare");
 // state: running, failed without any result, or previous, with the result from before.
 static MeterWindow Compare(MeterApp app,int count,bool rename=false,string state="",bool open=true){
  Fresh(app);Check(app,PurityState.Ready,Demo.PurityScene("partial").Result! with{Ip="203.0.113.11"});if(state=="failed")Fresh(app);var c=app.Controller;c.ClearPurityComparisons();Demo.Compare(c,count);c.CompareOpen=open;
  if(state is "failed" or "previous")Check(app,PurityState.Failed,null);
  if(state=="running"){c.DemoClock+=TimeSpan.FromMinutes(5);var never=new TaskCompletionSource<(PurityState,PurityResult?)>();c.DemoReport=null;c.DemoCheck=()=>never.Task;_=c.CheckPurityAsync();Until(()=>c.DemoReport is not null);foreach(var i in new[]{4,0,3})c.DemoReport!(Demo.Step(Demo.PurityScene("partial").Result!.Sites[i]));}
  var w=After(app,Panel(app,true));
  if(rename)w.Opened+=(_,_)=>Dispatcher.UIThread.Post(()=>w.BeginRename(app.Controller.PurityComparisons[1]));return w;
 }
 static MeterWindow Address(MeterWindow w){w.ToggleAddress();return w;}
 public static UpdateRelease Release(MeterApp app){Demo.Update(app.Controller.Updates,"available");return app.Controller.Updates.Release!;}
 public static SettingsWindow Update(MeterApp app,string scene){Demo.Update(app.Controller.Updates,"disabled");if(scene!="disabled")Demo.Update(app.Controller.Updates,scene);var w=new SettingsWindow(app);w.Closed+=(_,_)=>Fresh(app);return w;}
 static SettingsWindow Advanced(MeterApp app){var w=new SettingsWindow(app);w.SetOpen("Codex",true);w.SetOpen("Antigravity",true);return w;}
 public static IEnumerable<(string Name,Func<Window> Open)> All(MeterApp app)=>[
  ("antigravity",()=>Panel(app,tool:"antigravity")),
  ("single-tool",()=>{app.Controller.SetAntigravityEnabled(false);var w=Panel(app);app.Controller.SetAntigravityEnabled(true);app.Controller.SetAntigravityEnabled(false);w.Closed+=(_,_)=>app.Controller.SetAntigravityEnabled(true);return w;}),
  ("purity-idle",()=>{Fresh(app);return Panel(app,true);}),
  ("purity-checking",()=>{Fresh(app);var never=new TaskCompletionSource<(PurityState,PurityResult?)>();app.Controller.DemoCheck=()=>never.Task;_=app.Controller.CheckPurityAsync();return Panel(app,true);}),
  ("purity-running-start",()=>Running(app,0)),
  ("purity-running-half",()=>Running(app,3)),
  ("purity-running-query",()=>Running(app,6)),
  ("purity-running-long-names",()=>Running(app,6,"AE")),
  ("purity-very-clean",()=>{Fresh(app);Check(app,PurityState.Ready,Demo.Purity(PurityGrade.APlus));return Panel(app,true);}),
  ("purity-clean",()=>{Fresh(app);Check(app,PurityState.Ready,Demo.Purity(PurityGrade.A));return Panel(app,true);}),
  ("purity-clean-address",()=>{Fresh(app);Check(app,PurityState.Ready,Demo.Purity(PurityGrade.A));return Address(Panel(app,true));}),
  ("purity-moderate",()=>{Check(app,PurityState.Ready,Demo.Purity(PurityGrade.B));return Panel(app,true);}),
  ("purity-elevated",()=>{Check(app,PurityState.Ready,Demo.Purity(PurityGrade.C));return Panel(app,true);}),
  ("purity-d",()=>{Check(app,PurityState.Ready,Demo.Purity(PurityGrade.D));return Panel(app,true);}),
  ("purity-high",()=>{Check(app,PurityState.Ready,Demo.Purity(PurityGrade.F));return Panel(app,true);}),
  ("purity-high-address",()=>{Check(app,PurityState.Ready,Demo.Purity(PurityGrade.F));return Address(Panel(app,true));}),
  ..Demo.PurityScenes.Where(x=>x!="needs-key").Select(scene=>("purity-"+scene,(Func<Window>)(()=>{Fresh(app);var (state,result)=Demo.PurityScene(scene);Check(app,state,result);return Panel(app,true);}))),
  ("purity-long-names",()=>{var r=Demo.PurityScene("mixed").Result! with{CountryCode="AE",Provider="Example International Telecommunications and Hosting Services Company Limited"};Check(app,PurityState.Ready,r with{Sites=r.Sites.Select(x=>x.SameExit is null?x:x with{LatencyMs=4999,CountryCode="AE",Status=x.SameExit==true?PuritySiteStatus.SameExit:PuritySiteStatus.DifferentExit}).ToArray()});return Panel(app,true);}),
  ("purity-city-long-wide",()=>{Check(app,PurityState.Ready,Demo.PurityScene("city-long").Result! with{CountryCode="AE",City=new string('W',PlaceNames.MaxLength),Vpn=true});return Panel(app,true);}),
  ("purity-city-long-words",()=>{Check(app,PurityState.Ready,Demo.PurityScene("city-long").Result! with{CountryCode="CF",City="El Pueblo de Nuestra Señora la Reina de los Ángeles del Río de Porciúncula"});return Panel(app,true);}),
  ("purity-previous-city",()=>{Fresh(app);Check(app,PurityState.Ready,Demo.PurityScene("city-long").Result);Check(app,PurityState.Failed,null);return Panel(app,true);}),
  ("purity-every-problem",()=>{Check(app,PurityState.Ready,Demo.Purity(PurityGrade.F) with{CountryCode="HK",Warp=true,ExitCount=3,Sites=Demo.PurityScene("unsupported").Result!.Sites.Select((x,i)=>x with{SameExit=i<4}).ToArray()});return Panel(app,true);}),
  ("purity-unknown",()=>{Check(app,PurityState.Ready,Demo.Purity(PurityGrade.Unknown));return Panel(app,true);}),
  ("purity-previous",()=>{Fresh(app);Check(app,PurityState.Ready,Demo.Purity(PurityGrade.A));Check(app,PurityState.Failed,null);return Panel(app,true);}),
  ("purity-no-score",()=>{Check(app,PurityState.Ready,Demo.Purity(PurityGrade.F) with{Tor=null});return Panel(app,true);}),
  ("purity-ipv6",()=>{Check(app,PurityState.Ready,Demo.Purity(PurityGrade.B) with{Ip="2001:db8:abcd:1234:1234:1234:1234:1234"});return Panel(app,true);}),
  ("purity-previous-no-response",()=>{Fresh(app);Check(app,PurityState.Ready,Demo.PurityScene("no-response").Result);Check(app,PurityState.Failed,null);return Panel(app,true);}),
  ("purity-previous-elevated",()=>{Check(app,PurityState.Ready,Demo.Purity(PurityGrade.C));Check(app,PurityState.Failed,null);return Panel(app,true);}),
  ("purity-previous-risk",()=>{Check(app,PurityState.Ready,Demo.Purity(PurityGrade.F));Check(app,PurityState.Failed,null);return Panel(app,true);}),
  ("purity-needs-key",()=>{Fresh(app);var (state,result)=Demo.PurityScene("needs-key");Check(app,state,result);return Panel(app,true);}),
  ("purity-quota",()=>{Check(app,PurityState.QuotaExhausted,Demo.Purity(PurityGrade.Unknown));return Panel(app,true);}),
  ("purity-rate-limited",()=>{Check(app,PurityState.RateLimited,Demo.Purity(PurityGrade.Unknown));return Panel(app,true);}),
  ("purity-denied",()=>{Check(app,PurityState.Denied,Demo.Purity(PurityGrade.Unknown));return Panel(app,true);}),
  ("purity-invalid-key",()=>{Check(app,PurityState.InvalidKey,Demo.Purity(PurityGrade.Unknown));return Panel(app,true);}),
  ("purity-offline",()=>{Fresh(app);Check(app,PurityState.Ready,Demo.Purity(PurityGrade.A));app.Controller.Purity.Network(false);return Panel(app,true);}),
  ("purity-reconnected",()=>{app.Controller.Purity.Network(true);return Panel(app,true);}),
  ("purity-compare-one",()=>Compare(app,1)),
  ("purity-compare-five",()=>Compare(app,5)),
  ("purity-compare-renaming",()=>Compare(app,5,rename:true)),
  ("purity-compare-folded",()=>Compare(app,5,open:false)),
  ("purity-compare-folded-one",()=>Compare(app,1,open:false)),
  ("purity-compare-folded-long",()=>{var w=Compare(app,5,open:false);var c=app.Controller;c.RenamePurityComparison(c.PurityComparisons.First(x=>x.IsCleanest).Id,"名字特别特别长的一条备用线路甲");w.Refresh();return w;}),
  ("purity-compare-folded-running",()=>Compare(app,5,state:"running",open:false)),
  ("purity-compare-folded-failed",()=>Compare(app,5,state:"failed",open:false)),
  ("purity-compare-folded-previous",()=>Compare(app,5,state:"previous",open:false)),
  ("purity-compare-running",()=>Compare(app,5,state:"running")),
  ("purity-compare-failed",()=>Compare(app,5,state:"failed")),
  ("purity-compare-previous",()=>Compare(app,5,state:"previous")),
  ..new[]{MeterState.Missing,MeterState.Login,MeterState.Offline,MeterState.Unavailable,MeterState.UpdateRequired}.SelectMany(state=>new (string,Func<Window>)[]{
   ("codex-"+state,()=>{var m=new MeterService(_=>throw new ReaderException(state));m.Refresh();Until(()=>!m.Busy);Fresh(app,codex:m);return After(app,Panel(app));}),
   ("antigravity-"+state,()=>{var m=new AntigravityService(_=>Task.FromResult<string?>("agy.exe"),(_,_)=>throw new ReaderException(state));m.Refresh();Until(()=>!m.Busy);Fresh(app,antigravity:m);return After(app,Panel(app,tool:"antigravity"));})}),
  ("codex-no-records",()=>{Fresh(app);app.Controller.Usage=new([],0,0,0,0,0);return After(app,Panel(app));}),
  ("analysis-codex-empty",()=>{Fresh(app);app.Controller.Usage=new([],0,0,0,0,0);var w=new AnalysisWindow(app);w.Select(null,null);return After(app,w);}),
  ("analysis-codex-task",()=>{Fresh(app);var w=new AnalysisWindow(app);w.Select(null,app.Controller.Usage.Tasks[0].Id);return After(app,w);}),
  ("about",()=>app.About()),
  ("weekly",()=>Weekly(app,"weekly")),
  ("weekly-names",()=>Weekly(app,"weekly",names:true)),
  ("weekly-partial",()=>Weekly(app,"weekly-partial")),
  ("weekly-none",()=>Weekly(app,"weekly-none")),
  ("weekly-all",()=>Weekly(app,"weekly",claude:"ready")),
  ("weekly-all-names",()=>Weekly(app,"weekly",names:true,claude:"ready")),
  ("weekly-all-partial",()=>Weekly(app,"weekly",claude:"partial")),
  ("weekly-claude",()=>Weekly(app,"weekly",claude:"ready",from:"Claude")),
  ("weekly-codex",()=>Weekly(app,"weekly",claude:"ready",from:"Codex")),
  ("weekly-only-claude",()=>Weekly(app,"weekly-none",claude:"ready")),
  ("weekly-nothing",()=>Weekly(app,"weekly-none",claude:"quiet")),
  ("settings-tools",()=>new SettingsWindow(app)),
  ("settings-full",()=>new SettingsWindow(app)),
  ("settings-full-advanced",()=>Advanced(app)),
  ("settings-save-failed",()=>{Fresh(app,_=>throw new IOException("simulated"));app.Controller.Save();var w=new SettingsWindow(app);w.Closed+=(_,_)=>Fresh(app);return w;}),
  ..Demo.ClaudeScenes.Select(scene=>("claude-"+scene,(Func<Window>)(()=>ClaudePanel(app,scene)))),
  ..Demo.ClaudeUseScenes.Where(x=>x!="ready").Select(scene=>("claude-tokens-"+scene,(Func<Window>)(()=>Tokens(app,scene)))),
  ..Demo.ClaudeUseScenes.Append("off").Select(scene=>("analysis-claude-"+scene,(Func<Window>)(()=>Analysis(app,scene)))),
  ("analysis-claude-project",()=>Analysis(app,"ready",project:$@"c:\{I18n.T("demo.folder")}\LOOPPIX METER")),
  ("analysis-codex",()=>Analysis(app,"ready",QuotaToolId.Codex)),
  ("analysis-codex-partial",()=>Analysis(app,"partial",QuotaToolId.Codex)),
  ("claude-estimate",()=>ClaudePanel(app,"ready",40)),
  ("claude-estimate-hours",()=>ClaudePanel(app,"groups",290)),
  ("claude-long-group",()=>LongGroup(app)),
  ("codex-estimate",()=>ClaudePanel(app,"ready",95,"codex")),
  ("antigravity-estimate",()=>ClaudePanel(app,"ready",95,"antigravity")),
  ("settings-full-claude",()=>ClaudeSettings(app,"ready",false,false)),
  ("settings-full-claude-chosen",()=>ClaudeSettings(app,"ready",true,true,open:true)),
  ("settings-full-claude-open",()=>ClaudeSettings(app,"ready",false,false,open:true)),
  ("settings-full-claude-none",()=>{Fresh(app);return new SettingsWindow(app);}),
  ("settings-full-claude-missing",()=>ClaudeSettings(app,"missing",true,false)),
  ("settings-full-claude-paused",()=>ClaudeSettings(app,"paused",false,true)),
  ..Demo.UpdateScenes.Select(scene=>("settings-full-update-"+scene,(Func<Window>)(()=>Update(app,scene)))),
  ..ReviewScenes.All(app)
 ];
}

static class Layout {
 // Clipped or shortened text, overlapping text, text outside the window and weak contrast on the visible page.
 public static IEnumerable<string> Problems(Window window,bool scrolls=false){
  var seen=new List<(string Text,Rect Box)>();
  foreach(var t in window.GetVisualDescendants().OfType<TextBlock>().Where(t=>t.IsEffectivelyVisible&&!string.IsNullOrWhiteSpace(t.Text))){
   if(t.TransformToVisual(window) is not {} map)continue;var box=new Rect(t.Bounds.Size).TransformToAABB(map);
   if(t.FindAncestorOfType<ScrollViewer>() is {} view&&view.TransformToVisual(window) is {} vm&&!new Rect(view.Bounds.Size).TransformToAABB(vm).Inflate(.5).Contains(box)){if(window is MeterWindow&&!scrolls)yield return "cut off \""+t.Text+"\"";continue;}
   var probe=new TextBlock{Text=t.Text,FontSize=t.FontSize,FontWeight=t.FontWeight,FontFamily=t.FontFamily,LetterSpacing=t.LetterSpacing,TextWrapping=t.TextWrapping};
   probe.Measure(new Size(t.TextWrapping==TextWrapping.NoWrap?double.PositiveInfinity:t.Bounds.Width+.5,double.PositiveInfinity));
   // Token names are shortened by design and keep their full text in the tooltip.
   var shortened=t.FindAncestorOfType<Button>() is {} owner&&ToolTip.GetTip(owner) is string tip&&tip.StartsWith(t.Text!)||t.TextTrimming!=TextTrimming.None&&ToolTip.GetTip(t) as string==t.Text;
   // Single lines may lose empty line spacing, never the glyphs themselves (about 1.1 em, digits less); wrapped text must fit whole.
   var needed=t.TextWrapping==TextWrapping.NoWrap?Math.Min(probe.DesiredSize.Height,t.FontSize*(t.Text!.All(c=>char.IsDigit(c)||c=='.')?.9:1.1)):probe.DesiredSize.Height;
   if(!shortened&&probe.DesiredSize.Width>t.Bounds.Width+1||needed>t.Bounds.Height+1)yield return "clipped \""+t.Text+"\"";
   if(box.X<-.5||box.Right>window.Bounds.Width+.5)yield return "outside \""+t.Text+"\"";
   foreach(var other in seen){var cross=other.Box.Intersect(box);if(cross.Width>1&&cross.Height>1.5)yield return "overlap \""+t.Text+"\" / \""+other.Text+"\"";}
   seen.Add((t.Text!,box));
   var opacity=t.GetVisualAncestors().OfType<Visual>().Aggregate(t.Opacity,(o,v)=>o*v.Opacity);
   if((t.IsEffectivelyEnabled||window is MeterWindow)&&t.Foreground is ISolidColorBrush ink&&Backdrop(t) is {} back){var ratio=Contrast(Blend(ink.Color,back,opacity*ink.Opacity*ink.Color.A/255),back);if(ratio<4.5)yield return $"contrast {ratio:F2} \"{t.Text}\"";}
  }
 }
 static Color? Backdrop(Visual v)=>v.GetVisualAncestors().Select(a=>a switch{Border b=>b.Background,Panel p=>p.Background,Avalonia.Controls.Presenters.ContentPresenter c=>c.Background,_=>null}).OfType<ISolidColorBrush>().Where(b=>b.Color.A==255).Select(b=>(Color?)b.Color).FirstOrDefault();
 static Color Blend(Color a,Color b,double k)=>Color.FromRgb((byte)(a.R*k+b.R*(1-k)),(byte)(a.G*k+b.G*(1-k)),(byte)(a.B*k+b.B*(1-k)));
 public static double Contrast(Color a,Color b)=>Palette.Contrast($"#{a.R:X2}{a.G:X2}{a.B:X2}",$"#{b.R:X2}{b.G:X2}{b.B:X2}");
}

static class Pixels {
 public static unsafe Color At(WriteableBitmap image,double x,double y){using var data=image.Lock();var px=(byte*)data.Address+data.RowBytes*Math.Clamp((int)y,0,data.Size.Height-1)+4*Math.Clamp((int)x,0,data.Size.Width-1);return data.Format==PixelFormats.Rgba8888?Color.FromRgb(px[0],px[1],px[2]):Color.FromRgb(px[2],px[1],px[0]);}
 // Thin lines land on different rows at different sizes, so take the clearest of a few rows.
 public static double BestContrast(WriteableBitmap image,double x,double y,Color back)=>Enumerable.Range(-2,5).Max(d=>Layout.Contrast(At(image,x,y+d),back));
 public static bool Differs(WriteableBitmap a,WriteableBitmap b,Rect area){for(var y=area.Y;y<area.Bottom;y++)for(var x=area.X;x<area.Right;x++)if(Layout.Contrast(At(a,x,y),At(b,x,y))>=1.5)return true;return false;}
}

// The real Windows clipboard code, in a window station of its own. Each station has a separate clipboard, so the user's is
// neither read nor changed. Everything stays in this process: a child process would land back on the user's clipboard.
static class IsolatedClipboard {
 [System.Runtime.InteropServices.DllImport("user32.dll",CharSet=System.Runtime.InteropServices.CharSet.Unicode)] static extern nint CreateWindowStationW(string? name,uint flags,uint access,nint security);
 [System.Runtime.InteropServices.DllImport("user32.dll")] static extern bool SetProcessWindowStation(nint station);
 [System.Runtime.InteropServices.DllImport("user32.dll")] static extern nint GetProcessWindowStation();
 [System.Runtime.InteropServices.DllImport("user32.dll",CharSet=System.Runtime.InteropServices.CharSet.Unicode)] static extern nint CreateDesktopW(string name,nint device,nint mode,uint flags,uint access,nint security);
 [System.Runtime.InteropServices.DllImport("user32.dll")] static extern bool SetThreadDesktop(nint desktop);
 [System.Runtime.InteropServices.DllImport("user32.dll")] static extern int CountClipboardFormats();
 [System.Runtime.InteropServices.DllImport("user32.dll")] static extern uint EnumClipboardFormats(uint last);
 [System.Runtime.InteropServices.DllImport("user32.dll",CharSet=System.Runtime.InteropServices.CharSet.Unicode)] static extern uint RegisterClipboardFormatW(string name);
 [System.Runtime.InteropServices.DllImport("user32.dll")] static extern bool OpenClipboard(nint owner);
 [System.Runtime.InteropServices.DllImport("user32.dll")] static extern bool EmptyClipboard();
 [System.Runtime.InteropServices.DllImport("user32.dll",CharSet=System.Runtime.InteropServices.CharSet.Unicode)] static extern bool GetUserObjectInformationW(nint item,int what,System.Text.StringBuilder text,uint size,out uint needed);
 [System.Runtime.InteropServices.DllImport("user32.dll")] static extern bool CloseClipboard();
 [System.Runtime.InteropServices.DllImport("user32.dll")] static extern nint GetClipboardData(uint format);
 [System.Runtime.InteropServices.DllImport("kernel32.dll")] static extern nint GlobalLock(nint memory);
 [System.Runtime.InteropServices.DllImport("kernel32.dll")] static extern bool GlobalUnlock(nint memory);
 [System.Runtime.InteropServices.DllImport("kernel32.dll")] static extern nuint GlobalSize(nint memory);
 [System.Runtime.InteropServices.DllImport("gdi32.dll")] static extern nint CreateCompatibleDC(nint dc);
 [System.Runtime.InteropServices.DllImport("gdi32.dll")] static extern nint SelectObject(nint dc,nint item);
 [System.Runtime.InteropServices.DllImport("gdi32.dll")] static extern uint GetPixel(nint dc,int x,int y);
 static byte[] Read(uint format){var block=GetClipboardData(format);var data=new byte[(int)GlobalSize(block)];System.Runtime.InteropServices.Marshal.Copy(GlobalLock(block),data,0,data.Length);GlobalUnlock(block);return data;}
 public static int Run(){
  var own=GetProcessWindowStation();var station=CreateWindowStationW(null,0,0x37F,0);
  if(station==0||station==own||!SetProcessWindowStation(station)||GetProcessWindowStation()!=station){Console.WriteLine("No separate window station, nothing tested");return 2;}
  var desktop=CreateDesktopW("Default",0,0,0,0x1FF,0);if(desktop==0||!SetThreadDesktop(desktop)){Console.WriteLine("No separate desktop, nothing tested");return 2;}
  // Never the station with the user's screen, and only an empty clipboard: Windows may hand out a station that exists already.
  var name=new System.Text.StringBuilder(260);
  if(!GetUserObjectInformationW(GetProcessWindowStation(),2,name,520,out _)||name.ToString().Equals("WinSta0",StringComparison.OrdinalIgnoreCase)){Console.WriteLine("This is the user's own station, nothing tested");return 2;}
  AppBuilder.Configure<MeterApp>().UseHeadless(new AvaloniaHeadlessPlatformOptions{UseHeadlessDrawing=false}).UseSkia().SetupWithoutStarting();
  var png=WeeklyCard.Png(WeeklyCard.Draw(WeeklyReportBuilder.Build(Demo.Weekly()).Report!,false));
  // A picture left by an earlier run of this check may be replaced, anything else not.
  if(CountClipboardFormats()!=0){
   var mine=OpenClipboard(0)&&GetClipboardData(RegisterClipboardFormatW("PNG"))!=0&&Read(RegisterClipboardFormatW("PNG")) is var old&&System.Buffers.Binary.BinaryPrimitives.ReadInt64BigEndian(old.AsSpan(16))==(1080L<<32|1350)&&Read(8).Length>=40+3240*1350;CloseClipboard();
   if(!mine){Console.WriteLine("Something else is on this clipboard, nothing tested");return 2;}
  }
  ImageClipboard.Isolated=true;var writing=ImageClipboard.SetAsync(png,0);Scenes.Until(()=>writing.IsCompleted);writing.GetAwaiter().GetResult();
  if(!OpenClipboard(0)){Console.WriteLine("FAIL: cannot open");return 1;}
  var formats=new List<uint>();for(uint f=0;(f=EnumClipboardFormats(f))!=0;)formats.Add(f);
  bool file=Read(RegisterClipboardFormatW("PNG")).AsSpan(0,png.Length).SequenceEqual(png),classic=Read(8).AsSpan().StartsWith(ImageClipboard.Dib(png));
  // CF_BITMAP was never written: Windows makes it from the classic form, which shows how Windows itself reads that.
  var dc=CreateCompatibleDC(0);SelectObject(dc,GetClipboardData(2));using var picture=WriteableBitmap.Decode(new MemoryStream(png));int seen=0,wrong=0;
  for(var y=0;y<1350;y+=9)for(var x=0;x<1080;x+=9){seen++;var c=Pixels.At(picture,x,y);if(GetPixel(dc,x,y)!=(uint)(c.R|c.G<<8|c.B<<16))wrong++;}
  EmptyClipboard();CloseClipboard();
  Console.WriteLine($"formats {string.Join(' ',formats)}; PNG identical {file}; bitmap identical {classic}; Windows' own conversion: {wrong} of {seen} sampled pixels differ");
  return file&&classic&&wrong==0?0:1;
 }
}

static class OwnerPreview {
 static string? Option(string name){var args=Environment.GetCommandLineArgs();var at=Array.IndexOf(args,name);return at>=0&&at+1<args.Length?args[at+1]:null;}
 public static int Export(MeterApp app,string folder){
  Directory.CreateDirectory(folder);app.Controller.Prefs.Background="solid";
  var picks=new[]{("main-codex","主面板 · Codex",""),("main-antigravity","主面板 · Antigravity","antigravity"),("purity-clean","纯净度 · 干净","purity-very-clean"),("purity-exits","纯净度 · 出口不一致","purity-two-exits"),("purity-risk","纯净度 · 地区不支持","purity-unsupported"),("settings-top","打开设置时","settings-tools"),("settings-advanced","展开 Codex 高级","settings-tools"),("settings-full","设置（完整长图）","settings-tools")};
  foreach(var theme in new[]{"dark","light"}){
   app.Controller.Prefs.Theme=theme;app.ApplyTheme();Dispatcher.UIThread.RunJobs();var shots=new List<(Bitmap Image,string Title)>();
   foreach(var (file,title,scene) in picks){
    // The settings window itself is always opaque; showing the default choice keeps its slider in the normal, usable state.
    app.Controller.Prefs.Background=file.StartsWith("settings")?"frosted":"solid";
    var window=scene==""?CodexPanel(app):Scenes.All(app).First(x=>x.Name==scene).Open();window.SetRenderScaling(2);if(file=="settings-advanced")((SettingsWindow)window).SetOpen("Codex",true);window.Show();Dispatcher.UIThread.RunJobs();
    if(file=="settings-full")Scenes.Stretch(window);
    if(file=="settings-advanced"){var scroll=window.GetVisualDescendants().OfType<ScrollViewer>().First();var group=window.GetVisualDescendants().OfType<Border>().First(b=>AutomationProperties.GetAutomationId(b)=="group-Codex");scroll.Offset=new Vector(0,group.TranslatePoint(new Point(0,0),window)!.Value.Y-60);Dispatcher.UIThread.RunJobs();}
    AvaloniaHeadlessPlatform.ForceRenderTimerTick(20);Dispatcher.UIThread.RunJobs();
    var shot=window.CaptureRenderedFrame()??throw new Exception("No render "+file);var path=Path.Combine(folder,file+"-"+theme+".png");shot.Save(path,PngBitmapEncoderOptions.Default);shots.Add((new Bitmap(path),title));Console.WriteLine($"{path} {shot.PixelSize}");window.Close();Dispatcher.UIThread.RunJobs();
   }
   foreach(var (name,scene) in new[]{("very-clean","purity-very-clean"),("clean","purity-clean"),("moderate","purity-moderate"),("elevated","purity-elevated"),("high-risk","purity-high")}){
    app.Controller.Prefs.Background="solid";var window=Scenes.All(app).First(x=>x.Name==scene).Open();window.SetRenderScaling(2);window.Show();Dispatcher.UIThread.RunJobs();AvaloniaHeadlessPlatform.ForceRenderTimerTick(20);Dispatcher.UIThread.RunJobs();
    var path=Path.Combine(folder,"purity-grade5-"+name+"-"+theme+".png");window.CaptureRenderedFrame()!.Save(path,PngBitmapEncoderOptions.Default);Console.WriteLine(path);window.Close();Dispatcher.UIThread.RunJobs();
   }
   Overview(shots,theme=="dark",Path.Combine(folder,"overview-"+theme+".png"));
  }
  return 0;
 }
 // The agreed purity states, one picture each per theme.
 public static int ExportPurity(MeterApp app,string folder){
  Directory.CreateDirectory(folder);
  foreach(var theme in new[]{"dark","light"})foreach(var (file,scene) in new[]{("1-A+","purity-very-clean"),("2-C-VPN和机房","purity-elevated"),("3-B-两个出口","purity-two-exits"),("4-F-不支持地区","purity-unsupported"),("5-无法判断","purity-unmarked"),("6-需要密钥","purity-needs-key"),("7-检测前","purity-idle"),("8-上次结果","purity-reconnected"),("9-部分无响应","purity-partial"),("10-部分无响应且有扣分","purity-partial-deducted"),("11-全部无响应","purity-no-response"),("12-检测中-刚开始","purity-running-start"),("13-检测中-一半","purity-running-half"),("14-检测中-正在查标记","purity-running-query"),("15-城市","purity-city"),("16-长城市名","purity-city-long"),("17-国家对不上","purity-city-mismatch"),("18-没有城市","purity-city-none"),("19-设置页","settings-tools")}.Where(x=>Option("--only") is not {} only||only.Split(',').Any(x.Item2.StartsWith))){
   var p=app.Controller.Prefs;p.Theme=theme;p.FontSize="standard";p.Background="solid";app.ApplyTheme();Dispatcher.UIThread.RunJobs();
   if(scene=="purity-reconnected")Scenes.All(app).First(x=>x.Name=="purity-offline").Open().Close();
   var window=Scenes.All(app).First(x=>x.Name==scene).Open();window.SetRenderScaling(2);window.Show();Dispatcher.UIThread.RunJobs();AvaloniaHeadlessPlatform.ForceRenderTimerTick(20);Dispatcher.UIThread.RunJobs();
   var path=Path.Combine(folder,file+(theme=="dark"?"-深色":"-浅色")+".png");window.CaptureRenderedFrame()!.Save(path,PngBitmapEncoderOptions.Default);Console.WriteLine(path);window.Close();Dispatcher.UIThread.RunJobs();
  }
  return 0;
 }
 // Settings without a title bar, the weekly picture with its window, and the comparison on the network page.
 public static int ExportPages(MeterApp app,string folder){
  Directory.CreateDirectory(folder);
  foreach(var theme in new[]{"dark","light"}){
   void Shoot(string file,string scene,string size="standard",Action<Window>? act=null){
    var p=app.Controller.Prefs;p.Theme=theme;p.FontSize=size;p.Background="solid";app.ApplyTheme();Dispatcher.UIThread.RunJobs();
    Window window;if(scene=="analysis"){app.Controller.Usage=Demo.Weekly();var a=new AnalysisWindow(app);a.Select(null,null);window=a;}else window=Scenes.All(app).First(x=>x.Name==scene).Open();
    window.SetRenderScaling(2);window.Show();Dispatcher.UIThread.RunJobs();act?.Invoke(window);AvaloniaHeadlessPlatform.ForceRenderTimerTick(20);Dispatcher.UIThread.RunJobs();
    var path=Path.Combine(folder,file+(theme=="dark"?"-深色":"-浅色")+".png");window.CaptureRenderedFrame()!.Save(path,PngBitmapEncoderOptions.Default);Console.WriteLine(path);window.Close();Dispatcher.UIThread.RunJobs();
   }
   Shoot("1-设置-顶部","settings-tools");Shoot("2-设置-滚动后","settings-tools",act:w=>w.GetVisualDescendants().OfType<ScrollViewer>().First().Offset=new Vector(0,520));
   Shoot("3-周报-隐藏项目名","weekly");Shoot("4-周报-显示项目名","weekly-names");Shoot("5-周报-没有数据","weekly-none");Shoot("6-周报-记录不完整","weekly-partial");Shoot("7-周报-最大字号","weekly-partial","extraLarge");Shoot("8-用量分析-分享周报按钮","analysis");
   void Below(Window w)=>w.GetVisualDescendants().OfType<ScrollViewer>().First().ScrollToEnd();
   Shoot("20-网络页对比-收起","purity-compare-folded");Shoot("21-网络页对比-收起-检测中","purity-compare-folded-running");Shoot("11-网络页对比-1条","purity-compare-one");Shoot("12-网络页对比-5条","purity-compare-five");Shoot("13-网络页对比-改名中","purity-compare-renaming");
   Shoot("14-网络页对比-最大字号","purity-compare-five","extraLarge");Shoot("15-网络页对比-矮屏","purity-compare-five",act:w=>{w.MaxHeight=420;Dispatcher.UIThread.RunJobs();((MeterWindow)w).ToggleCompare();((MeterWindow)w).ToggleCompare();});Shoot("16-网络页对比-矮屏-滚到底","purity-compare-five",act:w=>{w.MaxHeight=420;Dispatcher.UIThread.RunJobs();Below(w);});
   Shoot("17-网络页对比-检测中","purity-compare-running");Shoot("18-网络页对比-检测失败","purity-compare-failed");Shoot("19-网络页对比-上次结果","purity-compare-previous");
   foreach(var (file,names) in new[]{("9-导出图-隐藏项目名",false),("10-导出图-显示项目名",true)})
    File.WriteAllBytes(Path.Combine(folder,file+(theme=="dark"?"-深色":"-浅色")+".png"),WeeklyCard.Png(WeeklyCard.Draw(WeeklyReportBuilder.Build(Demo.Weekly(),names).Report!,theme=="dark")));
  }
  return 0;
 }
 // Any scenes, for looking around: --only name[:size[:height]],... in both themes.
 public static int ExportScenes(MeterApp app,string folder,string scenes){
  Directory.CreateDirectory(folder);
  foreach(var theme in new[]{"dark","light"})foreach(var one in scenes.Split(',',StringSplitOptions.RemoveEmptyEntries)){
   var part=one.Split(':');var p=app.Controller.Prefs;p.Theme=theme;p.FontSize=part.Length>1?part[1]:"standard";p.Background="solid";app.ApplyTheme();Dispatcher.UIThread.RunJobs();
   var w=Scenes.All(app).First(x=>x.Name==part[0]).Open();app.Controller.Prefs.Theme=theme;app.Controller.Prefs.FontSize=part.Length>1?part[1]:"standard";w.SetRenderScaling(2);w.Show();if(part.Length>2)w.MaxHeight=double.Parse(part[2]);Dispatcher.UIThread.RunJobs();AvaloniaHeadlessPlatform.ForceRenderTimerTick(20);Dispatcher.UIThread.RunJobs();
   w.CaptureRenderedFrame()!.Save(Path.Combine(folder,one.Replace(':','-')+"-"+theme+".png"),PngBitmapEncoderOptions.Default);w.Close();Dispatcher.UIThread.RunJobs();
  }
  return 0;
 }
 // Claude's records in the panel, the analysis window and the weekly picture, and the pages as they are now.
 public static int ExportUsage(MeterApp app,string folder){
  Directory.CreateDirectory(folder);var only=Option("--only");
  foreach(var theme in new[]{"dark","light"})foreach(var (file,scene,size) in new[]{
   ("1-Claude页","claude-ready","standard"),("2-Claude页-没有记录","claude-tokens-none","standard"),("3-Claude页-部分记录读不到","claude-tokens-partial","standard"),("4-Claude页-额度读不到","claude-login","standard"),
   ("5-用量分析-Claude","analysis-claude-ready","standard"),("6-用量分析-Claude-选中项目","analysis-claude-project","standard"),("7-用量分析-Claude-已关闭读取","analysis-claude-off","standard"),("8-用量分析-Codex","analysis-codex","standard"),("9-用量分析-Claude-最大字号","analysis-claude-partial","extraLarge"),
   ("10-周报-全部","weekly-all","standard"),("11-周报-Claude","weekly-claude","standard"),("12-周报-Codex","weekly-codex","standard"),("13-周报-全部-记录不完整-最大字号","weekly-all-partial","extraLarge")}){
   if(only is not null&&!only.Split(',').Contains(file.Split('-')[0]))continue;
   var p=app.Controller.Prefs;p.Theme=theme;p.FontSize=size;p.Background="solid";app.ApplyTheme();Dispatcher.UIThread.RunJobs();
   var window=Scenes.All(app).First(x=>x.Name==scene).Open();window.SetRenderScaling(2);window.Show();Dispatcher.UIThread.RunJobs();AvaloniaHeadlessPlatform.ForceRenderTimerTick(20);Dispatcher.UIThread.RunJobs();
   var path=Path.Combine(folder,file+(theme=="dark"?"-深色":"-浅色")+".png");window.CaptureRenderedFrame()!.Save(path,PngBitmapEncoderOptions.Default);Console.WriteLine(path);window.Close();Dispatcher.UIThread.RunJobs();
  }
  return 0;
 }
 // Claude pages, three tabs and the two new groups of settings.
 public static int ExportClaude(MeterApp app,string folder){
  Directory.CreateDirectory(folder);
  foreach(var theme in new[]{"dark","light"})foreach(var (file,scene,size,group) in new[]{
   ("1-Claude页带用完时间","claude-estimate","standard",""),("2-Claude多组每周额度","claude-groups","standard",""),("3-Claude已暂停","claude-paused","standard",""),("4-Claude未登录","claude-login","standard",""),("5-Claude找不到","claude-missing","standard",""),
   ("6-三标签最大字号","claude-estimate","extraLarge",""),("7-Codex页带用完时间","codex-estimate","standard",""),("8-Antigravity页带用完时间","antigravity-estimate","standard",""),
   ("9-设置-额度提醒-默认","settings-claude","standard","alerts"),("10-设置-额度提醒-打开","settings-claude-chosen","standard","alerts"),("11-设置-Claude-收起","settings-claude","standard","Claude"),("19-设置-Claude-展开","settings-claude-open","standard","Claude"),("20-设置-Claude-没有自动找到","settings-claude-none","standard","Claude"),("12-设置-Claude-展开已选路径","settings-claude-chosen","standard","Claude"),
   ("13-设置-Claude-所选程序找不到自动展开","settings-claude-missing","standard","Claude"),("14-Claude暂时读不到","claude-unavailable","standard",""),("15-Claude已过期","claude-stale","standard",""),("16-Claude不完整","claude-incomplete","standard",""),("17-最大字号-已暂停","claude-paused","extraLarge",""),("18-最大字号-设置-Claude-已选路径","settings-claude-chosen","extraLarge","Claude")}){
   var p=app.Controller.Prefs;p.Theme=theme;p.FontSize=size;p.Background="solid";app.ApplyTheme();Dispatcher.UIThread.RunJobs();
   var window=Scenes.All(app).First(x=>x.Name==(group==""?scene:scene.Replace("settings-","settings-full-"))).Open();window.SetRenderScaling(2);window.Show();Dispatcher.UIThread.RunJobs();
   if(group!=""){var view=window.GetVisualDescendants().OfType<ScrollViewer>().First();var target=window.GetVisualDescendants().OfType<Border>().First(b=>AutomationProperties.GetAutomationId(b)=="group-"+group);view.Offset=new Vector(0,target.TranslatePoint(default,window)!.Value.Y-90);Dispatcher.UIThread.RunJobs();}
   AvaloniaHeadlessPlatform.ForceRenderTimerTick(20);Dispatcher.UIThread.RunJobs();
   var path=Path.Combine(folder,file+(theme=="dark"?"-深色":"-浅色")+".png");window.CaptureRenderedFrame()!.Save(path,PngBitmapEncoderOptions.Default);Console.WriteLine(path);window.Close();Dispatcher.UIThread.RunJobs();
  }
  return 0;
 }
 // The update group as it appears in the settings window, and the panel with its dot.
 public static int ExportUpdates(MeterApp app,string folder){
  Directory.CreateDirectory(folder);
  foreach(var theme in new[]{"dark","light"})foreach(var size in new[]{"standard","extraLarge"}){
   void Shoot(Window window,string name){window.SetRenderScaling(2);window.Show();Dispatcher.UIThread.RunJobs();if(window is SettingsWindow s){s.FocusUpdate();Dispatcher.UIThread.RunJobs();}AvaloniaHeadlessPlatform.ForceRenderTimerTick(20);Dispatcher.UIThread.RunJobs();var path=Path.Combine(folder,theme+"-"+name+(size=="standard"?"":"-"+size)+".png");window.CaptureRenderedFrame()!.Save(path,PngBitmapEncoderOptions.Default);Console.WriteLine(path);window.Close();Dispatcher.UIThread.RunJobs();}
   void Setup(){var p=app.Controller.Prefs;p.Theme=theme;p.FontSize=size;p.Background="solid";app.ApplyTheme();Dispatcher.UIThread.RunJobs();}
   foreach(var scene in Demo.UpdateScenes){Setup();Shoot(Scenes.Update(app,scene),"update-"+scene);}
   Setup();Demo.Update(app.Controller.Updates,"available");Shoot(CodexPanel(app),"panel-dot");
  }
  return 0;
 }
 static Window CodexPanel(MeterApp app){app.Controller.Prefs.SelectedTool="codex";var w=new MeterWindow(app);w.Refresh();return w;}
 static void Overview(List<(Bitmap Image,string Title)> shots,bool dark,string path){
  // Tall settings page sits in its own last column; the panels fill a grid beside it.
  var ink=new SolidColorBrush(Color.Parse(dark?"#F2F2F2":"#202124"));
  Control Card((Bitmap Image,string Title) s)=>new StackPanel{Spacing=12,Children={new Border{CornerRadius=new CornerRadius(14),ClipToBounds=true,HorizontalAlignment=HorizontalAlignment.Center,Child=new Image{Source=s.Image,Width=s.Image.PixelSize.Width/2d,Height=s.Image.PixelSize.Height/2d}},new TextBlock{Text=s.Title,FontSize=16,FontWeight=FontWeight.SemiBold,Foreground=ink,HorizontalAlignment=HorizontalAlignment.Center}}};
  var panels=shots.Take(shots.Count-1).ToArray();var rows=new StackPanel{Spacing=36};
  foreach(var chunk in panels.Chunk(4)){var row=new StackPanel{Orientation=Orientation.Horizontal,Spacing=32};foreach(var s in chunk)row.Children.Add(Card(s));rows.Children.Add(row);}
  var page=new Border{Background=new SolidColorBrush(Color.Parse(dark?"#0E0F11":"#DCDDDF")),Padding=new Thickness(40),Child=new StackPanel{Orientation=Orientation.Horizontal,Spacing=40,Children={rows,Card(shots[^1])}}};
  page.Measure(Size.Infinity);page.Arrange(new Rect(page.DesiredSize));
  using var target=new RenderTargetBitmap(new PixelSize((int)Math.Ceiling(page.Bounds.Width*2),(int)Math.Ceiling(page.Bounds.Height*2)),new Vector(192,192));target.Render(page);target.Save(path,PngBitmapEncoderOptions.Default);Console.WriteLine($"{path} {target.PixelSize}");
 }
}
