using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;
using Microsoft.Win32.SafeHandles;

namespace LooppixMeter.Core;

// https://platform.claude.com/docs/en/build-with-claude/prompt-caching#tracking-cache-performance
// Claude's input_tokens excludes BOTH cache writes and reads. Tokens.Input in the Codex index includes cache hits.
[method:JsonConstructor]
public readonly record struct ClaudeTokens(long Uncached,long CacheCreation,long CacheRead,long Output) {
    [JsonIgnore] public long Input=>Uncached+CacheCreation+CacheRead;
    [JsonIgnore] public long Total=>Input+Output;
    [JsonIgnore] public double? CacheReadShare=>Input>0?UsageSummary.Share(CacheRead,Input):null;
    // The figure shown to the user, worked out as for Codex: cache reads out of everything, output included.
    [JsonIgnore] public double CachedShare=>UsageSummary.Share(CacheRead,Total);
    // Generous sanity bound per field of a single response, not a model/context limit.
    internal bool Valid=>Uncached is >=0 and <=100_000_000 && CacheCreation is >=0 and <=100_000_000
        && CacheRead is >=0 and <=100_000_000 && Output is >=0 and <=100_000_000;
    internal ClaudeTokens Max(ClaudeTokens b)=>new(Math.Max(Uncached,b.Uncached),Math.Max(CacheCreation,b.CacheCreation),
        Math.Max(CacheRead,b.CacheRead),Math.Max(Output,b.Output));
    public static ClaudeTokens operator +(ClaudeTokens a,ClaudeTokens b)=>new(a.Uncached+b.Uncached,
        a.CacheCreation+b.CacheCreation,a.CacheRead+b.CacheRead,a.Output+b.Output);
}

public sealed record ClaudeProjectDay(DateOnly Day,string Project,ClaudeTokens Tokens,int Messages);
public sealed record ClaudeUsageResult(IReadOnlyList<ClaudeProjectDay> Rows,int Files,int Skipped,int Unreadable,long BytesRead) {
    public bool Incomplete=>Skipped!=0||Unreadable!=0;
    public int Messages=>Rows.Sum(x=>x.Messages);
}

public static class ClaudeUsageSummary {
    // offsetDays=7 with days=7 gives the preceding week. Days without records stay absent.
    public static IEnumerable<ClaudeProjectDay> Filter(IEnumerable<ClaudeProjectDay> rows,int days,DateTimeOffset now,int offsetDays=0){
        var end=DateOnly.FromDateTime(now.LocalDateTime).AddDays(-offsetDays);
        return rows.Where(x=>x.Day<=end&&(days==0||end.DayNumber-x.Day.DayNumber<days));
    }
    public static ClaudeTokens Sum(IEnumerable<ClaudeProjectDay> rows)=>rows.Aggregate(default(ClaudeTokens),(a,b)=>a+b.Tokens);
    public static Dictionary<DateOnly,ClaudeTokens> Daily(IEnumerable<ClaudeProjectDay> rows)=>
        rows.GroupBy(x=>x.Day).OrderBy(g=>g.Key).ToDictionary(g=>g.Key,g=>Sum(g));
    public static List<UsagePart> Projects(IEnumerable<ClaudeProjectDay> rows)=>rows.GroupBy(x=>x.Project,StringComparer.OrdinalIgnoreCase)
        .Select(g=>new UsagePart(g.Key,UsageSummary.ProjectName(g.Key),Sum(g).Total,g.Key))
        .OrderByDescending(x=>x.Total).ThenBy(x=>x.Id,StringComparer.Ordinal).ToList();
}

