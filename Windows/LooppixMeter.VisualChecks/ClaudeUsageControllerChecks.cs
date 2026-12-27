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
