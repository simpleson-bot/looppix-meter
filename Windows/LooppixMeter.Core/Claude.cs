using System.Globalization;
using System.Text.Json;
using System.Text.RegularExpressions;
namespace LooppixMeter.Core;

public static class ClaudeLocator {
    static bool Local(string path,Func<string,bool>? network=null) {
        if(!AntigravityLocator.IsSafePathDirectory(path,network??AntigravityLocator.IsNetworkDrive))return false;
        // Do not follow directory junctions or symlinks to a different tree or share.
        try {
            for(var dir=new DirectoryInfo(path);dir!=null;dir=dir.Parent)
                if((dir.Attributes&FileAttributes.ReparsePoint)!=0)return false;
            return true;
        }catch{return false;}
    }
    public static bool ValidConfigDir(string? path)=>string.IsNullOrWhiteSpace(path)||Local(path)&&Directory.Exists(path);
    public static string? Find(string? custom,string? pathEnv=null,string? home=null,Func<string,bool>? network=null) {
        string? Accept(string path) {
            try {
                if(OperatingSystem.IsWindows()&&!path.EndsWith(".exe",StringComparison.OrdinalIgnoreCase))return null;
                if(!Local(Path.GetDirectoryName(path)??"",network)||!File.Exists(path))return null;
                if((File.GetAttributes(path)&FileAttributes.ReparsePoint)!=0)return null;
                return Path.GetFullPath(path);
            }catch{return null;}
        }
        if(!string.IsNullOrWhiteSpace(custom)) {
            try {
                if(Accept(custom) is {} exact)return exact;
                if(!Path.IsPathFullyQualified(custom))return null;
                var folder=Directory.GetParent(custom);
                if(folder?.Parent is not {} parent||VersionOf(folder.Name)==null||!Local(parent.FullName,network)
                    ||Directory.Exists(folder.FullName)&&!Local(folder.FullName,network)||File.Exists(custom))return null;
                return parent.EnumerateDirectories().Select(d=>(d.FullName,version:VersionOf(d.Name)))
                    .Where(d=>d.version!=null).OrderByDescending(d=>d.version)
                    .Select(d=>Accept(Path.Combine(d.FullName,Path.GetFileName(custom)))).FirstOrDefault(p=>p!=null);
            }catch{return null;}
        }
        var exe=OperatingSystem.IsWindows()?"claude.exe":"claude";
        home??=Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
        if(Accept(Path.Combine(home,".local","bin",exe)) is {} standard)return standard;
        foreach(var entry in (pathEnv??Environment.GetEnvironmentVariable("PATH")??"").Split(Path.PathSeparator)) {
            var dir=entry.Trim().Trim('"');
            if(Accept(Path.Combine(dir,exe)) is {} path)return path;
        }
        return null;
    }
    static Version? VersionOf(string name)=>Regex.IsMatch(name,@"^[0-9]+(?:\.[0-9]+){1,3}$")&&Version.TryParse(name,out var v)?v:null;
}

public static class ClaudeGroups {
    // The limit across all models is simply the weekly one; every other group is named.
    public static string? Name(QuotaWindow w)=>w.Minutes!=10080||w.Bucket=="all models"?null:w.Bucket;
    public static string Title(QuotaWindow w)=>w.Period+(Name(w) is {} name?" · "+name:"");
    // Session first, then the limit across all models, then the others in the order Claude Code reported.
    public static IReadOnlyList<QuotaWindow> Arrange(Snapshot snapshot)=>snapshot.Windows.OrderBy(w=>w.Minutes??double.MaxValue).ThenBy(w=>Name(w) is not null).ToList();
}