// Single background reader. Keep per-file contributions so deleting a copied session can also undo its maxima.
public sealed class ClaudeUsageIndex(string home,string? cachePath=null) {
    sealed record Sample(DateTimeOffset At,string Project,ClaudeTokens Tokens);
    sealed record Cursor(ulong FileId,long Created,long Written,long Size,long Offset,int Skipped,Dictionary<string,Sample> Samples,string? Fingerprint=null);
    sealed record Cache(string Projects,Dictionary<string,Cursor> Files);
    static readonly JsonSerializerOptions CacheOptions=new(){RespectRequiredConstructorParameters=true,RespectNullableAnnotations=true,
        UnmappedMemberHandling=JsonUnmappedMemberHandling.Disallow};
    Dictionary<string,Cursor>? cursors;
    string? source;
    bool pendingWrite;
    long nextWrite;
    ClaudeUsageResult? summary;
    DateTimeOffset summarizedAt;
    DateTimeOffset? nextSample;
    TimeZoneInfo? summaryZone;

    public static string ConfigDirectory(string? selected){
        if(!string.IsNullOrWhiteSpace(selected))return selected;
        var env=Environment.GetEnvironmentVariable("CLAUDE_CONFIG_DIR");
        return !string.IsNullOrWhiteSpace(env)?env:Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile),".claude");
    }

    static bool ProjectValid(string? path)=>!string.IsNullOrWhiteSpace(path)&&path.Length<=32767&&!path.Any(char.IsControl)
        && (path.StartsWith('/')||Path.IsPathFullyQualified(path));
    static void Merge(Dictionary<string,Sample> samples,string key,Sample value){
        if(samples.TryGetValue(key,out var old)){
            var first=value.At<old.At||value.At==old.At&&string.CompareOrdinal(value.Project,old.Project)<0?value:old;
            value=first with{Tokens=old.Tokens.Max(value.Tokens)};
        }
        samples[key]=value;
    }

    // Only materialize the two IDs and cwd. Unknown values (including nested tools) are skipped as UTF-8.
    static string? Text(ref Utf8JsonReader r,int max){
        if(r.TokenType==JsonTokenType.Null)return null;
        if(r.TokenType!=JsonTokenType.String||r.ValueSpan.Length>max*6)throw new JsonException();
        var s=r.GetString();
        if(s?.Length>max)throw new JsonException();
        return string.IsNullOrWhiteSpace(s)?null:s;
    }
    static long Count(ref Utf8JsonReader r)=>r.TokenType==JsonTokenType.Number&&r.TryGetInt64(out var n)?n:-1;
    static ClaudeTokens Usage(ref Utf8JsonReader r){
        long input=-1,creation=-1,read=-1,output=-1;
        if(r.TokenType!=JsonTokenType.StartObject){r.Skip();return new(-1,-1,-1,-1);}
        while(r.Read()&&r.TokenType==JsonTokenType.PropertyName){
            if(r.ValueTextEquals("input_tokens"u8)){r.Read();input=Count(ref r);}
            else if(r.ValueTextEquals("cache_creation_input_tokens"u8)){r.Read();creation=Count(ref r);}
            else if(r.ValueTextEquals("cache_read_input_tokens"u8)){r.Read();read=Count(ref r);}
            else if(r.ValueTextEquals("output_tokens"u8)){r.Read();output=Count(ref r);}
            r.Skip();
        }
        return new(input,creation,read,output);
    }
    static bool Consume(ReadOnlySpan<byte> line,Dictionary<string,Sample> samples){
        if(line.StartsWith("\uFEFF"u8))line=line[3..];
        if(line.Trim((byte)'\r').IsEmpty)return true;
        try {
            var r=new Utf8JsonReader(line,new JsonReaderOptions{MaxDepth=256});
            if(!r.Read()||r.TokenType!=JsonTokenType.StartObject)return false;
            string? id=null,request=null,project=null;
            DateTimeOffset? at=null;
            ClaudeTokens counts=new(-1,-1,-1,-1);
            bool assistant=false;
            while(r.Read()&&r.TokenType==JsonTokenType.PropertyName){
                if(r.ValueTextEquals("type"u8)){
                    r.Read();
                    if(r.TokenType!=JsonTokenType.String)return false;
                    if(!r.ValueTextEquals("assistant"u8))return true;
                    assistant=true;
                }else if(r.ValueTextEquals("cwd"u8)){r.Read();project=Text(ref r,32767);}
                else if(r.ValueTextEquals("requestId"u8)){r.Read();request=Text(ref r,1024);}
                else if(r.ValueTextEquals("timestamp"u8)){
                    r.Read();
                    if(r.TokenType!=JsonTokenType.String||!r.ValueSpan.Contains((byte)'T')||!r.TryGetDateTimeOffset(out var stamp))return false;
                    at=stamp;
                }else if(r.ValueTextEquals("message"u8)){
                    r.Read();
                    if(r.TokenType==JsonTokenType.StartObject){
                        while(r.Read()&&r.TokenType==JsonTokenType.PropertyName){
                            if(r.ValueTextEquals("id"u8)){r.Read();id=Text(ref r,1024);}
                            else if(r.ValueTextEquals("usage"u8)){r.Read();counts=Usage(ref r);}
                            else r.Skip();
                        }
                    }else r.Skip();
                }else r.Skip();
            }
            if(!assistant||r.TokenType!=JsonTokenType.EndObject||r.Read()||at is null||!ProjectValid(project)
                ||!counts.Valid||id is null&&request is null)return false;
            var key=Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes($"{id?.Length??0}:{id}{request}")));
            // Different timestamps must stay separate until filtering (including after a clock rollback).
            if(samples.TryGetValue(key,out var prior)&&prior.At!=at.Value)
                key+=at.Value.UtcTicks.ToString(System.Globalization.CultureInfo.InvariantCulture);
            Merge(samples,key,new(at.Value,project!,counts));
            return true;
        }catch(Exception e) when(e is JsonException or InvalidOperationException or ArgumentException){return false;}
    }

    Dictionary<string,Cursor> Load(CancellationToken ct){
        if(cachePath is null||!Local(cachePath))return [];
        try{
            using var pins=PinHome(Path.GetDirectoryName(cachePath)!);
            using var handle=Open(cachePath,false,out _);
            using var stream=new FileStream(handle,FileAccess.Read);
            var cache=JsonSerializer.Deserialize<Cache>(stream,CacheOptions);
            if(cache is null||!string.Equals(cache.Projects,source,StringComparison.OrdinalIgnoreCase))return [];
            foreach(var (path,c) in cache.Files){
                ct.ThrowIfCancellationRequested();
                if(c is null||c.Fingerprint is not {Length:32}||!c.Fingerprint.All(char.IsAsciiHexDigit)||c.Offset<0||c.Offset>c.Size||c.Skipped<0||(long)c.Skipped+c.Samples.Count>c.Offset||!path.EndsWith(".jsonl",StringComparison.OrdinalIgnoreCase)
                    ||c.Samples.Any(x=>x.Key.Length is <64 or >83||!x.Key.All(char.IsAsciiHexDigit)||x.Value is null||
                        !ProjectValid(x.Value.Project)||!x.Value.Tokens.Valid))return [];
            }
            return new(cache.Files,StringComparer.OrdinalIgnoreCase);
        }catch(Exception e) when(e is IOException or UnauthorizedAccessException or JsonException or ArgumentException){return [];}
    }
    // The single indexing worker also flushes pending changes before it stops.
    public void Flush(CancellationToken ct=default){
        ct.ThrowIfCancellationRequested();
        if(!pendingWrite||cachePath is null||!Local(cachePath))return;
        nextWrite=0; // A failed or cancelled write is retried on the next scan.
        var temp=cachePath+"."+Guid.NewGuid().ToString("N")+".tmp";
        try{
            using var pins=PinHome(Path.GetDirectoryName(cachePath)!,create:true);
            using(var f=new FileStream(temp,FileMode.CreateNew,FileAccess.Write,FileShare.None,4096,FileOptions.Asynchronous))
                JsonSerializer.SerializeAsync(f,new Cache(source!,cursors!),CacheOptions,ct).GetAwaiter().GetResult();
            ct.ThrowIfCancellationRequested();
            File.Move(temp,cachePath,true);
            nextWrite=Environment.TickCount64+15_000;
            pendingWrite=false;
        }catch(Exception e) when(e is IOException or UnauthorizedAccessException){}
        finally{
            if(pendingWrite)try{File.Delete(temp);}catch(Exception e) when(e is IOException or UnauthorizedAccessException){}
        }
    }

    // Open the link itself, never its target. Pin directories against renames while descending the tree.
    [DllImport("kernel32.dll",CharSet=CharSet.Unicode,ExactSpelling=true)]
    static extern SafeFileHandle CreateFileW(string path,uint access,FileShare share,nint security,uint disposition,uint flags,nint template);
    [StructLayout(LayoutKind.Sequential)]
    struct FileInfoByHandle {
        public FileAttributes Attributes;
        public System.Runtime.InteropServices.ComTypes.FILETIME Created,Accessed,Written;
        public uint Volume,SizeHigh,SizeLow,Links,IdHigh,IdLow;
    }
    [DllImport("kernel32.dll")]
    static extern bool GetFileInformationByHandle(SafeFileHandle handle,out FileInfoByHandle info);
    static SafeFileHandle Open(string path,bool directory,out FileInfoByHandle info,bool inspectLink=false){
        const uint openReparsePoint=0x00200000,backupSemantics=0x02000000,genericRead=0x80000000;
        var handle=CreateFileW(@"\\?\"+path,directory?0:genericRead,directory?FileShare.ReadWrite:FileShare.ReadWrite|FileShare.Delete,
            0,3,openReparsePoint|(directory?backupSemantics:0),0);
        if(handle.IsInvalid||!GetFileInformationByHandle(handle,out info)||!inspectLink&&(info.Attributes&FileAttributes.ReparsePoint)!=0||
            info.Attributes.HasFlag(FileAttributes.Directory)!=directory||!directory&&info.Links!=1){
            handle.Dispose();
            throw new IOException();
        }
        return handle;
    }
    static long Stamp(System.Runtime.InteropServices.ComTypes.FILETIME value)=>((long)value.dwHighDateTime<<32)|(uint)value.dwLowDateTime;
    static bool Local(string path)=>OperatingSystem.IsWindows()&&path.Length>=3&&char.IsAsciiLetter(path[0])&&path[1]==':'&&!path.AsSpan(2).Contains(':')
        &&Path.IsPathFullyQualified(path)&&new DriveInfo(path[..3]).DriveType==DriveType.Fixed;

    // Read only the immediate link target, then check its drive BEFORE touching the next hop.
    // ResolveLinkTarget(true) could traverse a share before we got a chance to reject it.
    static string? ResolveDirectory(string path){
        var seen=new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        while(Local(path)&&seen.Count<32){
            path=Path.TrimEndingDirectorySeparator(Path.GetFullPath(path));
            if(!seen.Add(path))return null;
            // A projects link may itself point through the default Claude directory junction.
            using var pins=new DirectoryPins();
            var dir=path[..3];
            var parts=path[3..].Split('\\',StringSplitOptions.RemoveEmptyEntries);
            bool redirected=false;
            for(int i=0;i<parts.Length;i++){
                var child=Path.Combine(dir,parts[i]);
                pins.Push(Open(child,true,out var info,inspectLink:true));
                if(!info.Attributes.HasFlag(FileAttributes.ReparsePoint)){dir=child;continue;}
                var target=new DirectoryInfo(child).LinkTarget;
                if(string.IsNullOrWhiteSpace(target))return null;
                path=Path.IsPathRooted(target)?target:Path.GetFullPath(target,dir);
                for(int j=i+1;j<parts.Length;j++)path=Path.Combine(path,parts[j]);
                redirected=true;
                break;
            }
            if(!redirected)return path;
        }
        return null;
    }
    public static string? ResolveProjects(string path){
        try {
            return ResolveDirectory(path) is {} dir?ResolveDirectory(Path.Combine(dir,"projects")):null;
        }catch(Exception e) when(e is IOException or UnauthorizedAccessException or ArgumentException or NotSupportedException){return null;}
    }
    sealed class DirectoryPins:Stack<SafeFileHandle>,IDisposable {
        public void Dispose(){while(TryPop(out var h))h.Dispose();}
    }
    static DirectoryPins PinHome(string path,bool create=false){
        var pins=new DirectoryPins();
        try{
            var dirs=new Stack<string>();
            for(var d=new DirectoryInfo(path);d.Parent!=null;d=d.Parent)dirs.Push(d.FullName);
            foreach(var dir in dirs){
                if(create&&!Directory.Exists(dir))Directory.CreateDirectory(dir);
                pins.Push(Open(dir,true,out _));
            }
            return pins;
        }catch{pins.Dispose();throw;}
    }

    const int MaxLine=16*1024*1024;
    sealed class Buffer {
        public readonly byte[] Block=new byte[128*1024];
        public byte[] Line=new byte[128*1024];
    }

    // Check the beginning and the last committed bytes, excluding any unfinished line.
    static string Fingerprint(SafeFileHandle handle,long offset){
        const int block=4096;
        Span<byte> data=stackalloc byte[2*block];
        int head=(int)Math.Min(offset,block),tail=(int)Math.Min(offset-head,block);
        if(RandomAccess.Read(handle,data[..head],0)!=head||
           RandomAccess.Read(handle,data.Slice(head,tail),offset-tail)!=tail)throw new IOException();
        return Convert.ToHexString(SHA256.HashData(data[..(head+tail)]).AsSpan(0,16));
    }

    static Cursor Read(string path,Cursor? old,ref Buffer? buffer,ref long bytes,CancellationToken ct){
        using var handle=Open(path,false,out var info);
        var id=((ulong)info.IdHigh<<32)|info.IdLow;
        long created=Stamp(info.Created),written=Stamp(info.Written),size=((long)info.SizeHigh<<32)|info.SizeLow;
        if(old!=null&&(old.FileId!=id||old.Created!=created||old.Size>size||old.Size==size&&old.Written!=written))old=null;
        if(old?.Size==size)return old;
        if(old!=null&&Fingerprint(handle,old.Offset)!=old.Fingerprint)old=null;
        long offset=old?.Offset??0,position=offset;
        int skipped=old?.Skipped??0,length=0;
        var samples=old==null?[]:new Dictionary<string,Sample>(old.Samples);
        buffer??=new();
        bool oversized=false;
        while(position<size){
            ct.ThrowIfCancellationRequested();
            int n=RandomAccess.Read(handle,buffer.Block.AsSpan(0,(int)Math.Min(buffer.Block.Length,size-position)),position);
            if(n==0)throw new IOException();
            bytes+=n;
            var span=buffer.Block.AsSpan(0,n);
            while(!span.IsEmpty){
                int newline=span.IndexOf((byte)'\n');
                int take=newline<0?span.Length:newline;
                if(length+take>MaxLine)oversized=true;
                if(!oversized){
                    if(length+take>buffer.Line.Length)Array.Resize(ref buffer.Line,buffer.Line.Length*2);
                    span[..take].CopyTo(buffer.Line.AsSpan(length));
                    length+=take;
                }
                position+=take;
                if(newline<0)break;
                offset=++position;
                if(oversized||!Consume(buffer.Line.AsSpan(0,length),samples))skipped++;
                oversized=false;
                length=0;
                span=span[(take+1)..];
            }
        }
        return new(id,created,written,size,offset,skipped,samples,Fingerprint(handle,offset));
    }

    public ClaudeUsageResult Scan(CancellationToken ct=default,DateTimeOffset? now=null){
        ct.ThrowIfCancellationRequested();
        return ScanRoot(ResolveProjects(home),ct,now);
    }
    internal ClaudeUsageResult ScanRoot(string? projects,CancellationToken ct,DateTimeOffset? now=null){
        ct.ThrowIfCancellationRequested();
        if(!string.Equals(source,projects,StringComparison.OrdinalIgnoreCase)){
            source=projects;
            summary=null;
            nextWrite=0;
            cursors=null;
            pendingWrite=false;
        }
        if(projects==null)return new([],0,0,0,0);
        bool changed=false;
        int unreadable=0;
        long bytes=0;
        Buffer? buffer=null;
        var current=new Dictionary<string,Cursor>(StringComparer.OrdinalIgnoreCase);
        void Visit(string folder){
            ct.ThrowIfCancellationRequested();
            try{
                using var pin=Open(folder,true,out _);
                foreach(var item in new DirectoryInfo(folder).EnumerateFileSystemInfos()){
                    ct.ThrowIfCancellationRequested();
                    if((item.Attributes&FileAttributes.ReparsePoint)!=0)continue;
                    if(item is DirectoryInfo){Visit(item.FullName);continue;}
                    if(!item.Extension.Equals(".jsonl",StringComparison.OrdinalIgnoreCase))continue;
                    var path=item.FullName;
                    cursors!.TryGetValue(path,out var prior);
                    try{
                        var cursor=Read(path,prior,ref buffer,ref bytes,ct);
                        current.Add(path,cursor);
                        if(!ReferenceEquals(cursor,prior))changed=true;
                    }catch(Exception e) when(e is IOException or UnauthorizedAccessException){
                        unreadable++;
                        if(prior!=null)current.Add(path,prior);
                    }
                }
            }catch(Exception e) when(e is IOException or UnauthorizedAccessException){unreadable++;}
        }
        try{
            using var pins=PinHome(projects);
            cursors??=Load(ct);
            Visit(projects);
        }catch(Exception e) when(e is IOException or UnauthorizedAccessException or ArgumentException){return new([],0,0,1,0);}
        ct.ThrowIfCancellationRequested();
        if(changed||current.Count!=cursors.Count){
            cursors=current;
            pendingWrite=true;
            summary=null;
        }
        if(pendingWrite&&Environment.TickCount64>=nextWrite)Flush(ct);
        var until=now??DateTimeOffset.Now;
        var zone=TimeZoneInfo.Local;
        if(summary!=null&&ReferenceEquals(summaryZone,zone)&&until>=summarizedAt&&
           until.LocalDateTime.Date==summarizedAt.LocalDateTime.Date&&(nextSample==null||until<nextSample))
            return summary with{Unreadable=unreadable,BytesRead=0};
        var unique=new Dictionary<string,Sample>();
        DateTimeOffset? future=null;
        foreach(var cursor in current.Values){
            ct.ThrowIfCancellationRequested();
            foreach(var (key,sample) in cursor.Samples){
                ct.ThrowIfCancellationRequested();
                if(sample.At<=until)Merge(unique,key[..64],sample);
                else if(future==null||sample.At<future)future=sample.At;
            }
        }
        var rows=unique.Values.GroupBy(x=>(Day:DateOnly.FromDateTime(x.At.LocalDateTime),x.Project))
            .Select(g=>new ClaudeProjectDay(g.Key.Day,g.Key.Project,g.Aggregate(default(ClaudeTokens),(a,b)=>a+b.Tokens),g.Count()))
            .OrderBy(x=>x.Day).ThenBy(x=>x.Project,StringComparer.Ordinal).ToArray();
        ct.ThrowIfCancellationRequested();
        summaryZone=zone;
        summarizedAt=until;
        nextSample=future;
        return summary=new(Array.AsReadOnly(rows),current.Count,current.Values.Sum(c=>c.Skipped),unreadable,bytes);
    }
}
