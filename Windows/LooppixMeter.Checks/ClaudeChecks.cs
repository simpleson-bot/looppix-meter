using LooppixMeter.Core;
using System.Diagnostics;
using System.Text.Json;

static class ClaudeChecks {
    public static async Task Run(string temp,string python,Action<bool,string> check){
        using var cases=JsonDocument.Parse(File.ReadAllText(Path.Combine(AppContext.BaseDirectory,"claude-quota-cases.json")));
        foreach(var f in cases.RootElement.EnumerateArray()){
            var name="Claude "+f.Get("name").Str();
            try {
                var s=ClaudeQuotaParser.Parse(f.Get("response").GetRawText(),f.Get("now").Date());
                check(f.Get("error").Str()==null&&s.Incomplete==(f.Get("incomplete").ValueKind==JsonValueKind.True),name);
                check(s.Windows.Select(w=>w.Remaining).SequenceEqual(f.Get("remaining").EnumerateArray().Select(v=>v.GetDouble())),name+" percents");
                check(s.Windows.Select(w=>w.Bucket).SequenceEqual(f.Get("groups").EnumerateArray().Select(v=>v.Str())),name+" groups");
                check(s.Windows.Select(w=>w.ResetsAt).SequenceEqual(f.Get("reset").EnumerateArray().Select(v=>v.Date())),name+" reset");
                check(s.Windows.All(w=>w.Minutes==(w.Id=="claude:session"?300:10080)),name+" duration");
            }catch(ReaderException e){check(e.State.ToString()==f.Get("error").Str(),name+" error");}
        }
        check(MeterState.Unavailable.Title(QuotaToolId.Claude)=="暂时读不到","Claude unavailable");
        {
            var at=DateTimeOffset.Now;QuotaWindow Week(string group,double left)=>new("claude:week:"+group,group,group,left,10080,null);
            var mixed=new Snapshot([Week("Model A",20),Week("all models",60),new("claude:session","Claude","Claude",70,300,null)],at,false,null);
            check(ClaudeGroups.Arrange(mixed).Select(ClaudeGroups.Title).SequenceEqual(["5 小时额度","每周额度","每周额度 · Model A"]),"Claude groups in order and named");
            check(QuotaSummary.TrayText([new ClaudeService(mixed).Status])=="Claude：20.0% 剩余 · 每周额度 · Model A","Claude tray names the group");
            foreach(var state in new[]{MeterState.Paused,MeterState.Login,MeterState.Missing,MeterState.Unavailable,MeterState.Stale,MeterState.Offline}){
                var shown=new ClaudeService(null,demoState:state);await shown.Refresh(manual:true);
                check(shown.State==state&&!shown.Busy&&shown.Status.StatusDetail.Length>0&&!shown.Status.StatusDetail.Contains("Codex"),"Claude simulated "+state);
                shown.SetEnabled(false);check(shown.State==MeterState.Disabled,"Claude simulated off");shown.SetEnabled(true);check(shown.State==state,"Claude simulated on again");
            }
            check(MeterState.Paused.Detail(QuotaToolId.Claude) is var why&&why.Contains("可能会消耗额度")&&why.Contains("↻")&&why.Contains("关掉再打开"),"Claude pause gives reason and way back");
        }
        var prior=JsonSerializer.Deserialize<Preferences>("{}")!;
        check(prior.ClaudeEnabled==null&&!prior.ClaudePaused&&prior.ClaudeConfigDir==null,"Claude old preferences");
        var home=Directory.CreateDirectory(Path.Combine(temp,"fake claude")).FullName;
        string Exe(string sub){
            var dir=Directory.CreateDirectory(Path.Combine(home,sub));
            var path=Path.Combine(dir.FullName,OperatingSystem.IsWindows()?"claude.exe":"claude");
            File.WriteAllText(path,"");return path;
        }
        var pathExe=Exe("tools");
        var path=Path.GetDirectoryName(pathExe)!;
        check(ClaudeLocator.Find(null,path,home)==pathExe,"Claude PATH");
        check(ClaudeLocator.Find(null,"."+Path.PathSeparator+path,home,_=>true)==null,"Claude remote or relative PATH");
        var standard=Exe(".local/bin");
        check(ClaudeLocator.Find(null,path,home)==standard,"Claude standard before PATH");
        var older=Exe("versions/2.1.9");var newer=Exe("versions/2.1.10");
        Exe("versions/3.0.0-rc");Exe("9.0.0");
        check(ClaudeLocator.Find(older,path,home)==older,"Claude exact custom");
        File.Delete(older);
        check(ClaudeLocator.Find(older,path,home)==newer,"Claude latest sibling only");
        check(ClaudeLocator.Find(Path.Combine(home,"not-a-version","claude.exe"),path,home)==null,"Claude no unintended fallback");
        check(ClaudeLocator.ValidConfigDir(null)&&ClaudeLocator.ValidConfigDir(home)&&!ClaudeLocator.ValidConfigDir(older)
            &&!ClaudeLocator.ValidConfigDir(pathExe)&&!ClaudeLocator.ValidConfigDir(@"\\server\share"),"Claude local config only");

        var now=DateTimeOffset.Now;int calls=0;
        Task<Snapshot> Read(string _,CancellationToken token){
            calls++;
            if(calls<=2)throw new ReaderException(MeterState.Paused);
            return Task.FromResult(new Snapshot([new("x","x","x",100,300,null)],now,false,null));
        }
        await using var svc=new ClaudeService(_=>Task.FromResult<string?>("mock"),Read,clock:()=>now);
        await svc.Refresh();
        check(svc.Paused&&svc.Snapshot==null&&svc.State==MeterState.Paused&&svc.Status.Id==QuotaToolId.Claude,"Claude guard discards");
        now=now.AddHours(1);
        svc.Sleep();svc.Wake();svc.Network(false);svc.Network(true);svc.Reconnect();
        await svc.Refresh(opened:true);
        check(calls==1&&svc.Paused,"Claude guard blocks all automatic attempts");
        await svc.Refresh(manual:true);
        check(calls==2&&svc.Paused,"Claude manual retry can pause again");
        svc.SetEnabled(false);svc.SetEnabled(true);
        await Wait(svc);
        check(calls==3&&!svc.Paused&&svc.State==MeterState.Green,"Claude explicit re-enable");
        await using var restart=new ClaudeService(_=>Task.FromResult<string?>("mock"),Read,enabled:false,paused:true);
        restart.SetEnabled(true,userAction:false);
        check(calls==3&&restart.Paused,"Claude startup auto detection preserves pause");
        var mock=Path.Combine(home,"mock.py");
        File.WriteAllText(mock,"""
import os, sys, json, time, subprocess
mode, folder = sys.argv[1:3]
assert sys.argv[3:]==['-p','/usage','--output-format','json','--setting-sources','','--strict-mcp-config','--tools','','--no-session-persistence']
assert os.path.basename(os.getcwd()).startswith('looppix-usage-') and not os.listdir('.')
assert not sys.stdin.read()
if mode=='ok': assert os.environ['CLAUDE_CONFIG_DIR']==folder
if mode=='tree':
    child=subprocess.Popen([sys.executable,'-c','import time; time.sleep(90)'])
    with open(os.path.join(folder,'pid'),'w') as f: f.write(str(child.pid))
    time.sleep(90)
if mode=='long': print("x"*5000)
if mode=='login': sys.exit('Please run /login')
print(json.dumps(dict(num_turns=1 if mode=='paid' else 0,total_cost_usd=0,result="Current session: 8% used")))
if mode=='paid':sys.exit(1)
""");
        var client=new ClaudeClient();
        async Task Try(string mode,MeterState expected){
            try{
                var s=await client.FetchAsync(python,mode=="ok"?home:null,timeout:TimeSpan.FromSeconds(10),
                    prefixArguments:[mock,mode,home],maxOutputBytes:1024);
                check(expected==MeterState.Incomplete&&s.State==expected,"Claude argv empty cwd config "+mode);
            }catch(ReaderException e){check(e.State==expected,"Claude process "+mode);}
        }
        await Task.WhenAll(Try("ok",MeterState.Incomplete),Try("long",MeterState.Unavailable),Try("tree",MeterState.Unavailable),
            Try("login",MeterState.Login),Try("paid",MeterState.Paused));
        var pid=Path.Combine(home,"pid");
        check(File.Exists(pid),"Claude timeout reached child");
        if(File.Exists(pid)){
            try{using var child=Process.GetProcessById(int.Parse(File.ReadAllText(pid)));check(child.WaitForExit(3000),"Claude tree gone");}
            catch(ArgumentException){check(true,"Claude tree gone");}
        }
    }
    static async Task Wait(CliQuotaService svc){
        for(int i=0;i<200&&svc.Busy;i++)await Task.Delay(10);
    }
}