public static class ClaudeQuotaParser {
    // Notices or other objects may come before the one with the charge, so every object that starts on a line of its own is
    // looked at. A finished object is passed over as a whole: its nested lines are no objects of their own.
    // This only decides about the pause. Parse still accepts nothing but a single object as limits.
    internal static bool HasCharge(ReadOnlySpan<byte> bytes){
        if(bytes.StartsWith("\uFEFF"u8))bytes=bytes[3..];
        while(true){
            bytes=bytes.TrimStart(" \r\n\t"u8);
            if(bytes.IsEmpty)return false;
            if(bytes[0]=='{'){
                if(HasCharge(bytes,out var length))return true;
                if(length>0){bytes=bytes[length..];continue;}
            }
            var end=bytes.IndexOfAny((byte)'\r',(byte)'\n');
            if(end<0)return false;
            bytes=bytes[end..];
        }
    }
    // A complete numeric field is enough even if the process never finishes the object. Length is what can be passed over:
    // the finished object, everything if the output ends within it, or nothing if this is no JSON.
    static bool HasCharge(ReadOnlySpan<byte> bytes,out int length){
        length=0;
        var reader=new Utf8JsonReader(bytes,isFinalBlock:false,default);
        try{
            while(reader.Read()){
                if(reader.TokenType==JsonTokenType.EndObject&&reader.CurrentDepth==0){length=(int)reader.BytesConsumed;return false;}
                if(reader.TokenType!=JsonTokenType.PropertyName||reader.CurrentDepth!=1||
                    !reader.ValueTextEquals("num_turns"u8)&&!reader.ValueTextEquals("total_cost_usd"u8))continue;
                // The last number may lack a JSON delimiter because the pipe was closed mid-object.
                var value=bytes[(int)reader.BytesConsumed..].TrimStart(" \r\n\t"u8);
                if(System.Buffers.Text.Utf8Parser.TryParse(value,out double n,out var digits)&&n!=0&&!double.IsNaN(n)&&
                   (digits==value.Length||" \r\n\t,}"u8.Contains(value[digits])))return true;
            }
            length=bytes.Length;
        }catch(JsonException){}
        return false;
    }
    static ReaderException Failed()=>new(MeterState.Unavailable);
    // Conservative fallback until a real signed-out sample is available.
    static bool Login(string? text)=>text!=null&&Regex.IsMatch(text,@"^\s*(?:error:\s*)?(?:not logged in\b|please run /login\b|authentication required\b)",RegexOptions.IgnoreCase|RegexOptions.CultureInvariant);
    public static Snapshot Parse(string stdout,DateTimeOffset? time=null,int exitCode=0,string? stderr=null) {
        var now=time??DateTimeOffset.Now;
        JsonDocument doc;
        try{doc=JsonDocument.Parse(stdout);}
        catch(JsonException){throw Login(stdout)||Login(stderr)?new ReaderException(MeterState.Login):Failed();}
        using var response=doc;
        var root=doc.RootElement;
        var turns=root.Get("num_turns").Num();var cost=root.Get("total_cost_usd").Num();
        if(turns is not null and not 0||cost is not null and not 0)throw new ReaderException(MeterState.Paused);
        var result=root.Get("result").Str();
        if(Login(result)||Login(stderr)||Login(root.Get("error").Str()))throw new ReaderException(MeterState.Login);
        if(turns!=0||cost!=0||exitCode!=0||root.Get("is_error").ValueKind==JsonValueKind.True||result==null)throw Failed();
        var windows=new List<QuotaWindow>();var ids=new HashSet<string>();
        using var lines=new StringReader(result);
        while(lines.ReadLine() is {} raw) {
            var line=raw.Trim();
            if(!line.StartsWith("Current session:",StringComparison.Ordinal)&&!line.StartsWith("Current week (",StringComparison.Ordinal))continue;
            var match=Regex.Match(line,@"^Current (?:session|week \(([^()]+)\)):\s*([0-9]+(?:\.[0-9]+)?)% used(?:\s*·|$)");
            if(!match.Success||!double.TryParse(match.Groups[2].Value,NumberStyles.AllowDecimalPoint,CultureInfo.InvariantCulture,out var used)||used>100)throw Failed();
            bool week=match.Groups[1].Success;
            var group=week?match.Groups[1].Value.Trim():"Claude";
            var id=week?"claude:week:"+group:"claude:session";
            if(group.Length==0||!ids.Add(id))throw Failed();
            windows.Add(new(id,group,group,100-used,week?10080:300,Reset(line,now)));
        }
        if(windows.Count==0)throw Failed();
        return new(windows,now,false,null,!ids.Contains("claude:session")||windows.Count==1);
    }
    static DateTimeOffset? Reset(string line,DateTimeOffset now) {
        var m=Regex.Match(line,@"·\s*resets ([A-Za-z]{3} [0-9]{1,2}), (?:([0-9]{4}), )?([0-9]{1,2}(?::[0-9]{2})?[ap]m) \(([a-zA-Z0-9_+./-]+)\)$");
        if(!m.Success)return null;
        try {
            var zone=TimeZoneInfo.FindSystemTimeZoneById(m.Groups[4].Value);
            var local=TimeZoneInfo.ConvertTime(now,zone).DateTime;
            var year=m.Groups[2].Success?int.Parse(m.Groups[2].Value,CultureInfo.InvariantCulture):local.Year;
            for(int i=0;i<=(m.Groups[2].Success?0:1);i++) {
                var input=$"{m.Groups[1].Value} {year+i} {m.Groups[3].Value}";
                if(!DateTime.TryParseExact(input,["MMM d yyyy htt","MMM d yyyy h:mmtt"],CultureInfo.InvariantCulture,DateTimeStyles.None,out var date))continue;
                if(i==0&&!m.Groups[2].Success&&date<local.AddMonths(-6))continue;
                if(zone.IsAmbiguousTime(date)||zone.IsInvalidTime(date))return null;
                return new DateTimeOffset(date,zone.GetUtcOffset(date));
            }
        }catch(Exception e) when(e is TimeZoneNotFoundException or InvalidTimeZoneException or ArgumentException){}
        return null;
    }
}

public sealed class ClaudeClient {
    public async Task<Snapshot> FetchAsync(string path,string? configDir,CancellationToken ct=default,TimeSpan? timeout=null,
        IReadOnlyList<string>? prefixArguments=null,int maxOutputBytes=512*1024) {
        if(!ClaudeLocator.ValidConfigDir(configDir))throw new ReaderException(MeterState.Unavailable);
        string[] args=[..prefixArguments??[],"-p","/usage","--output-format","json","--setting-sources","","--strict-mcp-config","--tools","","--no-session-persistence"];
        var dir=Directory.CreateTempSubdirectory("looppix-usage-");
        try {
            var run=await QuotaProcess.RunProcessAsync(path,args,ct,ct,timeout??TimeSpan.FromSeconds(15),maxOutputBytes,start=>{
                start.WorkingDirectory=dir.FullName;
                if(!string.IsNullOrWhiteSpace(configDir))start.Environment["CLAUDE_CONFIG_DIR"]=configDir;
            },ClaudeQuotaParser.HasCharge);
            return ClaudeQuotaParser.Parse(run.Stdout,exitCode:run.ExitCode,stderr:run.Stderr);
        }finally{try{dir.Delete();}catch{}}
    }
}

public sealed class ClaudeService:CliQuotaService {
    public ClaudeService(Func<CancellationToken,Task<string?>> resolver,Func<string,CancellationToken,Task<Snapshot>> fetcher,
        bool enabled=true,Func<DateTimeOffset>? clock=null,bool paused=false):base(QuotaToolId.Claude,resolver,fetcher,enabled,clock,paused){}
    public ClaudeService(Snapshot? demo,bool enabled=true,MeterState? demoState=null):base(QuotaToolId.Claude,demo,enabled,demoState){}
}
