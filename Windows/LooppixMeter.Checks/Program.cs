using LooppixMeter.Core;
using System.Net;
using System.Net.Http;
using System.Text;
using System.Text.Json;
using System.Diagnostics;
if(args.Length==2&&args[0]=="--inspect-home") {
 var result=new UsageIndex(args[1]).Scan();
 Console.WriteLine(JsonSerializer.Serialize(new{files=result.Files,tasks=result.Tasks.Count,active=result.Active,partial=result.Tasks.Count(x=>x.Partial),tokens=result.Tasks.Sum(x=>x.Tokens.Total),skipped=result.Skipped,unreadable=result.Unreadable,bytesRead=result.BytesRead}));return 0;
}
if(args.Length==1&&args[0]=="--verify-agy-schema") {
 var found=AntigravityLocator.Find(null);
 if(found is null){Console.WriteLine(JsonSerializer.Serialize(new{found=false}));return 1;}
 try{
  var snap=await new AntigravityClient().FetchAsync(found);
  Console.WriteLine(JsonSerializer.Serialize(new{found=true,parsedOk=snap.State.IsQuota(),groups=snap.Windows.Select(w=>w.Bucket).Distinct().Count(),windowCount=snap.Windows.Count,hasResetCount=snap.Windows.Count(w=>w.ResetsAt is not null),missingResetCount=snap.Windows.Count(w=>w.ResetsAt is null),periods=snap.Windows.Select(w=>w.Period).Distinct().OrderBy(x=>x).ToArray()}));
  return snap.State.IsQuota()?0:2;
 }catch(ReaderException e){Console.WriteLine(JsonSerializer.Serialize(new{found=true,parsedOk=false,state=e.State.ToString()}));return 2;}
}
if(args.Length==2&&args[0]=="--verify-claude-schema") {
 try{
  var snap=await new ClaudeClient().FetchAsync(ClaudeLocator.Find(args[1])??throw new ReaderException(MeterState.Missing),null);
  Console.WriteLine(JsonSerializer.Serialize(new{parsedOk=true,complete=!snap.Incomplete,allResets=snap.Windows.All(w=>w.ResetsAt!=null)}));return 0;
 }catch{Console.WriteLine("Claude schema check failed");return 2;}
}
int count=0;var failed=new List<string>();
void Check(bool value,string name){lock(failed){count++;if(!value)failed.Add(name);}}
JsonElement J(string s)=>JsonDocument.Parse(s).RootElement.Clone();
QuotaMonitorChecks.Run(Check);
WeeklyReportChecks.Run(Check);
if(OperatingSystem.IsWindows())ClaudeUsageChecks.Run(Check);
var now=DateTimeOffset.Now;
foreach(var (remaining,state) in new[]{(0d,MeterState.Red),(34.9,MeterState.Red),(35d,MeterState.Yellow),(65d,MeterState.Yellow),(65.1,MeterState.Green),(100d,MeterState.Green)})Check(States.FromRemaining(remaining)==state,$"boundary {remaining}");
using(var fixtures=JsonDocument.Parse(File.ReadAllText(Path.Combine(AppContext.BaseDirectory,"quota-cases.json"))))foreach(var f in fixtures.RootElement.EnumerateArray())Check(QuotaParser.Parse(f.Get("response")).State.ToString().ToLowerInvariant()==f.Get("state").Str(),"shared Mac fixture "+f.Get("name").Str());
foreach(var input in new[]{"true","\"12\"","null","{}","[]"})Check(QuotaParser.Parse(J("{\"rateLimits\":{\"primary\":{\"usedPercent\":"+input+"}}}")).State==MeterState.Unavailable,"invalid quota "+input);
var q=QuotaParser.Parse(J("{\"rateLimits\":{\"primary\":{\"usedPercent\":-10,\"windowDurationMins\":10080},\"secondary\":{\"usedPercent\":110}}}"),now);Check(q.Windows[0].Remaining==100&&q.Windows[1].Remaining==0,"quota clamping");Check(q.Windows[0].Period=="每周额度","actual quota period");Check(!q.Fresh(now.AddSeconds(600))&&!q.Fresh(now.AddSeconds(-1)),"stale and clock rollback");
var reset=QuotaParser.Parse(J("{\"rateLimits\":{},\"rateLimitResetCredits\":{\"availableCount\":2,\"credits\":[{\"status\":\"available\",\"resetType\":\"codexRateLimits\",\"expiresAt\":1900000000}]}}"));Check(reset.Resets?.Count==2&&reset.Resets.Expirations.Count==1,"reset count and expiry");
Check(!RefreshPolicy.Should(now,now.AddSeconds(-14),null,true),"manual throttle");Check(RefreshPolicy.Should(now,now.AddSeconds(30),now.AddSeconds(30),true),"clock rollback refresh");Check(RefreshPolicy.Should(now,null,null),"initial refresh");Check(!RefreshPolicy.Should(now,now.AddMinutes(-2),now.AddSeconds(-30),opened:true),"fresh panel not queried");Check(RefreshPolicy.Should(now,now.AddMinutes(-2),now.AddMinutes(-2),opened:true),"stale panel refresh");
var p=new Preferences();foreach(var dark in new[]{false,true})foreach(var scheme in new[]{"green","colorful","custom"}){
 p=new Preferences{UsagePalette=scheme};var colors=Palette.Colors(p,dark);Check(colors.Distinct().Count()==4,"four palette shades");foreach(var c in colors)Check(Palette.Contrast(Palette.Readable(c,dark),dark?"#252629":"#FFFFFF")>=4.5,"palette text contrast");
 for(int i=0;i<4;i++){var expected=Palette.Colors(p,dark);Palette.Edit(p,i,"#123456",dark);Check(Enumerable.Range(0,4).All(j=>p.CustomColors[j]==(j==i?"#123456":expected[j])),"single color preserves actual shades");}
}
p=new();var saved=p.CustomColors.ToArray();Palette.Edit(p,1,Palette.Colors(p,true)[1],true);Check(p.UsagePalette=="green"&&p.CustomColors.SequenceEqual(saved),"opening color editor does not save");
foreach(var hex in new[]{"#FFFFFF","#000000","#FFFF00","#FF0000"})foreach(var dark in new[]{false,true})Check(Palette.Contrast(Palette.Readable(hex,dark),dark?"#252629":"#FFFFFF")>=4.5,"custom contrast");
p.Transparency=double.NaN;p.CustomColors=["bad"];p.Accent="invalid";p.Normalize();Check(p.Transparency==80&&p.CustomColors.Length==4&&p.Accent=="#199A61","corrupt settings normalized");
foreach(var (raw,title) in new[]{("能不能调整磨砂透明度一点","调整磨砂透明度"),("请修复 Codex 未找到的问题","修复 Codex 识别"),("能不能在外观设置里面加一个透明度滑块","添加透明度滑块")})Check(Instruction.From(raw)?.Title==title,"concise title "+title);
Check(Instruction.From("# AGENTS.md\nDo this") is null,"ignore contextual instructions");Check(Instruction.From("<in-app-browser-context>secret page</in-app-browser-context>\n## My request:\n帮我修改字体")?.Text=="帮我修改字体","keep only real request");
var secret=Instruction.From("password=secret123 cookie=abc sk-1234567890 https://example.org/private Bearer abcdefgh");Check(secret is not null&&!secret.Text.Contains("secret123")&&!secret.Text.Contains("abcdefgh")&&!secret.Text.Contains("https://"),"redact retained excerpts");Check(Instruction.From(new string('字',1300)) is {Truncated:true,Text.Length:1200},"excerpt bound");Check(Instruction.From("不要修改字体大小")?.Title.StartsWith("不要")==true,"preserve prohibition");
var log=new LogState();void Feed(object row)=>log.Consume(JsonSerializer.SerializeToUtf8Bytes(row));
Feed(new{type="session_meta",payload=new{id="conversation",cwd=@"C:\Projects\中文目录"}});
Feed(new{type="event_msg",timestamp=now, payload=new{type="task_started",turn_id="one"}});
Feed(new{type="response_item",payload=new{role="user",content=new[]{new{type="input_text",text="请修复 Codex 识别"}},internal_chat_message_metadata_passthrough=new{turn_id="one"}}});
Feed(new{type="event_msg",payload=new{type="token_count",info=new{total_token_usage=new{input_tokens=80,output_tokens=20,cached_input_tokens=40},last_token_usage=new{input_tokens=80,output_tokens=20,cached_input_tokens=40}}}});
Check(log.Tasks.Count==0&&log.Pending?.Tokens.Total==100,"active task excluded");
Feed(new{type="event_msg",timestamp=now,payload=new{type="task_complete",turn_id="one"}});Check(log.Tasks["one"].Tokens.Total==100&&!log.Tasks["one"].Partial&&log.Tasks["one"].Title=="修复 Codex 识别","completed task counter and instruction");
Feed(new{type="event_msg",timestamp=now,payload=new{type="task_started",turn_id="two"}});Feed(new{type="event_msg",payload=new{type="token_count",info=new{total_token_usage=new{input_tokens=320,output_tokens=80,cached_input_tokens=160}}}});Feed(new{type="event_msg",timestamp=now,payload=new{type="turn_aborted",turn_id="two"}});Check(log.Tasks["two"].Tokens.Total==300&&log.Tasks["two"].Aborted,"aborted keeps known delta");
var duplicate=log.Tasks["one"] with{Partial=true,Tokens=new(10000)};Check(UsageIndex.Deduplicate([duplicate,log.Tasks["one"]]).Single().Tokens.Total==100,"fork duplicate keeps complete record");Check(UsageSummary.Filter([log.Tasks["one"] with{Completed=now.AddHours(1)}],7,now).Count==0,"exclude future tasks");Check(UsageSummary.ProjectName(@"C:\Users\测试\Project")=="Project","Windows project path");Check(UsageSummary.Percentage(1,100000)=="<0.1%","tiny share");var parts=Enumerable.Range(0,7).Select(i=>new UsagePart(i.ToString(),i.ToString(),100-i,"")).ToList();Check(UsageSummary.Compact(parts).Sum(x=>x.Total)==parts.Sum(x=>x.Total)&&UsageSummary.Compact(parts).Last().Other,"compact chart covers all tokens");
var temp=Path.Combine(Path.GetTempPath(),"looppix-check-"+Guid.NewGuid());Directory.CreateDirectory(temp);
try{
 var install=Path.Combine(temp,"Codex 安装 目录");Directory.CreateDirectory(Path.Combine(install,"resources"));var gui=Path.Combine(install,"Codex.exe");var cli=Path.Combine(install,"resources","codex.exe");File.WriteAllText(gui,"GUI");File.WriteAllText(cli,"CLI");File.WriteAllText(Path.Combine(install,"chrome_100_percent.pak"),"marker");Check(CodexLocator.NativeExecutable(gui)==cli,"desktop selection resolves bundled CLI instead of Electron GUI");Check(CodexLocator.NativeExecutable(cli)==cli,"native CLI selection preserved");
 var sessions=Path.Combine(temp,"sessions");Directory.CreateDirectory(sessions);var file=Path.Combine(sessions,"sample.jsonl");
 var rows=new[]{JsonSerializer.Serialize(new{type="session_meta",payload=new{id="c",cwd="project"}}),JsonSerializer.Serialize(new{type="event_msg",timestamp=now,payload=new{type="task_started",turn_id="test"}}),JsonSerializer.Serialize(new{type="event_msg",payload=new{type="token_count",info=new{total_token_usage=new{input_tokens=80,output_tokens=20},last_token_usage=new{input_tokens=80,output_tokens=20}}}})};
 File.WriteAllText(file,string.Join("\n",rows)+"\n");var index=new UsageIndex(temp,Path.Combine(temp,"index.json"));var first=index.Scan();Check(first.Tasks.Count==0&&first.Active==1,"stream active task");File.AppendAllText(file,JsonSerializer.Serialize(new{type="event_msg",timestamp=now,payload=new{type="task_complete",turn_id="test"}}));Check(index.Scan().Tasks.Count==0,"unfinished line deferred");File.AppendAllText(file,"\n");var done=index.Scan();Check(done.Tasks.Count==1&&done.Tasks[0].Tokens.Total==100,"incremental completion");Check(index.Scan().BytesRead==0,"unchanged scan reads no bytes");Check(new UsageIndex(temp,Path.Combine(temp,"index.json")).Scan().Tasks.Count==1,"cached restart");File.WriteAllText(file,"{}\n");Check(index.Scan().Tasks.Count==0,"truncation removes old counters");File.Delete(file);Check(index.Scan().Files==0,"deleted log removed");
 // A cache may parse correctly but still contain a null cursor or state.
 var cache=Path.Combine(temp,"index.json");
 File.WriteAllText(file,string.Join("\n",rows)+"\n");
 foreach(var bad in new object?[]{null,new{Created=File.GetCreationTimeUtc(file).Ticks,Offset=new FileInfo(file).Length,State=(object?)null}}){
  File.WriteAllText(cache,JsonSerializer.Serialize(new Dictionary<string,object?>{{file,bad}}));
  try{var recovered=new UsageIndex(temp,cache);Check(recovered.Scan().Active==1&&recovered.Scan().BytesRead==0&&new UsageIndex(temp,cache).Scan().BytesRead==0,"rebuild invalid cursor");}
  catch(NullReferenceException){Check(false,bad is null?"null cursor":"null state");}
 }
 File.WriteAllText(cache,"{}");var retry=new UsageIndex(temp,cache);
 // A non-empty directory blocks atomic replacement on Windows and Unix.
 File.Delete(cache);Directory.CreateDirectory(cache);File.WriteAllText(Path.Combine(cache,"block"),"");
 Check(retry.Scan().Active==1,"cache write failure keeps live result");
 Check(!Directory.EnumerateFiles(temp,"index.json*.tmp").Any(),"failed cache write removes temp");
 Directory.Delete(cache,true);
 Check(retry.Scan().BytesRead==0&&File.Exists(cache)&&new UsageIndex(temp,cache).Scan().BytesRead==0,"retry pending cache without input");
 if(OperatingSystem.IsWindows()){
  var locked=new UsageIndex(temp,cache);File.AppendAllText(file,"{}\n");
  using(File.Open(cache,FileMode.Open,FileAccess.ReadWrite,FileShare.None))Check(locked.Scan().BytesRead==3,"read while cache locked");
  Check(!Directory.EnumerateFiles(temp,"index.json*.tmp").Any(),"locked cache leaves no temp");
  Check(locked.Scan().BytesRead==0&&new UsageIndex(temp,cache).Scan().BytesRead==0,"retry after releasing lock");
 }
 // Exercise actual subprocess I/O without using real login information.
 // The mock marks the moment it holds the quota request, so stopping it never depends on how fast python starts.
 var mock=Path.Combine(temp,"mock.py");File.WriteAllText(mock,"import sys,json,time,os\nmode=sys.argv[1]\ndef ready():\n with open(sys.argv[2]+'.tmp','w') as f: f.write(str(os.getpid()))\n os.replace(sys.argv[2]+'.tmp',sys.argv[2]+'.ready')\nfor line in sys.stdin:\n m=json.loads(line)\n if m.get('id')==1: print(json.dumps({'id':1,'result':{}}),flush=True)\n if m.get('id')==2:\n  ready()\n  if mode=='timeout': time.sleep(90)\n  if mode=='exit': sys.exit(1)\n  if mode=='login': print(json.dumps({'id':2,'error':{'message':'Unauthorized: login expired'}}),flush=True)\n  else: print(json.dumps({'id':2,'result':{'rateLimits':{'primary':{'usedPercent':10}}}}),flush=True)\n");
 var python=OperatingSystem.IsWindows()?"python":"/usr/bin/python3";
 var resolverCalls=0;await using var service=new MeterService(_=>{resolverCalls++;return Task.FromResult<string?>(null);});await service.Refresh();Check(service.State==MeterState.Missing,"missing executable");service.Network(false);await service.Refresh(true);Check(service.State==MeterState.Offline&&resolverCalls==1,"offline stops querying");service.Sleep();service.Network(true);await Task.Delay(20);Check(resolverCalls==1,"sleep suspends reads");service.Wake();await Task.Delay(100);Check(resolverCalls==2,"wake refreshes");
 foreach(var mode in new[]{"network","sleep","reconnect"}){
  var started=new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
  var release=new TaskCompletionSource<string?>(TaskCreationOptions.RunContinuationsAsynchronously);
  var replacement=new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
  int calls=0;
  await using var serial=new MeterService(_=>{if(Interlocked.Increment(ref calls)==1){started.SetResult();return release.Task;}replacement.TrySetResult();return Task.FromResult<string?>(null);});
  var old=serial.Refresh();await started.Task.WaitAsync(TimeSpan.FromSeconds(2));
  if(mode=="network"){serial.Network(false);serial.Network(true);}else if(mode=="sleep"){serial.Sleep();serial.Wake();}else serial.Reconnect();
  await Task.WhenAny(replacement.Task,Task.Delay(100));
  Check(calls==1,mode+" waits for previous resolver");
  release.SetResult(null);await old;
  await replacement.Task.WaitAsync(TimeSpan.FromSeconds(2));
  Check(calls==2,mode+" resumes once");
 }
 var blocked=new TaskCompletionSource<string?>(TaskCreationOptions.RunContinuationsAsynchronously);
 var entered=new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
 var recoveredCall=new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
 int attempts=0;
 await using var hung=new MeterService(_=>{if(Interlocked.Increment(ref attempts)==1){entered.SetResult();return blocked.Task;}recoveredCall.SetResult();return Task.FromResult<string?>(null);});
 var pending=hung.Refresh();await entered.Task.WaitAsync(TimeSpan.FromSeconds(2));hung.Reconnect();
 await Task.WhenAny(recoveredCall.Task,Task.Delay(7000));
 Check(recoveredCall.Task.IsCompleted&&pending.IsCompleted,"abandon stuck lookup before recovery");
 blocked.SetResult(null);await pending;
 var late=new TaskCompletionSource<string?>(TaskCreationOptions.RunContinuationsAsynchronously);
 var resolving=new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
 var exiting=new MeterService(_=>{resolving.SetResult();return late.Task;});
 var lateRead=exiting.Refresh();await resolving.Task.WaitAsync(TimeSpan.FromSeconds(2));exiting.Network(false);
 var shutdown=exiting.DisposeAsync().AsTask();
 await Task.WhenAny(shutdown,Task.Delay(4000));
 Check(shutdown.IsCompletedSuccessfully,"shutdown bounded even for noncooperative resolver");
 late.SetResult(null);await lateRead;
 Check(exiting.State==MeterState.Offline&&exiting.Snapshot is null,"cancelled result ignored after shutdown");

 // --- Antigravity shared fixtures & parser ---
 using(var agyFixtures=JsonDocument.Parse(File.ReadAllText(Path.Combine(AppContext.BaseDirectory,"antigravity-quota-cases.json")))){
  foreach(var f in agyFixtures.RootElement.EnumerateArray()){
   var name=f.Get("name").Str()??"unnamed";
   var expectedState=f.Get("state").Str()!;
   var expectedCount=(int)(f.Get("windowCount").Num()??0);
   MeterState actualState;int actualCount=0;double? actualTightest=null;
   try{
    var parsed=AntigravityQuotaParser.Parse(f.Get("response"),now);
    actualState=parsed.State;actualCount=parsed.Windows.Count;actualTightest=parsed.Tightest?.Remaining;
    if(name=="missing-reset-time")Check(parsed.Windows.All(w=>w.ResetsAt is null),"agy missing reset_time stays null");
    if(name=="unknown-group-window-and-extra-fields")Check(parsed.Windows[0].Minutes is null&&parsed.Windows[0].Period=="额度周期未提供","agy unknown window tolerated");
    if(f.Get("incomplete").ValueKind is JsonValueKind.True or JsonValueKind.False)Check(parsed.Incomplete==(f.Get("incomplete").ValueKind==JsonValueKind.True),"agy fixture incomplete "+name);
   }catch(ReaderException ex){actualState=ex.State;}
   Check(actualState.ToString().Equals(expectedState,StringComparison.OrdinalIgnoreCase),"agy fixture state "+name);
   Check(actualCount==expectedCount,"agy fixture count "+name);
   if(f.Get("tightestRemaining").Num() is {} expectedRem)Check(actualTightest is {} got && Math.Abs(got-expectedRem)<0.0001,"agy fixture tightest "+name);
  }
 }
 Check(AntigravityVersion.Parse("1.5.22") is {} vMin && AntigravityVersion.IsSupported(vMin),"agy min version 1.5.22 supported");
 Check(AntigravityVersion.Parse("1.5.21") is {} vOld && !AntigravityVersion.IsSupported(vOld),"agy old version 1.5.21 rejected");
 Check(AntigravityVersion.Parse("agy version 1.6.4") is {} vCur && AntigravityVersion.IsSupported(vCur),"agy version string parsed");
 Check(AntigravityVersion.Parse("unknown") is null,"agy invalid version returns null");

 // Antigravity locator: custom (.exe only, Chinese & spaces), PATH, %LOCALAPPDATA%\agy\bin
 var agyRoot=Path.Combine(temp,"反重力 目录");Directory.CreateDirectory(agyRoot);
 var agyCustomExe=Path.Combine(agyRoot,"agy.exe");File.WriteAllText(agyCustomExe,"stub");
 var agyCustomCmd=Path.Combine(agyRoot,"agy.cmd");File.WriteAllText(agyCustomCmd,"stub");
 var agyPathDir=Path.Combine(temp,"path dir");Directory.CreateDirectory(agyPathDir);
 var agyPathExe=Path.Combine(agyPathDir,"agy.exe");File.WriteAllText(agyPathExe,"stub");
 var agyLocalDir=Path.Combine(temp,"local app","agy","bin");Directory.CreateDirectory(agyLocalDir);
 var agyLocalExe=Path.Combine(agyLocalDir,"agy.exe");File.WriteAllText(agyLocalExe,"stub");
 Check(AntigravityLocator.Find(agyCustomExe,agyPathDir,Path.Combine(temp,"local app"))==Path.GetFullPath(agyCustomExe),"agy locator custom Chinese/space exe");
 Check(AntigravityLocator.Find(agyCustomCmd,"","")==null,"agy locator rejects non-exe on Windows");
 // Rework #1: prefer %LOCALAPPDATA%\agy\bin over PATH; skip relative & UNC entries in PATH
 Check(AntigravityLocator.Find(null,agyPathDir,Path.Combine(temp,"local app"))==Path.GetFullPath(agyLocalExe),"agy locator prefers localappdata over PATH");
 Check(AntigravityLocator.Find(null,agyPathDir,"")==Path.GetFullPath(agyPathExe),"agy locator falls back to PATH");
 var relDirName="rel_agy_"+Guid.NewGuid().ToString("N")[..6];
 var relDirFull=Path.Combine(Environment.CurrentDirectory,relDirName);
 // Test relative PATH entry using temp working directory without touching repo
 var oldCwd=Environment.CurrentDirectory;
 try{
  var relBase=Path.Combine(temp,"relbase");var relSub=Path.Combine(relBase,"sub");Directory.CreateDirectory(relSub);File.WriteAllText(Path.Combine(relSub,"agy.exe"),"stub");
  Environment.CurrentDirectory=relBase;
  Check(AntigravityLocator.Find(null,"sub","") is null,"agy locator skips relative PATH entry");
  Check(AntigravityLocator.Find(null,@"\\nonexistent-server\share;sub","") is null,"agy locator skips UNC PATH entry");
  Check(AntigravityLocator.Find(null,agyPathDir,"",isNetworkDrive:_=>true) is null,"agy locator skips mapped network drive in PATH");
 }finally{Environment.CurrentDirectory=oldCwd;}

 // Antigravity subprocess client: ok, bad JSON, non-zero exit, login error, old version (usage never run), version cache, timeout, cancel, oversize >512KB, process tree cleanup
 var agyMock=Path.Combine(temp,"mock_agy.py");
 File.WriteAllText(agyMock,"""
import sys,os,json,time,subprocess
mode=sys.argv[1]
marker=sys.argv[2]
args=sys.argv[3:]
def ready(pid=None):
    with open(marker+'.tmp','w',encoding='utf-8') as f: f.write(str(pid or os.getpid()))
    os.replace(marker+'.tmp',marker+'.ready')
if '--version' in args:
    with open(marker+'.ver','a',encoding='utf-8') as f: f.write('v\n')
    if mode=='oldver': print('1.5.21'); sys.exit(0)
    if mode=='badver': print('nope'); sys.exit(0)
    if mode=='vertimeout': ready(); time.sleep(90); sys.exit(0)
    print('1.6.4'); sys.exit(0)
with open(marker+'.usage','a',encoding='utf-8') as f: f.write(os.environ.get('AGY_CLI_DISABLE_AUTO_UPDATE','')+'|'+(sys.stdin.read() if not sys.stdin.closed else '')+'\n')
if mode=='ok':
    print(json.dumps({'status':'SUCCESS','command':{'data':{'groups':[{'name':'Gemini Models','buckets':[{'id':'gemini-5h','window':'5h','remaining_fraction':0.75}]}]}}}))
    sys.exit(0)
if mode=='badjson':
    print('{not json')
    sys.exit(0)
if mode=='exit1':
    sys.stderr.write('unexpected crash')
    sys.exit(1)
if mode=='login':
    sys.stderr.write('Error: authentication required')
    sys.exit(1)
if mode=='oversize':
    sys.stdout.write('x'*(600*1024))
    sys.stdout.flush()
    sys.exit(0)
if mode=='timeout':
    ready()
    time.sleep(90)
    sys.exit(0)
if mode=='tree':
    child=subprocess.Popen([sys.executable,'-c','import time; time.sleep(90)'])
    ready(child.pid)
    time.sleep(90)
    sys.exit(0)
""");
 // Starting python takes a second or more on a busy computer. Runs that should finish get a wide limit; runs that should be
 // stopped first report that they are ready. None of them share state, so they run side by side.
 var wide=TimeSpan.FromSeconds(60);var shortLimit=TimeSpan.FromSeconds(12);
 // Opens the process the mock reported, while it is still running. Null when it never became ready.
 async Task<Process?> Ready(string marker,Task run){
  while(!run.IsCompleted){if(File.Exists(marker+".ready")){try{return Process.GetProcessById(int.Parse(File.ReadAllText(marker+".ready")));}catch(ArgumentException){return null;}}await Task.Delay(20);}
  return null;
 }
 // The mock sleeps far longer than this wait, so an exit here can only come from the clean-up.
 async Task<bool> Gone(Process? process){
  if(process is null)return false;
  using(process)try{await process.WaitForExitAsync().WaitAsync(TimeSpan.FromSeconds(10));return true;}catch(TimeoutException){return false;}
 }
 async Task RpcOk(){var result=await new RpcClient().FetchAsync(python,timeout:wide,prefixArguments:[mock,"ok",Path.Combine(temp,"r_ok")]);Check(result.Tightest?.Remaining==90,"real RPC handshake and read");}
 async Task RpcError(string mode){
  var marker=Path.Combine(temp,"r_"+mode);
  try{await new RpcClient().FetchAsync(python,timeout:wide,prefixArguments:[mock,mode,marker]);Check(false,"RPC "+mode);}
  catch(ReaderException e){Check(e.State==(mode=="login"?MeterState.Login:MeterState.Unavailable)&&File.Exists(marker+".ready"),"RPC error "+mode);}
 }
 async Task RpcTimeout(){
  var marker=Path.Combine(temp,"r_timeout");var run=new RpcClient().FetchAsync(python,timeout:shortLimit,prefixArguments:[mock,"timeout",marker]);var process=await Ready(marker,run);
  Check(process is not null,"RPC timeout reached a waiting process");
  try{await run;Check(false,"RPC timeout");}catch(ReaderException e){Check(e.State==MeterState.Unavailable,"RPC error timeout");}
  Check(await Gone(process),"RPC timeout stops the process");
 }
 async Task RpcCancel(){
  var marker=Path.Combine(temp,"r_cancel");using var cancel=new CancellationTokenSource();var run=new RpcClient().FetchAsync(python,cancel.Token,wide,[mock,"timeout",marker]);var process=await Ready(marker,run);cancel.Cancel();
  try{await run;Check(false,"cancel");}catch(OperationCanceledException){Check(process is not null,"RPC cancellation");}
  Check(await Gone(process),"RPC cancellation stops the process");
 }
 async Task AgyOk(){
  var agyClient=new AntigravityClient();var mOk=Path.Combine(temp,"m_ok");
  var agySnap=await agyClient.FetchAsync(python,versionTimeout:wide,usageTimeout:wide,prefixArguments:[agyMock,"ok",mOk]);
  Check(agySnap.Tightest?.Remaining==75&&File.Exists(mOk+".usage")&&File.ReadAllText(mOk+".usage").StartsWith("true|"),"agy client ok + auto-update disabled + stdin closed");
  var agySnap2=await agyClient.FetchAsync(python,versionTimeout:wide,usageTimeout:wide,prefixArguments:[agyMock,"ok",mOk]);
  Check(agySnap2.Tightest?.Remaining==75&&File.ReadAllLines(mOk+".ver").Length==1,"agy version cached for unchanged executable");
 }
 // Fresh client instances for mode variations so cache key on python.exe does not reuse cached version across modes
 async Task AgyError(string mode,MeterState expected){
  var c=new AntigravityClient();var mk=Path.Combine(temp,"m_"+mode);
  try{await c.FetchAsync(python,versionTimeout:wide,usageTimeout:wide,prefixArguments:[agyMock,mode,mk]);Check(false,"agy client "+mode);}
  // The marker proves the answer came from the mock's reply and not from running out of time earlier.
  catch(ReaderException ex){Check(ex.State==expected&&File.Exists(mk+(mode is "oldver" or "badver"?".ver":".usage")),"agy client error "+mode);}
  if(mode=="oldver")Check(!File.Exists(mk+".usage"),"agy old version never invokes usage");
 }
 // "tree" reports its child process instead of itself, so this also proves the whole tree is stopped.
 async Task AgyTimeout(string mode){
  var c=new AntigravityClient();var mk=Path.Combine(temp,"m_"+mode);var run=c.FetchAsync(python,versionTimeout:mode=="vertimeout"?shortLimit:wide,usageTimeout:mode=="vertimeout"?wide:shortLimit,prefixArguments:[agyMock,mode,mk]);var process=await Ready(mk,run);
  Check(process is not null,mode=="tree"?"agy tree test spawned child":"agy "+mode+" reached a waiting process");
  try{await run;Check(false,"agy client "+mode);}
  catch(ReaderException ex){Check(ex.State==MeterState.Unavailable,mode=="tree"?"agy tree timeout state":"agy client error "+mode);}
  Check(await Gone(process),mode=="tree"?"agy process tree cleaned up child process":"agy "+mode+" stops the process");
 }
 async Task AgyCancel(){
  var c=new AntigravityClient();var mk=Path.Combine(temp,"m_cancel");using var cts=new CancellationTokenSource();
  var run=c.FetchAsync(python,cts.Token,wide,wide,[agyMock,"timeout",mk]);var process=await Ready(mk,run);cts.Cancel();
  try{await run;Check(false,"agy cancel");}catch(OperationCanceledException){Check(process is not null,"agy cancellation");}
  Check(await Gone(process),"agy cancellation stops the process");
 }
 // Rework #9: already-cancelled token must never spawn process
 async Task AgyPreCancel(){
  var c=new AntigravityClient();var mk=Path.Combine(temp,"m_precancel");
  using var cts=new CancellationTokenSource();cts.Cancel();
  try{await c.FetchAsync(python,cts.Token,prefixArguments:[agyMock,"ok",mk]);Check(false,"agy pre-cancel throws");}
  catch(OperationCanceledException){Check(!File.Exists(mk+".ver")&&!File.Exists(mk+".usage"),"agy pre-cancel never spawns process");}
  try{await c.FetchAsync(Path.Combine(temp,"never-exists.exe"),cts.Token,prefixArguments:["dummy"]);Check(false,"agy pre-cancel before missing start");}
  catch(OperationCanceledException){Check(true,"agy pre-cancel checks token before process.Start");}
 }
 // The timed ones go first and alone, so the others cannot slow their start; then the rest, which have wide limits.
 var timed=Task.WhenAll(RpcTimeout(),AgyTimeout("timeout"),AgyTimeout("tree"),AgyTimeout("vertimeout"));
 await Task.Delay(3000);
 await Task.WhenAll(timed,ClaudeChecks.Run(temp,python,Check),RpcOk(),RpcError("login"),RpcError("exit"),RpcCancel(),AgyOk(),AgyCancel(),AgyPreCancel(),
  AgyError("oldver",MeterState.UpdateRequired),AgyError("badver",MeterState.Unavailable),AgyError("badjson",MeterState.Unavailable),AgyError("exit1",MeterState.Unavailable),AgyError("login",MeterState.Login),AgyError("oversize",MeterState.Unavailable));

 // Rework #2: incomplete Antigravity snapshot (out-of-range/missing bucket not clamped to 100%, green becomes neutral, no backoff, excluded from tray)
 {
  var partialGreen=AntigravityQuotaParser.Parse(J("{\"status\":\"SUCCESS\",\"command\":{\"data\":{\"groups\":[{\"name\":\"Gemini Models\",\"buckets\":[{\"id\":\"ok\",\"window\":\"5h\",\"remaining_fraction\":0.8},{\"id\":\"bad\",\"window\":\"weekly\",\"remaining_fraction\":1.4}]}]}}}"),now);
  Check(partialGreen.Windows.Count==1&&partialGreen.Incomplete&&partialGreen.State==MeterState.Incomplete&&partialGreen.State.Title(QuotaToolId.Antigravity)=="额度资料不全","agy incomplete green becomes neutral not green");
  var partialYellow=AntigravityQuotaParser.Parse(J("{\"status\":\"SUCCESS\",\"command\":{\"data\":{\"groups\":[{\"name\":\"Gemini Models\",\"buckets\":[{\"id\":\"ok\",\"window\":\"5h\",\"remaining_fraction\":0.5},{\"id\":\"bad\",\"window\":\"weekly\",\"remaining_fraction\":1.4}]}]}}}"),now);
  Check(partialYellow.Windows.Count==1&&partialYellow.Incomplete&&partialYellow.State==MeterState.Yellow,"agy incomplete yellow stays yellow");
  await using var agyIncSvc=new AntigravityService(_=>Task.FromResult<string?>("fake-agy.exe"),(_,_)=>Task.FromResult(partialGreen),enabled:true);
  await agyIncSvc.Refresh();
  Check(agyIncSvc.State==MeterState.Incomplete&&agyIncSvc.ConsecutiveFailures==0,"agy incomplete does not trigger backoff");
  Check(QuotaSummary.SelectTrayTool([agyIncSvc.Status]) is null&&QuotaSummary.TrayState([agyIncSvc.Status])==MeterState.Unavailable,"agy incomplete excluded from tray color");
 }
 // Antigravity service: backoff 5 -> 10 -> 20 -> 30 -> recovery, manual bypass, disabled never starts, independence from Codex
 {
  var clockNow=new DateTimeOffset(2026,12,26,10,0,0,TimeSpan.Zero);
  int fetchCalls=0;bool shouldFail=true;
  await using var agySvc=new AntigravityService(
   resolver:_=>Task.FromResult<string?>("fake-agy.exe"),
   fetcher:(_,_) => {
    fetchCalls++;
    if(shouldFail)throw new ReaderException(MeterState.Unavailable);
    return Task.FromResult(new Snapshot([new("gemini-5h","Gemini Models","Gemini Models",80,300,clockNow.AddHours(3))],clockNow,false,null));
   },
   enabled:true,
   clock:()=>clockNow);
  await agySvc.Refresh();Check(fetchCalls==1&&agySvc.ConsecutiveFailures==1,"agy fail 1 sets backoff 10m");
  clockNow=clockNow.AddMinutes(2);await agySvc.Refresh(opened:true);Check(fetchCalls==1,"agy panel open respects backoff during failures");
  clockNow=clockNow.AddMinutes(7);await agySvc.Refresh();Check(fetchCalls==1,"agy backoff blocks at 9m");
  clockNow=clockNow.AddMinutes(1);await agySvc.Refresh();Check(fetchCalls==2&&agySvc.ConsecutiveFailures==2,"agy fail 2 runs at 10m -> backoff 20m");
  clockNow=clockNow.AddMinutes(19);await agySvc.Refresh();Check(fetchCalls==2,"agy backoff blocks at 19m");
  clockNow=clockNow.AddMinutes(1);await agySvc.Refresh();Check(fetchCalls==3&&agySvc.ConsecutiveFailures==3,"agy fail 3 runs at 20m -> backoff 30m");
  clockNow=clockNow.AddMinutes(29);await agySvc.Refresh();Check(fetchCalls==3,"agy backoff blocks at 29m");
  clockNow=clockNow.AddMinutes(1);await agySvc.Refresh();Check(fetchCalls==4&&agySvc.ConsecutiveFailures==4,"agy fail 4 runs at 30m");
  // Manual refresh bypasses backoff (after 15s throttle)
  clockNow=clockNow.AddSeconds(10);await agySvc.Refresh(manual:true);Check(fetchCalls==4,"agy manual still throttled under 15s");
  shouldFail=false;
  clockNow=clockNow.AddSeconds(6);await agySvc.Refresh(manual:true);Check(fetchCalls==5&&agySvc.ConsecutiveFailures==0&&agySvc.State==MeterState.Green,"agy manual bypasses backoff and success resets backoff");
  clockNow=clockNow.AddMinutes(5);await agySvc.Refresh();Check(fetchCalls==6,"agy recovered to 5m interval");
  clockNow=clockNow.AddMinutes(2);await agySvc.Refresh(opened:true);Check(fetchCalls==7,"agy panel open refreshes after 1m when healthy");
  // Disabled service never runs agy
  agySvc.SetEnabled(false);
  clockNow=clockNow.AddMinutes(10);await agySvc.Refresh(manual:true);
  Check(fetchCalls==7&&agySvc.State==MeterState.Disabled,"agy disabled never starts agy");
  // Preview/demo service never runs agy
  await using var agyDemo=new AntigravityService(new Snapshot([new("g","G","G",90,300,null)],clockNow,false,null));
  await agyDemo.Refresh(manual:true);
  Check(agyDemo.State==MeterState.Green,"agy preview never launches process");
 }

 // Independence: Codex hanging does not block Antigravity, and Antigravity failing does not affect Codex
 {
  var codexHang=new TaskCompletionSource<string?>(TaskCreationOptions.RunContinuationsAsynchronously);
  var codexEntered=new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
  await using var codexSvc=new MeterService(_=>{codexEntered.TrySetResult();return codexHang.Task;});
  await using var agyInd=new AntigravityService(
   resolver:_=>Task.FromResult<string?>("fake-agy.exe"),
   fetcher:(_,_) => Task.FromResult(new Snapshot([new("g","G","G",70,300,null)],now,false,null)),
   enabled:true);
  var codexTask=codexSvc.Refresh();await codexEntered.Task.WaitAsync(TimeSpan.FromSeconds(2));
  await agyInd.Refresh();
  Check(agyInd.State==MeterState.Green&&codexSvc.Busy,"antigravity succeeds while codex is hung");
  codexHang.SetResult(null);await codexTask;
 }

 // Tray selection & old settings compatibility
 {
  var snap80=new Snapshot([new("c","codex","Codex",80,300,null)],now,false,null);
  var snap40=new Snapshot([new("a","agy","AGY",40,300,null)],now,false,null);
  var snap10=new Snapshot([new("d","agy","AGY",10,300,null)],now,false,null);
  var tCodex=new QuotaToolStatus(QuotaToolId.Codex,"Codex",true,false,MeterState.Green,snap80,"额度充足","");
  var tAgy=new QuotaToolStatus(QuotaToolId.Antigravity,"Antigravity",true,false,MeterState.Yellow,snap40,"留意用量","");
  var tDisabled=new QuotaToolStatus(QuotaToolId.Antigravity,"Antigravity",false,false,MeterState.Red,snap10,"已关闭","");
  var tOffline=new QuotaToolStatus(QuotaToolId.Codex,"Codex",true,false,MeterState.Offline,snap80,"当前没有网络","");
  Check(QuotaSummary.SelectTrayTool([tCodex,tAgy])?.Id==QuotaToolId.Antigravity&&QuotaSummary.TrayState([tCodex,tAgy])==MeterState.Yellow,"tray picks lowest enabled valid tool");
  {
   QuotaToolStatus Same(QuotaToolId id)=>tCodex with{Id=id};var three=new[]{Same(QuotaToolId.Claude),Same(QuotaToolId.Antigravity),Same(QuotaToolId.Codex)};
   Check(QuotaSummary.SelectTrayTool(three)?.Id==QuotaToolId.Codex&&QuotaSummary.SelectTrayTool(three.Reverse())?.Id==QuotaToolId.Codex&&QuotaSummary.SelectTrayTool(three[..2])?.Id==QuotaToolId.Claude&&QuotaSummary.SelectTrayTool([three[1],three[0]])?.Id==QuotaToolId.Claude,"equal tools: tray choice does not depend on the order shown");
  }
  Check(QuotaSummary.SelectTrayTool([tCodex,tDisabled])?.Id==QuotaToolId.Codex,"tray ignores disabled tool");
  Check(QuotaSummary.SelectTrayTool([tOffline,tDisabled]) is null&&QuotaSummary.TrayState([tOffline,tDisabled])==MeterState.Unavailable,"tray uses grey when no valid enabled tool");
  var oldJson="{\"Theme\":\"dark\",\"FontSize\":\"large\",\"ShowPercentage\":true}";
  var loaded=JsonSerializer.Deserialize<Preferences>(oldJson)!;loaded.Normalize();
  Check(loaded.Theme=="dark"&&loaded.AntigravityEnabled is null&&loaded.AntigravityPath is null,"old settings.json loads with defaults");
 }

 // --- Network Purity: shared fixtures, IP validation, masking, grading, DPAPI store, service ---
 // purity-cases.json is shared with the Mac tests, whose "windowsScore" is still the rule up to 0.9.8. The scores of
 // the same answers under the 0.9.9 rule are in purity-score-cases.json.
 using(var purityScores=JsonDocument.Parse(File.ReadAllText(Path.Combine(AppContext.BaseDirectory,"purity-score-cases.json"))))
 using(var purityFixtures=JsonDocument.Parse(File.ReadAllText(Path.Combine(AppContext.BaseDirectory,"purity-cases.json")))){
  foreach(var f in purityFixtures.RootElement.EnumerateArray()){
   var name=f.Get("name").Str()??"unnamed";
   var ip=f.Get("ip").Str()!;
   var httpStatus=(HttpStatusCode)(int)(f.Get("httpStatus").Num()??200);
   var body=f.Get("response").GetRawText();
   var expectedState=f.Get("serviceState").Str()!;
   var (st,res)=PurityParser.ParseProxyCheck(ip,httpStatus,body,now,hasKey:f.Get("hasKey").ValueKind==JsonValueKind.True);
   Check(st.ToString().Equals(expectedState,StringComparison.OrdinalIgnoreCase),"purity fixture state "+name);
   if(f.TryGetProperty("windowsScore",out _))
    Check(purityScores.RootElement.GetProperty("responseScores").TryGetProperty(name,out var expected)&&res is not null&&res.Score==(int?)expected.Num(),"purity fixture Windows score "+name);
   if(name=="missing-flag-is-unknown")Check(res is not null&&res.Tor is null,"purity missing flag stays null");
  }
 }
 PurityResult MakePurity(bool vpn=false)=>new("198.51.100.1",now,NetworkType:"Residential",Proxy:false,Vpn:vpn,Tor:false,Hosting:false,Compromised:false);
 PurityScoreChecks.Run(Check);
 await PurityChecks.Run(Check);
 await PanelRuleChecks.Run(temp,Check);
 await PurityComparisonChecks.Run(Check);
 // IPv4 public validator & masking
 Check(IpAddressValidator.TryParsePublicIPv4("93.184.216.34",out var normIp)&&normIp=="93.184.216.34","public ipv4 accepted");
 foreach(var badIp in new[]{"10.0.0.1","127.0.0.1","172.16.0.1","172.31.255.254","192.168.1.1","169.254.1.1","100.64.0.1","192.0.2.1","198.51.100.10","203.0.113.1","0.0.0.0","224.0.0.1","240.0.0.1","255.255.255.255","::1","2001:db8::1","93.184.216","01.2.3.4","not-ip",""})
  Check(!IpAddressValidator.TryParsePublic(badIp,out _),"reject non-public/invalid ip "+badIp);
 Check(IpAddressValidator.MaskIPv4("198.51.100.42")=="198.51.*.*","mask ipv4 first two octets");
 Check(IpAddressValidator.MaskIPv4("invalid")=="*.*.*.*","mask invalid ip");

 // DPAPI secret store in temp dir
 {
  var keyPath=Path.Combine(temp,"dpapi","proxycheck.key.dat");
  var store=new DpapiPurityKeyStore(keyPath);
  Check(!store.HasKey&&store.KeyState==PurityKeyState.Missing&&store.Load() is null,"dpapi store initially empty");
  var sampleKey="test-secret-key-99999";
  store.Save(sampleKey);
  Check(store.HasKey&&store.KeyState==PurityKeyState.Ready&&File.Exists(keyPath),"dpapi store saves encrypted file");
  Check(!Encoding.UTF8.GetString(File.ReadAllBytes(keyPath)).Contains(sampleKey),"dpapi file does not contain plaintext key");
  Check(store.Load()==sampleKey,"dpapi store decrypts saved key");
  File.WriteAllBytes(keyPath,[1,2,3,4,5]);
  Check(store.KeyState==PurityKeyState.Unreadable&&store.Load() is null,"dpapi corrupt file reports Unreadable");
  // Rework #3: unreadable key blocks purity check instead of silently running keyless
  int unreadableCalls=0;
  using(var uSvc=new PurityService((_,_,_)=>{unreadableCalls++;return Task.FromResult<(PurityState,PurityResult?)>((PurityState.Ready,MakePurity()));},store)) {
   await uSvc.CheckAsync();
   Check(unreadableCalls==0&&uSvc.State==PurityState.KeyUnreadable&&uSvc.StatusTitle=="密钥读不出来","purity blocks check when key file is unreadable");
  }
  // Rework #3: Clear deletes both key file and leftover .tmp, and throws if deletion fails
  var tmpKeyPath=keyPath+".tmp";File.WriteAllText(tmpKeyPath,"stale-tmp");
  store.Clear();
  Check(!store.HasKey&&store.KeyState==PurityKeyState.Missing&&!File.Exists(keyPath)&&!File.Exists(tmpKeyPath)&&store.Load() is null,"dpapi clear removes key file and .tmp");
  if(OperatingSystem.IsWindows()){
   File.WriteAllBytes(keyPath,[1,2,3]);
   bool clearThrew=false;
   using(File.Open(keyPath,FileMode.Open,FileAccess.ReadWrite,FileShare.None)){
    try{store.Clear();}catch{clearThrew=true;}
   }
   Check(clearThrew,"dpapi clear throws when key file is locked");
   store.Clear();
  }
  // Only a clear "not found" means there is no key; anything else in its place must be reported, not hidden.
  Directory.CreateDirectory(keyPath);
  bool blockedClearThrew=false;
  Check(store.KeyState==PurityKeyState.Unreadable,"dpapi path that cannot be read is not reported as missing");
  try{store.Clear();}catch{blockedClearThrew=true;}
  Check(blockedClearThrew,"dpapi clear reports a path it cannot delete");
  Directory.Delete(keyPath);
  var absent=new DpapiPurityKeyStore(Path.Combine(temp,"no such folder","key.dat"));bool absentThrew=false;
  try{absent.Clear();}catch{absentThrew=true;}
  Check(absent.KeyState==PurityKeyState.Missing&&!absentThrew,"dpapi missing folder counts as no key");
 }

 // A failed save or clear keeps the old error and wait; only a successful one resets them.
 if(OperatingSystem.IsWindows()){
  var at=new DateTimeOffset(2026,12,26,12,0,0,TimeSpan.Zero);var keyPath=Path.Combine(temp,"dpapi3","key.dat");
  var store=new DpapiPurityKeyStore(keyPath);store.Save("simulated-old-key");
  foreach(var action in new[]{"save","clear"}){
   var hold=new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);var started=new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);int calls=0;var token=CancellationToken.None;
   using var svc=new PurityService(async(_,ct,_)=>{if(Interlocked.Increment(ref calls)==1)return (PurityState.InvalidKey,null);token=ct;started.TrySetResult();await hold.Task;return (PurityState.Ready,MakePurity());},store,()=>at);
   void Change(){if(action=="save")svc.SaveKey("simulated-new-key");else svc.ClearKey();}
   bool FailsLocked(){using(File.Open(keyPath,FileMode.Open,FileAccess.ReadWrite,FileShare.None))try{Change();return false;}catch{return true;}}
   await svc.CheckAsync();at=at.AddSeconds(5);
   Check(FailsLocked()&&svc.State==PurityState.InvalidKey&&svc.RetryAfter==TimeSpan.FromSeconds(10),"purity failed "+action+" keeps invalid key state and wait");
   at=at.AddSeconds(20);var inFlight=svc.CheckAsync();await started.Task.WaitAsync(TimeSpan.FromSeconds(10));at=at.AddSeconds(3);
   Check(FailsLocked()&&token.IsCancellationRequested&&!svc.Busy&&svc.State==PurityState.InvalidKey&&svc.RetryAfter==TimeSpan.FromSeconds(12),"purity failed "+action+" cancels the running check, keeps error and wait");
   hold.SetResult();await inFlight;
   Check(svc.State==PurityState.InvalidKey&&svc.Result is null,"purity cancelled check never writes back after failed "+action);
   Change();Check(svc.State==PurityState.Idle&&svc.RetryAfter==TimeSpan.Zero,"purity successful "+action+" resets error and wait");
  }
 }

 // Every request must open its own connection, otherwise a VPN switch keeps testing the old route.
 {
  var listener=new System.Net.Sockets.TcpListener(IPAddress.Loopback,0);listener.Start();
  var port=((IPEndPoint)listener.LocalEndpoint).Port;int accepted=0;using var stop=new CancellationTokenSource();
  var server=Task.Run(async()=>{try{while(true){var peer=await listener.AcceptTcpClientAsync(stop.Token);Interlocked.Increment(ref accepted);_=Task.Run(async()=>{using(peer){
   var stream=peer.GetStream();var buf=new byte[4096];var pendingText="";int n;
   while((n=await stream.ReadAsync(buf))>0){pendingText+=Encoding.ASCII.GetString(buf,0,n);while(pendingText.Contains("\r\n\r\n")){pendingText=pendingText[(pendingText.IndexOf("\r\n\r\n")+4)..];await stream.WriteAsync("HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: keep-alive\r\n\r\nok"u8.ToArray());}}
  }});}}catch(OperationCanceledException){}});
  var handler=(SocketsHttpHandler)PurityClient.CreateDefaultHandler();
  Check(handler.UseProxy&&handler.Proxy is null&&!handler.AllowAutoRedirect&&!handler.UseCookies&&handler.PooledConnectionLifetime==TimeSpan.Zero,"purity system proxy, no redirects, cookies or reuse");
  handler.UseProxy=false;
  using(var direct=new HttpClient(handler))for(int i=0;i<3;i++)Check(await direct.GetStringAsync($"http://127.0.0.1:{port}/")=="ok","purity loopback request");
  Check(accepted==3,"purity opens a new connection for every request");
  stop.Cancel();listener.Stop();await server;
 }

 // Rework #6: NetworkChanged marks existing result as previous, cancels in-flight check, never auto-rechecks
 {
  var at=new DateTimeOffset(2026,12,26,12,0,0,TimeSpan.Zero);
  var stepStart=new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
  var stepRel=new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
  int calls=0;
  using var svc=new PurityService(async (_,ct,_)=>{
   int n=Interlocked.Increment(ref calls);
   if(n==1)return (PurityState.Ready,MakePurity());
   stepStart.TrySetResult();
   await stepRel.Task.WaitAsync(ct);
   return (PurityState.Ready,MakePurity(true));
  },new MemoryPurityKeyStore(),()=>at);
  await svc.CheckAsync();
  Check(svc.State==PurityState.Ready&&!svc.ResultIsPrevious,"purity initial result current");
  svc.NetworkChanged();
  Check(svc.State==PurityState.Ready&&svc.ResultIsPrevious&&calls==1,"purity NetworkChanged marks previous without auto-recheck");
  at=at.AddSeconds(20);
  var runningCheck=svc.CheckAsync();
  await stepStart.Task.WaitAsync(TimeSpan.FromSeconds(2));
  svc.NetworkChanged();
  stepRel.TrySetResult();
  await runningCheck;
  Check(!svc.Busy&&svc.ResultIsPrevious&&svc.Result?.Score==96&&calls==2,"purity NetworkChanged cancels in-flight check and discards its result");
 }
 // Rework #8: Preferences.SaveTo on read-only file throws cleanly without leaving .tmp
 if(OperatingSystem.IsWindows()){
  var roPath=Path.Combine(temp,"ro","settings.json");Directory.CreateDirectory(Path.GetDirectoryName(roPath)!);
  File.WriteAllText(roPath,"{}");File.SetAttributes(roPath,FileAttributes.ReadOnly);
  bool threw=false;
  try{new Preferences().SaveTo(roPath);}catch{threw=true;}
  finally{File.SetAttributes(roPath,FileAttributes.Normal);}
  Check(threw&&!File.Exists(roPath+".tmp"),"read-only settings.json fails without leaving .tmp");
 }
 // Kept results are marked as previous, and the 15 s wait is reported.
 {
  var at=new DateTimeOffset(2026,12,26,12,0,0,TimeSpan.Zero);var next=(PurityState.Ready,(PurityResult?)MakePurity());
  using var svc=new PurityService((_,_,_)=>Task.FromResult(next),new MemoryPurityKeyStore(),()=>at);
  Check(svc.RetryAfter==TimeSpan.Zero&&!svc.ResultIsPrevious,"purity ready to check at start");
  await svc.CheckAsync();Check(svc.State==PurityState.Ready&&!svc.ResultIsPrevious&&svc.RetryAfter==TimeSpan.FromSeconds(15),"purity new result is current");
  at=at.AddSeconds(6);Check(svc.RetryAfter==TimeSpan.FromSeconds(9),"purity remaining wait");
  at=at.AddSeconds(9);Check(svc.RetryAfter==TimeSpan.Zero,"purity wait over");
  next=(PurityState.Failed,null);await svc.CheckAsync();Check(svc.State==PurityState.Failed&&svc.Result is not null&&svc.ResultIsPrevious,"purity failure keeps result as previous");
  svc.Network(false);svc.Network(true);Check(svc.Result is not null&&svc.ResultIsPrevious,"purity recovery never relabels old result as current");
  at=at.AddSeconds(20);next=(PurityState.Ready,MakePurity(true));await svc.CheckAsync();Check(!svc.ResultIsPrevious&&svc.Result?.Grade==PurityGrade.C,"purity success clears previous label");
  svc.Network(false);svc.Network(true);Check(svc.ResultIsPrevious,"purity offline marks result as previous");
 }
 Check(PurityParser.ParseProxyCheck("192.0.2.1",HttpStatusCode.Unauthorized,"<html>",now).State==PurityState.Denied,"purity bare 401 without key is not an invalid key");
 // Antigravity grouping and tray wording
 {
  var agySample=new Snapshot([new("a","Gemini Models","Gemini Models",90,10080,null),new("b","Gemini Models","Gemini Models",80,300,null),new("c","Claude and GPT models","Claude and GPT models",46,300,null),new("d","Future Models","Future Models",70,null,null)],now,false,null);
  var arranged=AntigravityGroups.Arrange(agySample);
  Check(arranged.Select(g=>g.Title).SequenceEqual(["Gemini 模型","Claude 与 GPT 模型","Future Models"])&&arranged[0].Windows[0].Minutes==300,"agy groups named and ordered");
  await using var agy=new AntigravityService(agySample);
  var codexOff=new QuotaToolStatus(QuotaToolId.Codex,"Codex",true,false,MeterState.Offline,null,MeterState.Offline.Title(),"");
  Check(QuotaSummary.TrayText([codexOff,agy.Status])=="Codex：当前没有网络\nAntigravity：46.0% 剩余 · Claude 与 GPT 模型 · 5 小时额度","tray text lists both tools");
  agy.SetEnabled(false);Check(QuotaSummary.TrayText([codexOff,agy.Status]).EndsWith("Antigravity：已关闭"),"tray text explains disabled tool");
  agy.SetEnabled(true);Check(agy.State==MeterState.Yellow,"agy demo can be switched back on");
 }
 var toolPrefs=new Preferences{SelectedTool="other"};toolPrefs.Normalize();Check(toolPrefs.SelectedTool=="codex","unknown saved tool falls back to Codex");
 I18nChecks.Run(temp,Check);
 await UpdateChecks.Run(temp,Check);
}finally{Directory.Delete(temp,true);}
Console.WriteLine($"{(failed.Count==0?"PASS":"FAIL")}: {count} checks; {failed.Count} failures");foreach(var f in failed.Take(20))Console.WriteLine("FAIL "+f);return failed.Count==0?0:1;
sealed class FakeHandler(Func<HttpRequestMessage,CancellationToken,Task<HttpResponseMessage>> send):HttpMessageHandler {
 protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request,CancellationToken cancellationToken)=>send(request,cancellationToken);
}
