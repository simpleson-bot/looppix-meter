using System.Text.Json;
using LooppixMeter.Core;

// Rules behind the panel: when a signed-out tool is read again, which page comes first, and titles of tasks sent by Orca.
static class PanelRuleChecks {
    public static async Task Run(string temp,Action<bool,string> check) {
        await SignedOut(check);First(check);Orca(temp,check);Wording(check);
    }
    static async Task SignedOut(Action<bool,string> check) {
        var at=new DateTimeOffset(2026,1,5,9,0,0,TimeSpan.Zero);
        bool Opened(double seconds,int failures,bool login)=>RefreshPolicy.ShouldWithBackoff(at.AddSeconds(seconds),at,null,failures,opened:true,signedOut:login);
        check(!Opened(14,1,true)&&!Opened(59,1,true)&&Opened(60,1,true)&&Opened(60,5,true),"signed out: opening reads after a minute, however many failures");
        check(!Opened(60,1,false)&&!Opened(599,1,false)&&Opened(600,1,false)&&!Opened(1199,2,false)&&!Opened(1799,3,false)&&Opened(1800,3,false),"other failures keep 10, 20 and 30 minutes");
        check(!RefreshPolicy.ShouldWithBackoff(at.AddSeconds(120),at,null,1,signedOut:true)&&RefreshPolicy.ShouldWithBackoff(at.AddMinutes(10),at,null,1,signedOut:true),"signed out with the panel closed keeps the back-off");
        check(!RefreshPolicy.ShouldWithBackoff(at.AddSeconds(14),at,null,1,manual:true,signedOut:true)&&RefreshPolicy.ShouldWithBackoff(at.AddSeconds(15),at,null,1,manual:true,signedOut:true),"15 seconds hold for reads by hand");
        check(RefreshPolicy.RetryAfter(at,null)==TimeSpan.Zero&&RefreshPolicy.RetryAfter(at,at)==TimeSpan.FromSeconds(15)&&RefreshPolicy.RetryAfter(at.AddSeconds(14.5),at)==TimeSpan.FromSeconds(.5)&&
            RefreshPolicy.RetryAfter(at.AddSeconds(15),at)==TimeSpan.Zero&&RefreshPolicy.RetryAfter(at.AddSeconds(-1),at)==TimeSpan.Zero,"seconds left");
        foreach(var (state,again) in new[]{(MeterState.Login,true),(MeterState.Unavailable,false),(MeterState.UpdateRequired,false)}) {
            var now=at;var reads=0;
            await using var service=new AntigravityService(_=>Task.FromResult<string?>("agy.exe"),(_,_)=>{reads++;throw new ReaderException(state);},clock:()=>now);
            await service.Refresh();check(reads==1&&service.State==state&&service.RetryAfter==TimeSpan.FromSeconds(15),"first read "+state);
            now=at.AddSeconds(59);await service.Refresh(opened:true);check(reads==1&&service.RetryAfter==TimeSpan.Zero,"not within the minute "+state);
            now=at.AddSeconds(61);await service.Refresh(opened:true);check(reads==(again?2:1),"opened after a minute, "+state);
            now=at.AddSeconds(63);await service.Refresh(opened:true);check(reads==(again?2:1),"not twice in a row, "+state);
        }
        await using var codex=new MeterService(_=>Task.FromResult<string?>(null));check(codex.RetryAfter==TimeSpan.Zero,"Codex starts without a wait");
        await codex.Refresh();check(codex.RetryAfter>TimeSpan.FromSeconds(5)&&codex.RetryAfter<=TimeSpan.FromSeconds(15),"Codex waits after a read");
        check(new MeterService(new Snapshot([],at,false,null)).RetryAfter==TimeSpan.Zero&&new AntigravityService(demo:null).RetryAfter==TimeSpan.Zero,"previews never wait");
    }
    static void First(Action<bool,string> check) {
        QuotaToolStatus T(QuotaToolId id,MeterState s)=>new(id,id.DisplayName(),s!=MeterState.Disabled,false,s,null,"","");
        QuotaToolId? Pick(MeterState claude,MeterState agy,MeterState codex,bool searching=false)=>FirstTool.Pick([T(QuotaToolId.Claude,claude),T(QuotaToolId.Antigravity,agy),T(QuotaToolId.Codex,codex)],searching);
        const MeterState on=MeterState.Green,off=MeterState.Disabled,gone=MeterState.Missing,login=MeterState.Login;
        check(Pick(on,on,on)==QuotaToolId.Codex&&Pick(on,on,login)==QuotaToolId.Codex&&Pick(on,on,MeterState.Offline)==QuotaToolId.Codex,"Codex comes first whenever it is there");
        check(Pick(on,on,gone)==QuotaToolId.Claude&&Pick(off,on,gone)==QuotaToolId.Antigravity&&Pick(gone,on,gone)==QuotaToolId.Antigravity,"then Claude, then Antigravity");
        check(Pick(login,on,gone)==QuotaToolId.Antigravity&&Pick(login,gone,gone)==QuotaToolId.Claude&&Pick(MeterState.Loading,on,gone)==QuotaToolId.Claude&&Pick(MeterState.Paused,on,gone)==QuotaToolId.Antigravity&&Pick(MeterState.Paused,gone,gone)==QuotaToolId.Claude,"a tool that works before one that needs signing in");
        check(Pick(on,on,MeterState.Loading) is null&&Pick(on,on,gone,true) is null&&Pick(gone,off,gone) is null&&Pick(on,off,on,true)==QuotaToolId.Codex,"no choice before the lookup is over, and none without tools");
        var old=JsonSerializer.Deserialize<Preferences>("""{"SelectedTool":"claude"}""")!;old.Normalize();var fresh=new Preferences();
        check(!old.ToolChosen&&old.SelectedTool=="claude"&&!fresh.ToolChosen&&fresh.SelectedTool=="codex","settings of earlier versions still load");
    }
    // Made-up text in the shape of the real thing; the words in between are not relied on.
    const string Intro="You are working inside Orca, a made-up tool for this check.\nSome rules.\n\n=== CLI COMMANDS ===\nexample --task x\n\n---\n\n";
    static void Orca(string temp,Action<bool,string> check) {
        Instruction From(string s)=>Instruction.From(s)!;
        check(From(Intro+"=== TASK ===\n# 整理示例相册\n先看说明。").Title=="整理示例相册"&&From(Intro+"=== TASK ===\r\n检查示例页面，再写报告").Title=="检查示例页面","the task is the title");
        check(From(Intro+new string('x',5000)+"\n=== TASK ===\n整理示例相册").Title=="整理示例相册"&&!From(Intro+"=== TASK ===\n整理示例相册").Truncated,"also behind a long introduction");
        check(From(Intro+"=== TASK ===\n整理示例相册\n=== TASK ===\n第二段").Text.StartsWith("整理示例相册"),"the first such line counts");
        check(From(Intro+"=== TASK ===\n整理 token=abcdefgh123").Text.Contains("[已隐藏]"),"secrets stay hidden");
        foreach(var none in new[]{Intro,Intro+"=== TASK ===\n  \n",Intro[..70]})check(From(none).Text==OrcaTask.Unknown,"no task in the record");
        check(From("请看 Orca 的说明\n=== TASK ===\n别的").Text.StartsWith("请看 Orca")&&From("You are a helpful example").Title=="You are a helpful ex…","other text is left alone");
        foreach(var head in new[]{"## My request:\n","## 我的请求：\r\n","# Files mentioned by the user:\nexample.png\n\n## My request:\n","<environment_context>made up</environment_context>\n","<environment_context>made up</environment_context>\n## 我的请求：\n"}){
            check(From(head+Intro+"=== TASK ===\n整理示例相册").Title=="整理示例相册"&&From(head+Intro).Text==OrcaTask.Unknown,"behind the heading "+head.ReplaceLineEndings(" "));
            check(From(head+Intro+new string('x',5000)+"\n=== TASK ===\n整理示例相册").Text=="整理示例相册","also when long");
        }
        check(From(Intro+"=== TASK ===\n## My request:\n整理示例相册").Title=="整理示例相册","a heading inside the task goes too");
        foreach(var head in new[]{"","## My request:\n"}){
            var quoting=From(head+Intro+"=== TASK ===\n# 检查示例标题\n带 `## My request:` 或 `## 我的请求：` 的记录。");
            check(quoting.Title=="检查示例标题"&&quoting.Merge(From("再看一遍")).Title=="检查示例标题","a task that only mentions the heading keeps its beginning: "+quoting.Title);
        }
        check(From("说明\n## My request:\n整理示例相册").Text=="整理示例相册"&&From("## 我的请求：\n检查示例页面").Text=="检查示例页面","other requests as before");
        var at=new DateTimeOffset(new DateTime(2026,3,4,15,6,0));var task=new SettledTask("t","c","/示例",at,at.AddHours(2),new(10,0,1),Instruction:From(Intro));
        check(task.Title=="Orca 任务 · 3月4日 15:06","time stands in for a title: "+task.Title);
        check(From(Intro).Merge(From("整理示例相册")).Text=="整理示例相册"&&From("整理示例相册").Merge(From(Intro)).Text=="整理示例相册","a real instruction replaces the stand-in");
        // Records already indexed by an earlier version, which kept the beginning of the introduction.
        var home=Directory.CreateDirectory(Path.Combine(temp,"orca-home")).FullName;var folder=Directory.CreateDirectory(Path.Combine(home,"sessions")).FullName;var cache=Path.Combine(home,"index.json");
        string Row(string type,object payload)=>JsonSerializer.Serialize(new{timestamp="2026-03-04T07:06:00Z",type,payload});
        void Log(string id,string text)=>File.WriteAllText(Path.Combine(folder,id+".jsonl"),string.Join("\n",
            Row("session_meta",new{id,cwd="/示例"}),Row("event_msg",new{type="task_started",turn_id="turn-"+id}),
            Row("response_item",new{type="message",role="user",turn_id="turn-"+id,content=new[]{new{type="input_text",text}}}),
            Row("event_msg",new{type="token_count",info=new{total_token_usage=new{input_tokens=10,output_tokens=1},last_token_usage=new{input_tokens=10,output_tokens=1}}}),
            Row("event_msg",new{type="task_complete",turn_id="turn-"+id}))+"\n");
        Log("a",Intro+"=== TASK ===\n整理示例相册");Log("b","检查示例页面");
        var first=new UsageIndex(home,cache).Scan();check(first.Tasks.Select(t=>t.Title).Order().SequenceEqual(new[]{"检查示例页面","整理示例相册"}.Order()),"titles from records");
        var stored=JsonSerializer.Deserialize<Dictionary<string,UsageIndex.Cursor>>(File.ReadAllText(cache))!;
        foreach(var state in stored.Values.Select(x=>x.State))foreach(var (id,t) in state.Tasks.ToArray())if(id=="turn-a")state.Tasks[id]=t with{Instruction=new(Intro,true)};
        File.WriteAllText(cache,JsonSerializer.Serialize(stored));
        // An index without a version is an old one, whatever its texts look like.
        File.WriteAllText(cache,System.Text.RegularExpressions.Regex.Replace(File.ReadAllText(cache),"\"Version\":\\d+,?",""));
        long Size()=>Directory.GetFiles(folder).Sum(f=>new FileInfo(f).Length);
        var again=new UsageIndex(home,cache).Scan();
        check(again.Tasks.Any(t=>t.Title=="整理示例相册")&&again.BytesRead==Size()&&again.Tasks.Sum(t=>t.Tokens.Total)==22,"an old index is read once more: "+again.BytesRead);
        check(new UsageIndex(home,cache).Scan().BytesRead==0,"and only once");
        // Texts do not decide: whatever a current index holds is kept, also what reads like the introduction.
        foreach(var (name,head) in new[]{("c",""),("d","## My request:\n"),("e","## 我的请求：\n")})Log(name,head+Intro+"=== TASK ===\n整理示例相册 "+name);
        var before=Size();var added=new UsageIndex(home,cache).Scan();check(added.BytesRead>0&&added.BytesRead<before&&new[]{"c","d","e"}.All(n=>added.Tasks.Any(t=>t.Title=="整理示例相册 "+n)),"wrapped records have their titles too");
        for(var i=0;i<2;i++){var next=new UsageIndex(home,cache).Scan();check(next.BytesRead==0&&next.Tasks.Count==5&&next.Tasks.Count(t=>t.Title.StartsWith("整理示例相册"))==4,"start "+(i+2)+" reads nothing: "+next.BytesRead);}
        stored=JsonSerializer.Deserialize<Dictionary<string,UsageIndex.Cursor>>(File.ReadAllText(cache))!;
        foreach(var state in stored.Values.Select(x=>x.State))foreach(var (id,t) in state.Tasks.ToArray())if(id=="turn-a")state.Tasks[id]=t with{Instruction=new(Intro,true)};
        File.WriteAllText(cache,JsonSerializer.Serialize(stored));check(new UsageIndex(home,cache).Scan().BytesRead==0,"the version decides, not the text");

        // Existing v1 index cache with stored Chinese markers ("Orca 任务", "\n补充：", "[已隐藏]") must load without re-reading.
        var compatHome=Directory.CreateDirectory(Path.Combine(temp,"orca-compat")).FullName;
        var compatFolder=Directory.CreateDirectory(Path.Combine(compatHome,"sessions")).FullName;
        var compatCache=Path.Combine(compatHome,"index.json");
        var compatLog=Path.Combine(compatFolder,"legacy.jsonl");
        File.WriteAllText(compatLog,"{}\n");
        var logInfo=new FileInfo(compatLog);
        var legacyAt=new DateTimeOffset(2026,3,5,14,20,0,TimeSpan.FromHours(8));
        var legacyCache=new Dictionary<string,UsageIndex.Cursor>{
            [compatLog]=new(){
                Version=1,Offset=logInfo.Length,Created=logInfo.CreationTimeUtc.Ticks,
                State=new(){
                    Conversation="legacy-conv",Cwd="/示例",
                    Tasks=new(){
                        ["t-orca"]=new("t-orca","legacy-conv","/示例",legacyAt,legacyAt.AddMinutes(5),new(100,0,20),Instruction:new("Orca 任务",false)),
                        ["t-merged"]=new("t-merged","legacy-conv","/示例",legacyAt,legacyAt.AddMinutes(6),new(200,0,30),Instruction:new("修复登录问题\n补充：顺便检查超时",false)),
                        ["t-secret"]=new("t-secret","legacy-conv","/示例",legacyAt,legacyAt.AddMinutes(7),new(300,0,40),Instruction:new("检查 [已隐藏] 配置",false))
                    }
                }
            }
        };
        File.WriteAllText(compatCache,JsonSerializer.Serialize(legacyCache));
        var loaded=new UsageIndex(compatHome,compatCache).Scan();
        var byId=loaded.Tasks.ToDictionary(t=>t.Id);
        check(loaded.BytesRead==0&&loaded.Tasks.Count==3,"legacy v1 cache loads without re-reading");
        check(byId["t-orca"].Instruction is {Text:"Orca 任务",IsOrcaUnknown:true,DisplayText:"Orca 任务"}&&byId["t-orca"].Title==OrcaTask.Title(legacyAt),"legacy Orca sentinel recognized and formatted");
        check(byId["t-merged"].Instruction is {Text:"修复登录问题\n补充：顺便检查超时",IsOrcaUnknown:false}&&byId["t-merged"].Title=="修复登录问题","legacy follow-up marker splits title");
        check(byId["t-secret"].Instruction is {Text:"检查 [已隐藏] 配置",DisplayText:"检查 [已隐藏] 配置"}&&byId["t-secret"].Title=="检查 [已隐藏] 配置","legacy redacted marker preserved");
        // Chinese prompt-cleaning rules in Usage.cs stay intact.
        check(From("那你再帮我把透明度调大一点可以吗").Title=="调整透明度"&&From("把磨砂调整透明一点").Title=="调整磨砂透明度","Chinese prompt-cleaning rules stay intact");
    }
    static void Wording(Action<bool,string> check) {
        foreach(var tool in new[]{QuotaToolId.Codex,QuotaToolId.Antigravity,QuotaToolId.Claude})check(MeterState.Stale.Detail(tool)=="这是之前的数据，点 ↻ 重新读取。","old data in plain words, "+tool);
        check(PurityEvaluator.FullScore==96&&PurityText.ScoreSpoken(64)=="纯净度 64，满分 96，越高越干净","the scale is spoken");
    }
}
