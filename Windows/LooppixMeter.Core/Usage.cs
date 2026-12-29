using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;
using System.Text.RegularExpressions;
using Microsoft.Data.Sqlite;
namespace LooppixMeter.Core;
public record Tokens(long Input=0,long Cached=0,long Output=0) {
    public long Total=>Input+Output;
    public static Tokens? Parse(JsonElement e){var i=e.Get("input_tokens").Num();var o=e.Get("output_tokens").Num();var c=e.Get("cached_input_tokens").Num()??0;return i is >=0 and <2e18 && o is >=0 and <2e18?new((long)i.Value,(long)Math.Clamp(c,0,i.Value),(long)o.Value):null;}
    public Tokens? Difference(Tokens old)=>Input>=old.Input&&Output>=old.Output&&Cached>=old.Cached?new(Input-old.Input,Math.Min(Input-old.Input,Cached-old.Cached),Output-old.Output):null;
    public static Tokens operator +(Tokens a,Tokens b)=>new(a.Input+b.Input,Math.Min(a.Input+b.Input,a.Cached+b.Cached),a.Output+b.Output);
}
public record Instruction(string Text,bool Truncated) {
    // Stored markers kept in index caches for backward compatibility; separated from UI display.
    internal const string FollowUpMarker="补充：";
    internal const string RedactedMarker="[已隐藏]";
    [JsonIgnore] public bool IsOrcaUnknown=>OrcaTask.IsUnknown(Text);
    [JsonIgnore] public string DisplayText {
        get {
            if(IsOrcaUnknown)return OrcaTask.UnknownTitle;
            return ShowRedacted(Text.Replace("\n"+FollowUpMarker,I18n.T("usage.followUpPrefix"),StringComparison.Ordinal));
        }
    }
    // Hidden links and keys carry the stored marker; titles and details show it in the current language.
    public static string ShowRedacted(string text)=>text.Replace(RedactedMarker,I18n.T("usage.redacted"),StringComparison.Ordinal);
    public static Instruction? From(string raw) {
        // Before anything is cut: the task stands behind the introduction.
        if(OrcaTask.Sent(raw) is {} sent)return OrcaTask.Body(sent) is {} task&&OrcaTask.Sent(task) is null&&Clean(OrcaTask.WithoutHeading(task)) is {} given?given:new(OrcaTask.Unknown,false);
        var value=raw.Trim();foreach(var marker in new[]{"## My request:","## 我的请求："}){var i=value.LastIndexOf(marker,StringComparison.Ordinal);if(i>=0){value=value[(i+marker.Length)..];break;}}
        return Clean(value);
    }
    internal static string WithoutContext(string value){
        foreach(var tag in new[]{"in-app-browser-context","external_codex_apps_open_page","environment_context"})value=Regex.Replace(value,$@"(?s)<{tag}\b[^>]*>.*?</{tag}>","");
        return value;
    }
    static Instruction? Clean(string value) {
        value=WithoutContext(value).Trim();if(value.Length==0||new[]{"# AGENTS.md","<INSTRUCTIONS>","<permissions instructions>","<system_reminder>","<turn_aborted>"}.Any(value.StartsWith))return null;
        if(value.StartsWith("<send_user_message_question_reply>")){
            try{using var d=JsonDocument.Parse(Regex.Replace(value,@"</?send_user_message_question_reply>","").Trim());var a=d.RootElement.EnumerateArray().ToArray();var answers=a.Select(x=>x.Get("answer").Str()).Where(x=>!string.IsNullOrEmpty(x)).ToArray();if(answers.Length==0)return null;var q=a.Select(x=>x.Get("question").Str()).FirstOrDefault(x=>!string.IsNullOrEmpty(x));value=q is null?"补充确认："+string.Join("；",answers):"确认："+q+"\n答复："+string.Join("；",answers);}catch{return null;}
        }
        foreach(var p in new[]{@"(?i)\bsk-[a-z0-9_-]{8,}\b",@"(?i)Bearer\s+[^\s,;]+","(?i)(?:api[_ -]?key|password|密码|cookie|access[_ -]?token|refresh[_ -]?token|token)\\s*[:=：]\\s*[\"']?[^\\s\"',;，；]+",@"https?://[^\s<>]+"})value=Regex.Replace(value,p,RedactedMarker);
        var chars=value.EnumerateRunes().ToArray();return new(string.Concat(chars.Take(1200)),chars.Length>1200);
    }
    public Instruction Merge(Instruction other)=>Text.Contains(other.Text)||other.IsOrcaUnknown?this:IsOrcaUnknown?other:Clean(Text+"\n"+FollowUpMarker+other.Text) is {} result?result with{Truncated=result.Truncated||Truncated||other.Truncated}:this;
    public string Title {
        get {
            if(IsOrcaUnknown)return OrcaTask.UnknownTitle;
            var source=Regex.Replace(Text,@"(?m)^\s*\[@?[^\]]+\]\(plugin://[^)]+\)\s*$","");source=Regex.Replace(source,@"\[@?([^\]]+)\]\([^)]+\)","$1");
            var line=source.Split('\n').Select(x=>x.Trim()).FirstOrDefault(x=>x.Length>0&&x!="PLEASE IMPLEMENT THIS PLAN:"&&x!="My request:"&&x!="我的请求："&&!x.StartsWith("# Files mentioned"))??source;
            line=Regex.Replace(line,@"^[#>*\-\s]+","");for(int i=0;i<5;i++){var s=Regex.Replace(line,@"^(?:那你再|然后|另外|还有|现在|那|你再|请你|麻烦你|能帮我|我还想|我想要|我想|我希望|能不能|可不可以|能否|帮我|请)[，,：: ]*","");if(s.Length==0||s==line)break;line=s;}
            if(Text.StartsWith("PLEASE IMPLEMENT THIS PLAN:"))line=I18n.T("usage.implementPrefix")+Regex.Split(line,"[：:]")[0];
            var shortName=Regex.Split(line.Split(FollowUpMarker)[0],"[，。！？；,;!?]")[0];
            if(!shortName.Contains("不要")&&!shortName.Replace("能不能","").Contains("不能")&&!shortName.StartsWith("别")&&!shortName.StartsWith("先别")){
                if(shortName.Contains("磨砂")&&new[]{"调整","调节","再透明","透明一点","淡一点"}.Any(shortName.Contains)&&!shortName.Contains("滑块"))shortName="调整磨砂透明度";
                else if(shortName.Contains("透明度滑块")&&shortName.Contains("加"))shortName="添加透明度滑块";
                else if(shortName.Contains("重置")&&new[]{"大一点","明显","放大"}.Any(shortName.Contains))shortName="调整重置次数显示";
                else if(shortName.Contains("Codex",StringComparison.OrdinalIgnoreCase)&&new[]{"识别","未找到"}.Any(shortName.Contains)&&new[]{"修","检查","解决"}.Any(shortName.Contains))shortName=(shortName.Contains("修")||shortName.Contains("解决")?"修复":"检查")+" Codex 识别";
                else {shortName=Regex.Replace(shortName,@"^把(.{2,18}?)(?:调大|变大|缩小|改小|放大).*$","调整$1");shortName=Regex.Replace(shortName,@"^(?:再把|把)(.{2,22}?)(?:也)?实际测试一下$","测试$1");shortName=Regex.Replace(shortName,@"^在.{1,16}?(?:里面|中|里)(?=(?:加|添加|增加|设置|调整))","");shortName=Regex.Replace(shortName,@"^(?:加入|增加|加上|加)(?:一个|一下)?","添加");shortName=Regex.Replace(shortName,@"(?:一下|一点点|一点|可以吗|好吗|吧)$","");}
            }
            shortName=ShowRedacted(Regex.Replace(shortName,@"\s+"," ").Trim());var chars=shortName.EnumerateRunes().ToArray();return string.Concat(chars.Take(20))+(chars.Length>20?"…":"");
        }
    }
}
public record SettledTask(string Id,string Conversation,string Project,DateTimeOffset Started,DateTimeOffset Completed,Tokens Tokens,bool Partial=false,bool Aborted=false,Instruction? Instruction=null) {
    public string Title=>Instruction?.IsOrcaUnknown==true?OrcaTask.Title(Started):!string.IsNullOrEmpty(Instruction?.Title)?Instruction.Title:I18n.T("usage.noInstruction");
}
public sealed class LogState {
    public string Conversation {get;set;}=""; public string Cwd {get;set;}="";
    public Tokens? Previous {get;set;} public SettledTask? Pending {get;set;} public bool HasSample {get;set;}
    public Dictionary<string,SettledTask> Tasks {get;set;}=[];
    public Dictionary<string,Instruction> Early {get;set;}=[];
    public int Malformed {get;set;}
    public void Consume(byte[] line) {
        var prefix=Encoding.UTF8.GetString(line,0,Math.Min(512,line.Length));
        if(prefix.Contains("\"response_item\"")&&Regex.IsMatch(prefix,"\"role\"\\s*:\\s*\"(?:assistant|developer|system|tool)\""))return;
        try{using var doc=JsonDocument.Parse(line);var root=doc.RootElement;var type=root.Get("type").Str();var p=root.Get("payload");if(p.ValueKind!=JsonValueKind.Object){Malformed++;return;}
            if(type=="session_meta"){Conversation=p.Get("id").Str()??p.Get("session_id").Str()??Conversation;Cwd=p.Get("cwd").Str()??Cwd;return;}
            if(type=="turn_context"){Cwd=p.Get("cwd").Str()??Cwd;if(Pending is {} active&&active.Id==p.Get("turn_id").Str())Pending=active with{Project=Cwd};return;}
            if(type=="response_item"){
                if(p.Get("role").Str()!="user")return;var meta=p.Get("internal_chat_message_metadata_passthrough");
                if(meta.Str() is {} raw){using var m=JsonDocument.Parse(raw);meta=m.RootElement.Clone();}
                var id=meta.Get("turn_id").Str()??p.Get("turn_id").Str();if(string.IsNullOrEmpty(id))return;
                if(p.Get("content") is {ValueKind:JsonValueKind.Array} c){var text=string.Join("\n",c.EnumerateArray().Where(x=>x.Get("type").Str() is "input_text" or "text").Select(x=>x.Get("text").Str()));if(Instruction.From(text) is {} instruction)Assign(id,instruction);}return;
            }
            if(type!="event_msg")return;var now=root.Get("timestamp").Date()??DateTimeOffset.UnixEpoch;var turn=p.Get("turn_id").Str();
            switch(p.Get("type").Str()){
                case "task_started":if(turn is null){Malformed++;return;}if(Pending?.Id==turn)return;Pending=new(turn,Conversation,Cwd,p.Get("started_at").Date()??now,now,new(),Instruction:Early.Remove(turn,out var instruction)?instruction:null);HasSample=false;break;
                case "user_message":if(turn is not null&&Instruction.From(p.Get("message").Str()??"") is {} ins)Assign(turn,ins);break;
                case "token_count":var info=p.Get("info");var total=Tokens.Parse(info.Get("total_token_usage"));if(total is null)return;var last=Tokens.Parse(info.Get("last_token_usage"));var delta=Previous is {} prior?total.Difference(prior):total==last?total:null;bool partial=delta is null;if(partial)delta=last;Previous=total;if(Pending is {} task){Pending=task with{Tokens=task.Tokens+(delta??new()),Partial=task.Partial||partial};if(delta is not null)HasSample=true;}break;
                case "task_complete":case "turn_aborted":if(Pending is not {} pending||pending.Id!=turn)return;Tasks[pending.Id]=pending with{Completed=p.Get("completed_at").Date()??now,Partial=pending.Partial||!HasSample,Aborted=p.Get("type").Str()=="turn_aborted"};Pending=null;HasSample=false;break;
            }
        }catch(JsonException){Malformed++;}
    }
    void Assign(string id,Instruction ins){if(Pending is {} p&&p.Id==id)Pending=p with{Instruction=p.Instruction?.Merge(ins)??ins};else if(Tasks.TryGetValue(id,out var t))Tasks[id]=t with{Instruction=t.Instruction?.Merge(ins)??ins};else{if(Early.Count>=8&&!Early.ContainsKey(id))Early.Remove(Early.Keys.Order(StringComparer.Ordinal).First());Early[id]=Early.TryGetValue(id,out var previous)?previous.Merge(ins):ins;}}
}
public record IndexResult(List<SettledTask> Tasks,int Files,int Active,int Skipped,int Unreadable,long BytesRead);
public sealed class UsageIndex(string home,string? cachePath=null) {
    // Raise this when the same records are to be read differently; files indexed by an earlier version are then read once more.
    const int Version=1;
    public sealed class Cursor { public int Version {get;set;} public long Offset {get;set;} public long Created {get;set;} public bool Dropping {get;set;} public LogState State {get;set;}=new(); }
    readonly Dictionary<string,Cursor> cursors=Load(cachePath);
    bool pendingWrite;
    static Dictionary<string,Cursor> Load(string? path){try{return (JsonSerializer.Deserialize<Dictionary<string,Cursor>>(File.ReadAllText(path!))??[]).Where(x=>x.Value?.Version==Version).ToDictionary();}catch{return [];}}
    public IndexResult Scan(CancellationToken ct=default){var files=new List<string>();int unreadable=0;long bytes=0;
        foreach(var name in new[]{"sessions","archived_sessions"})try{var folder=Path.Combine(home,name);if(Directory.Exists(folder))files.AddRange(Directory.EnumerateFiles(folder,"*.jsonl",new EnumerationOptions{RecurseSubdirectories=true,IgnoreInaccessible=true,AttributesToSkip=FileAttributes.ReparsePoint}));}catch(IOException){unreadable++;}
        var valid=files.ToHashSet(StringComparer.Ordinal);foreach(var key in cursors.Keys.ToArray())if(!valid.Contains(key)){cursors.Remove(key);pendingWrite=true;}
        foreach(var path in files.Order(StringComparer.Ordinal)){
            ct.ThrowIfCancellationRequested();try{var info=new FileInfo(path);var size=info.Length;var created=info.CreationTimeUtc.Ticks;
                if(!cursors.TryGetValue(path,out var cursor)||cursor?.State?.Tasks is null||cursor.State.Early is null||cursor.Created!=created||cursor.Offset<0||cursor.Offset>size){cursor=new(){Version=Version,Created=created};cursors[path]=cursor;pendingWrite=true;}
                if(size<=cursor.Offset)continue;var old=cursor.Offset;
                using var stream=new FileStream(path,FileMode.Open,FileAccess.Read,FileShare.ReadWrite|FileShare.Delete,65536,FileOptions.SequentialScan);stream.Position=cursor.Offset;
                var block=new byte[65536];using var line=new MemoryStream();long position=cursor.Offset;
                while(position<size){ct.ThrowIfCancellationRequested();int n=stream.Read(block,0,(int)Math.Min(block.Length,size-position));if(n==0)break;bytes+=n;for(int i=0;i<n;i++){position++;if(block[i]==10){if(!cursor.Dropping)cursor.State.Consume(line.ToArray());line.SetLength(0);cursor.Dropping=false;cursor.Offset=position;}else if(!cursor.Dropping){if(line.Length<2*1024*1024)line.WriteByte(block[i]);else{var prefix=Encoding.UTF8.GetString(line.GetBuffer(),0,(int)Math.Min(256,line.Length));if(new[]{"token_count","task_started","task_complete","turn_aborted","session_meta","turn_context"}.Any(x=>prefix.Contains("\""+x+"\""))){cursor.State.Malformed++;if(cursor.State.Pending is {} t)cursor.State.Pending=t with{Partial=true};}cursor.Dropping=true;line.SetLength(0);}}}}
                if(cursor.Dropping)cursor.Offset=position;if(old!=cursor.Offset)pendingWrite=true;
            }catch(IOException){unreadable++;}catch(UnauthorizedAccessException){unreadable++;}}
        if(pendingWrite&&cachePath is not null){
            var temp=cachePath+"."+Guid.NewGuid().ToString("N")+".tmp";
            try{
                Directory.CreateDirectory(Path.GetDirectoryName(Path.GetFullPath(cachePath))!);
                File.WriteAllText(temp,JsonSerializer.Serialize(cursors));
                File.Move(temp,cachePath,true);pendingWrite=false;
            }catch(IOException){}catch(UnauthorizedAccessException){}
            finally{if(pendingWrite)try{File.Delete(temp);}catch(IOException){}catch(UnauthorizedAccessException){}}
        }
        return new(Deduplicate(cursors.Values.SelectMany(x=>x.State.Tasks.Values)),files.Count,cursors.Values.Select(x=>x.State.Pending?.Id).Where(x=>x is not null).Distinct().Count(),cursors.Values.Sum(x=>x.State.Malformed),unreadable,bytes);
    }
    public static List<SettledTask> Deduplicate(IEnumerable<SettledTask> tasks)=>tasks.GroupBy(x=>x.Id,StringComparer.Ordinal).Select(g=>{var best=g.OrderBy(x=>x.Partial).ThenByDescending(x=>x.Tokens.Total).ThenBy(x=>x.Conversation,StringComparer.Ordinal).First();return best.Instruction is null?best with{Instruction=g.Select(x=>x.Instruction).FirstOrDefault(x=>x is not null)}:best;}).OrderByDescending(x=>x.Completed).ToList();
    public static Dictionary<string,string> Titles(string home){try{foreach(var path in Directory.EnumerateFiles(home,"state_*.sqlite").OrderDescending(StringComparer.Ordinal))try{using var db=new SqliteConnection(new SqliteConnectionStringBuilder{DataSource=path,Mode=SqliteOpenMode.ReadOnly,Pooling=false,DefaultTimeout=1}.ToString());db.Open();using var cmd=db.CreateCommand();cmd.CommandText="SELECT id, title FROM threads";using var reader=cmd.ExecuteReader();var result=new Dictionary<string,string>();while(reader.Read())if(!reader.IsDBNull(0)&&!reader.IsDBNull(1))result[reader.GetString(0)]=(Instruction.From(reader.GetString(1))?.Text??"").Replace('\n',' ')[..Math.Min(160,(Instruction.From(reader.GetString(1))?.Text??"").Length)];return result;}catch(SqliteException){} }catch(IOException){}catch(UnauthorizedAccessException){}return [];}
}
public record UsagePart(string Id,string Title,long Total,string Help,bool Other=false);
public static class UsageSummary {
    public static double Share(long amount,long total)=>total>0?amount/(double)total*100:0;
    public static string Percentage(long amount,long total)=>amount>0&&Share(amount,total)<.1?"<0.1%":Share(amount,total).ToString("F1",System.Globalization.CultureInfo.InvariantCulture)+"%";
    public static string ProjectName(string path){
        if(string.IsNullOrEmpty(path))return I18n.T("usage.project.unrecorded");
        static string Normalize(string value)=>value.Replace('\\','/').TrimEnd('/');
        var folder=Normalize(path);
        if(folder.StartsWith("//?/",StringComparison.Ordinal))folder=folder[4..];
        var drive=folder.Length>=2&&char.IsAsciiLetter(folder[0])&&folder[1]==':';
        var local=drive?folder[2..]:folder;
        if(local.Length==0)return I18n.T("usage.project.driveRoot");
        var parent=local[..(local.LastIndexOf('/')+1)];
        if(parent.Equals("/Users/",StringComparison.OrdinalIgnoreCase)||parent=="/home/"||
           folder.Equals(Normalize(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile)),StringComparison.OrdinalIgnoreCase))
            return I18n.T("usage.project.userHome");
        return folder[(folder.LastIndexOf('/')+1)..];
    }
    public static List<SettledTask> Filter(IEnumerable<SettledTask> tasks,int days,DateTimeOffset now)=>tasks.Where(x=>x.Completed<=now&&(days==0||x.Completed>=new DateTimeOffset(now.LocalDateTime.Date.AddDays(-(days-1))))).ToList();
    public static List<UsagePart> Projects(IEnumerable<SettledTask> tasks)=>tasks.GroupBy(x=>x.Project,StringComparer.Ordinal).Select(g=>new UsagePart(g.Key,ProjectName(g.Key),g.Sum(x=>x.Tokens.Total),I18n.Plural("usage.project.finishedTasks",g.Count(),("path",g.Key),("n",g.Count())))).OrderByDescending(x=>x.Total).ThenBy(x=>x.Id,StringComparer.Ordinal).ToList();
    public static List<UsagePart> Compact(List<UsagePart> parts)=>parts.Count<=4?parts:parts.Take(3).Append(new("other",I18n.Plural("usage.other",parts.Count-3,("n",parts.Count-3)),parts.Skip(3).Sum(x=>x.Total),I18n.T("usage.other.help"),true)).ToList();
}
