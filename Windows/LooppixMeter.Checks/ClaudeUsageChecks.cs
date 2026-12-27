using LooppixMeter.Core;
using System.Diagnostics;
using System.Text;
using System.Text.Json;
using static LooppixMeter.Core.ClaudeUsageSummary;

static class ClaudeUsageChecks {
    public static void Run(Action<bool,string> check){
        var temp=Directory.CreateTempSubdirectory("lm-claude-");
        try{RunIn(temp.FullName,check);}finally{temp.Delete(true);}
    }
    static void RunIn(string root,Action<bool,string> check){
        string Folder(params string[] parts)=>Directory.CreateDirectory(Path.Combine([root,..parts])).FullName;
        using var cases=JsonDocument.Parse(File.ReadAllText(Path.Combine(AppContext.BaseDirectory,"claude-usage-cases.json")));
        foreach(var item in cases.RootElement.EnumerateArray()){
            var home=Folder(Guid.NewGuid().ToString("N"));
            int n=0;
            foreach(var file in item.Get("files").EnumerateArray()){
                var path=Path.Combine(Folder(home,"projects","sub"),++n+".jsonl");
                File.WriteAllLines(path,file.EnumerateArray().Select(x=>x.GetRawText()));
            }
            var result=new ClaudeUsageIndex(home).Scan(now:DateTimeOffset.MaxValue);
            var t=item.Get("tokens").EnumerateArray().Select(x=>x.GetInt64()).ToArray();
            check(result.Messages==item.Get("messages").GetInt32()&&result.Skipped==item.Get("skipped").GetInt32()&&
                result.Unreadable==0&&Sum(result.Rows)==new ClaudeTokens(t[0],t[1],t[2],t[3]),"Claude fixture "+item.Get("name").Str());
        }

        var config=Folder("fake home");
        var projects=Folder("fake home","projects");
        var file1=Path.Combine(projects,"log.jsonl");
        var file2=Path.Combine(Folder("fake home","projects","sub"),"copy.JSONL");
        var cache=Path.Combine(root,"index.json");
        var now=new DateTimeOffset(DateTime.Today.AddHours(12));
        var today=DateOnly.FromDateTime(now.LocalDateTime);
        string Line(string id,int days=0,string cwd="/demo/a",int count=2,string content="hidden-body")=>
            JsonSerializer.Serialize(new{
                title="hidden-title",sessionId="hidden-session",type="assistant",timestamp=now.LocalDateTime.AddDays(-days).ToUniversalTime(),
                cwd,requestId="hidden-request",message=new{content=new[]{new{text=content,tool="hidden-tool",usage=new{input_tokens=999}}},
                    id="hidden-"+id,usage=new{input_tokens=count,cache_creation_input_tokens=1,cache_read_input_tokens=3,output_tokens=4}}
            })+"\r\n";
        {
            var home=Folder("growth");
            var log=Path.Combine(Folder(home,"projects"),"sample.jsonl");
            var other=Path.Combine(home,"projects","unchanged.jsonl");
            var path=Path.Combine(home,"cache.json");
            File.WriteAllText(other,Line("stable"));
            File.WriteAllText(log,Line("A",count:10));
            var reader=new ClaudeUsageIndex(home,path);
            var first=reader.Scan(now:now);
            check(ReferenceEquals(first.Rows,reader.Scan(now:now).Rows),"Claude reuse unchanged rows");
            var laterDay=reader.Scan(now:now.AddDays(1));
            check(!ReferenceEquals(first.Rows,laterDay.Rows),"Claude invalidate across dates");
            TimeZoneInfo.ClearCachedData();
            check(!ReferenceEquals(laterDay.Rows,reader.Scan(now:now.AddDays(1)).Rows),"Claude invalidate after local zone reload");
            var before=File.ReadAllText(path);
            var replacement=Line("B",count:20)+Line("C",count:30);
            File.WriteAllText(log,replacement);
            var grown=reader.Scan(now:now);
            check(Sum(grown.Rows).Uncached==52&&grown.BytesRead==new FileInfo(log).Length,"Claude same file rewritten larger rescan only that file");
            File.AppendAllText(log,Line("D"));
            reader.Scan(now:now);
            check(File.ReadAllText(path)==before,"Claude batch rapid cache writes");
            try{reader.Flush(new CancellationToken(true));check(false,"Claude cancel cache write");}
            catch(OperationCanceledException){check(File.ReadAllText(path)==before,"Claude cancelled flush preserves old cache");}
            reader.Flush();
            check(new ClaudeUsageIndex(home,path).Scan(now:now) is {Messages:4,BytesRead:0},"Claude exit flush");
            File.WriteAllText(path,System.Text.RegularExpressions.Regex.Replace(before,",\"Fingerprint\":\"[A-F0-9]+\"",""));
            check(Sum(new ClaudeUsageIndex(home,path).Scan(now:now).Rows).Uncached==54,"Claude old cursor without checksum must rescan");
            File.WriteAllText(log,Line("dup",count:10)+Line("dup",-1,count:80));
            File.Delete(other);
            var future=new ClaudeUsageIndex(home,path);
            check(Sum(future.Scan(now:now).Rows).Uncached==10,"Claude future duplicate excluded before max");
            var due=new ClaudeUsageIndex(home,path);
            check(Sum(due.Scan(now:now).Rows).Uncached==10,"Claude future duplicate restart");
            check(Sum(due.Scan(now:now.AddDays(1).AddSeconds(-1)).Rows).Uncached==10,"Claude future still pending on same date");
            var later=due.Scan(now:now.AddDays(1));
            check(later.BytesRead==0&&Sum(later.Rows).Uncached==80&&later.Rows.Single().Day==today,"Claude future duplicate due without append");
            check(Sum(due.Scan(now:now).Rows).Uncached==10,"Claude clock rollback excludes future again");
        }
        var previous=Environment.GetEnvironmentVariable("CLAUDE_CONFIG_DIR");
        try{
            Environment.SetEnvironmentVariable("CLAUDE_CONFIG_DIR",config);
            check(ClaudeUsageIndex.ConfigDirectory("explicit")=="explicit"&&ClaudeUsageIndex.ConfigDirectory(" ")==config,"Claude config priority");
            Environment.SetEnvironmentVariable("CLAUDE_CONFIG_DIR",null);
            check(ClaudeUsageIndex.ConfigDirectory(null)==Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile),".claude"),"Claude default config");
        }finally{Environment.SetEnvironmentVariable("CLAUDE_CONFIG_DIR",previous);}
        check(ClaudeUsageIndex.ResolveProjects(@"\\server\missing")==null&&ClaudeUsageIndex.ResolveProjects("//server/missing")==null&&
            ClaudeUsageIndex.ResolveProjects("relative")==null&&ClaudeUsageIndex.ResolveProjects(Path.Combine(config,"missing"))==null,"Claude rejects remote, relative and missing config");
        File.WriteAllText(Path.Combine(config,"excluded.jsonl"),Line("outside"));
        File.WriteAllText(Path.Combine(projects,"ignore.json"),Line("wrong"));
        var index=new ClaudeUsageIndex(config,cache);
        ClaudeUsageResult Scan()=>index.Scan(now:now);
        check(Scan() is {Files:0,Incomplete:false},"Claude empty and exclusions");
        File.WriteAllText(file1,Line("a")+Line("b",6,"/demo/b")+Line("c",7)+Line("d",13)+Line("e",14)+Line("future",-1));
        File.WriteAllText(file2,Line("a",count:12));
        var s=Scan();
        var week=Filter(s.Rows,7,now);
        check(s.Messages==5&&s.Rows.Count==5&&s.Files==2&&!s.Incomplete&&Sum(week).Total==30&&Sum(Filter(s.Rows,7,now,7)).Total==20,"Claude 7+7 calendar days, future omitted");
        check(Daily(week)[today].Total==20&&Daily(week)[today.AddDays(-6)].Total==10&&Daily(week).Count==2,"Claude daily local dates");
        check(Projects(week) is [{Title:"a",Total:20},{Title:"b",Total:10}]&&UsageSummary.Percentage(20,30)=="66.7%","Claude ranked project shares");
        check(Sum(week) is {Input:22,CacheRead:6,Output:8}&&Sum(week).CacheReadShare==UsageSummary.Share(6,22)&&default(ClaudeTokens).CacheReadShare==null,"Claude cache share over all input");
        check(!File.ReadAllText(cache).Contains("hidden-"),"Claude private fields and raw IDs absent");
        check(Scan().BytesRead==0&&Scan().Messages==5,"Claude no second full scan");
        index=new(config,cache);
        check(Scan() is {BytesRead:0,Messages:5},"Claude restart");
        File.Delete(file2);
        check(Sum(Scan().Rows).Total==50,"Claude deleting copied maxima restores originals");
        var append=Line("append");
        File.AppendAllText(file1,append);
        check(Scan().BytesRead==Encoding.UTF8.GetByteCount(append)&&Scan().Messages==6,"Claude append only");
        File.WriteAllText(file1,Line("short"));
        check(Scan().Messages==1,"Claude truncate");
        File.WriteAllText(file1,Line("short",count:5));
        File.SetLastWriteTimeUtc(file1,DateTime.UtcNow.AddMinutes(-5));
        check(Sum(Scan().Rows).Total==13,"Claude same length rewrite");
        var partial=Line("partial");
        File.AppendAllText(file1,partial[..^2]);
        check(Scan() is {Messages:1,Skipped:0}&&Scan().BytesRead==0,"Claude incomplete last line waits for LF");
        index=new(config,cache);
        File.AppendAllText(file1,"\n");
        check(Scan().Messages==2,"Claude resume after restart");
        File.WriteAllText(file2,Line("replacement",count:25)+Line("new")+Line("larger"));
        File.SetCreationTimeUtc(file2,File.GetCreationTimeUtc(file1));
        File.Move(file2,file1,true);
        check(Scan() is {Messages:3,Files:1}&&Sum(Scan().Rows).Total==53,"Claude larger replacement same creation time");
        using(var held=File.Open(file1,FileMode.Open,FileAccess.ReadWrite,FileShare.None))
            check(Scan() is {Incomplete:true,Unreadable:1,Messages:3},"Claude busy file keeps known sample and flags incomplete");
        check(!Scan().Incomplete,"Claude busy file retry");
        File.WriteAllText(file1,"");
        check(Scan().Messages==0,"Claude emptied file");
        File.WriteAllText(file2,Line("other"));
        File.WriteAllText(file1,Line("long",content:new string('x',3*1024*1024)));
        check(Scan() is {Messages:2,Incomplete:false},"Claude multi-block line");
        File.AppendAllText(file1,new string('x',17*1024*1024)+"\n{broken\n"+Line("after"));
        check(Scan() is {Messages:3,Skipped:2,Incomplete:true},"Claude bounded oversize and malformed recover");
        index.Flush();
        var valid=File.ReadAllText(cache);
        foreach(var invalid in new[]{"{","null","{}","{\"Projects\":null,\"Files\":null}",valid.Replace("\"Uncached\":2","\"Uncached\":-2"),
            valid.Replace("\"Uncached\":2,",""),valid.Replace("\"Samples\":{","\"Samples\":null,\"Unknown\":{")}){
            File.WriteAllText(cache,invalid);
            index=new(config,cache);
            check(Scan() is {Messages:3,BytesRead:>0},"Claude corrupt cache rebuilt");
        }
        using(var held=File.Open(cache,FileMode.Open,FileAccess.Read,FileShare.Read)){
            File.AppendAllText(file2,Line("blocked"));
            var blocked=Scan();index.Flush();
            check(blocked.Messages==4&&!Directory.EnumerateFiles(root,"*.tmp").Any(),"Claude atomic cache failure cleanup");
        }
        check(Scan().BytesRead==0&&new ClaudeUsageIndex(config,cache).Scan(now:now) is {Messages:4,BytesRead:0},"Claude retry cache without new source");
        File.Delete(file1);
        File.Delete(file2);
        check(Scan() is {Messages:0,Incomplete:false}&&new ClaudeUsageIndex(config,cache).Scan().Messages==0,"Claude deletion forgets contributions across restart");
        using var cancelled=new CancellationTokenSource();
        cancelled.Cancel();
        try{index.Scan(cancelled.Token);check(false,"Claude cancellation");}catch(OperationCanceledException){check(true,"Claude cancellation");}

        var target=Folder("outside");
        File.WriteAllText(Path.Combine(target,"excluded.jsonl"),Line("linked"));
        var link=Path.Combine(projects,"redirect");
        void Link(string link,string target,string type="/J"){
            using var proc=Process.Start(new ProcessStartInfo("cmd.exe"){
                ArgumentList={"/d","/c","mklink",type,link,target},UseShellExecute=false,CreateNoWindow=true,RedirectStandardOutput=true
            })!;
            proc.WaitForExit();
            if(proc.ExitCode!=0)throw new IOException("Cannot create test junction");
        }
        Link(link,target);
        check(Scan().Files==0,"Claude junction below projects excluded");
        Directory.Delete(link);
        Link(file1,Path.Combine(target,"excluded.jsonl"),"/H");
        check(Scan() is {Messages:0,BytesRead:0},"Claude hard-linked file excluded");
        File.Delete(file1);
        var alias=Path.Combine(root,"alias");
        var alias2=Folder("alias2");
        var redirected=Path.Combine(alias2,"projects");
        Link(alias,config);
        Link(redirected,Path.Combine(alias,"projects"));
        File.WriteAllText(file1,Line("real"));
        check(Scan().Messages==1&&ClaudeUsageIndex.ResolveProjects(alias)==projects&&ClaudeUsageIndex.ResolveProjects(alias2)==projects,"Claude config and projects junctions");
        index.Flush();
        var viaAlias=new ClaudeUsageIndex(alias2,cache);
        check(new ClaudeUsageIndex(alias,cache).Scan(now:now) is {Messages:1,BytesRead:0}&&viaAlias.Scan(now:now) is {Messages:1,BytesRead:0},"Claude aliases reuse cache");
        Directory.Delete(redirected);
        Link(redirected,target);
        File.WriteAllText(Path.Combine(target,"second.jsonl"),Line("second"));
        check(viaAlias.Scan(now:now) is {Messages:2,BytesRead:>0},"Claude retargeted projects replaces source");
        Directory.Delete(alias);
        Link(alias,alias2);
        check(new ClaudeUsageIndex(alias,cache).Scan(now:now) is {Messages:2,BytesRead:0},"Claude both levels linked");
        Directory.Delete(redirected);
        Link(redirected,Path.Combine(root,"missing"));
        check(viaAlias.Scan() is {Files:0,Messages:0,Incomplete:false},"Claude broken link empty");
        Directory.Delete(redirected);
        Link(redirected,redirected);
        check(viaAlias.Scan() is {Files:0,Messages:0,Incomplete:false},"Claude loop empty");
        Directory.Delete(redirected);
        Directory.Delete(alias);
        try{
            Directory.CreateSymbolicLink(alias,config);
        }catch(Exception e) when(e is UnauthorizedAccessException||e.HResult==unchecked((int)0x80070522)){
            Console.WriteLine("SKIP: creating symbolic links requires Windows privilege (junctions checked)");
            return;
        }
        try{
            Directory.CreateSymbolicLink(redirected,projects);
            File.CreateSymbolicLink(file2,Path.Combine(target,"excluded.jsonl"));
            check(ClaudeUsageIndex.ResolveProjects(alias)==projects&&viaAlias.Scan(now:now).Messages==1,"Claude directory symlinks allowed at either root, file symlinks ignored");
        }finally{
            File.Delete(file2);
            if(Directory.Exists(redirected))Directory.Delete(redirected);
            Directory.Delete(alias);
        }
    }
}
