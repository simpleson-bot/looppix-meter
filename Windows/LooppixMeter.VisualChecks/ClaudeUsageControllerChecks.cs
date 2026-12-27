using LooppixMeter.Desktop;
using LooppixMeter.Core;

static class ClaudeUsageControllerChecks {
    sealed class SwitchingRows(IReadOnlyList<ClaudeProjectDay> rows,Action switchSource):IReadOnlyList<ClaudeProjectDay>{
        public int Count=>rows.Count;
        public ClaudeProjectDay this[int i]=>rows[i];
        public IEnumerator<ClaudeProjectDay> GetEnumerator(){switchSource();return rows.GetEnumerator();}
        System.Collections.IEnumerator System.Collections.IEnumerable.GetEnumerator()=>GetEnumerator();
    }
    public static void RefreshDuringSwitch(MeterApp app,Action<bool,string> check){
        var controller=app.Controller;
        var result=controller.ClaudeUsage.Result!;
        controller.DemoClaudeUsage=new(result with{Rows=new SwitchingRows(result.Rows,()=>controller.DemoClaudeUsage=new(Busy:true))});
        var panel=new MeterWindow(app);
        panel.Refresh();
        check(controller.ClaudeUsage.Busy,"Claude switched while rendering previous snapshot");
        panel.Refresh();
        panel.Close();
    }
    public static void PausePersistence(Action<bool,string> check){
        var root=Directory.CreateTempSubdirectory("lm-pause-");
        var settings=Path.Combine(root.FullName,"settings.json");
        var marker=Path.Combine(root.FullName,"claude-paused");
        var prefs=new Preferences{ClaudeEnabled=true};
        prefs.SaveTo(settings);
        int calls=0;
        var now=DateTimeOffset.Now;
        var service=new ClaudeService(_=>Task.FromResult<string?>("mock"),(_,_)=>{
            calls++;
            if(calls==1)throw new ReaderException(MeterState.Paused);
            return Task.FromResult(new Snapshot([new("demo","demo","demo",70,300,null)],now,false,null));
        },clock:()=>now);
        var controller=new MeterController(false,simulated:new AntigravityService(demo:null),initialPrefs:prefs,
            simulatedClaude:service,saveAction:p=>p.SaveTo(settings),purityKeyStore:new MemoryPurityKeyStore(),
            codexService:new MeterService(Demo.Quota()));
        try{
            using(var held=File.Open(settings,FileMode.Open,FileAccess.Read,FileShare.Read)){
                Directory.CreateDirectory(marker);
                var read=service.Refresh();Scenes.Until(()=>read.IsCompleted);
                check(service.Paused&&controller.Tools.Single(t=>t.Id==QuotaToolId.Claude).StatusDetail.Contains("没能保存"),
                    "Claude page explains unsaved pause");
                Directory.Delete(marker);
                var retry=controller.RefreshAll();Scenes.Until(()=>retry.IsCompleted);
                check(calls==1&&File.Exists(marker)&&Preferences.LoadFrom(settings).ClaudePaused,"Claude retry writes fallback without CLI");
            }
            var saved=controller.RefreshAll();Scenes.Until(()=>saved.IsCompleted);
            check(controller.SaveError==null&&calls==1,"Claude retry repairs settings");
            now=now.AddMinutes(20);
            var resume=service.Refresh(manual:true);Scenes.Until(()=>resume.IsCompleted);
            check(calls==2&&!File.Exists(marker)&&!Preferences.LoadFrom(settings).ClaudePaused,"Claude confirmed resume clears both");
        }finally{
            var stop=controller.DisposeAsync().AsTask();Scenes.Until(()=>stop.IsCompleted);stop.GetAwaiter().GetResult();
            root.Delete(true);
        }
    }
    public static void Run(Action<bool,string> check){
        if(!OperatingSystem.IsWindows())return;
        var root=Directory.CreateTempSubdirectory("lm-claude-controller-");
        var controller=new MeterController(true);
        try{
            string Home(string name){
                var folder=root.CreateSubdirectory(name);
                folder.CreateSubdirectory("projects");
                return folder.FullName;
            }
            var a=Home("first");
            var b=Home("second");
            var cache=Path.Combine(root.FullName,"test-index.json");
            var line="""{"type":"assistant","cwd":"/demo","timestamp":"2025-01-01T00:00:00Z","message":{"id":"demo","usage":{"input_tokens":1,"cache_creation_input_tokens":2,"cache_read_input_tokens":3,"output_tokens":4}}}""";
            File.WriteAllText(Path.Combine(a,"projects","first.jsonl"),line+"\n");
            bool Wait(Func<bool> until)=>SpinWait.SpinUntil(until,TimeSpan.FromSeconds(5));
            controller.SetClaudeConfigDir(a);
            controller.SetClaudeEnabled(true);
            check(controller.ClaudeUsage==new ClaudeUsageState(),"Claude preview never starts usage");
            controller.SetClaudeEnabled(false);
            controller.StartClaudeUsage(cache);
            check(controller.ClaudeUsage==new ClaudeUsageState()&&!File.Exists(cache),"Claude disabled never starts usage");
            controller.SetClaudeEnabled(true);
            check(Wait(()=>controller.ClaudeUsage is {Result.Messages:1,IndexedAt:not null,Busy:false}),"Claude enabled scans fake data");
            controller.SetClaudeConfigDir(b);
            check(Wait(()=>controller.ClaudeUsage.Empty),"Claude changed to empty folder");
            using var entered=new ManualResetEventSlim();
            using var release=new ManualResetEventSlim();
            var mainThread=Environment.CurrentManagedThreadId;
            void HoldFirstScan(){
                if(mainThread==Environment.CurrentManagedThreadId||!controller.ClaudeUsage.Busy)return;
                entered.Set();
                release.Wait(TimeSpan.FromSeconds(5));
            }
            controller.Changed+=HoldFirstScan;
            controller.SetClaudeConfigDir(a);
            check(entered.Wait(TimeSpan.FromSeconds(5))&&controller.ClaudeUsage is {Busy:true,Result:null,Empty:false},"Claude new source busy before read on worker thread");
            controller.SetClaudeConfigDir(b);
            controller.Changed-=HoldFirstScan;
            release.Set();
            check(Wait(()=>controller.ClaudeUsage.Empty),"Claude rapid switch ignores stale results");
            controller.SetClaudeConfigDir(a);
            controller.SetIndexSleeping(true);
            check(controller.ClaudeUsage==new ClaudeUsageState(),"Claude sleep cancels and clears");
            controller.SimulateWake();
            check(Wait(()=>controller.ClaudeUsage.Result?.Messages==1),"Claude wake rescans");
            controller.SetClaudeEnabled(false);
            check(controller.ClaudeUsage==new ClaudeUsageState(),"Claude off clears");
            File.AppendAllText(Path.Combine(a,"projects","first.jsonl"),"invalid\n");
            controller.SetClaudeEnabled(true);
            check(Wait(()=>controller.ClaudeUsage.Incomplete),"Claude incomplete flag");
        }finally{
            controller.DisposeAsync().AsTask().GetAwaiter().GetResult();
            check(controller.ClaudeUsage==new ClaudeUsageState(),"Claude exit clears");
            root.Delete(true);
        }
    }
}
