using System.Collections.Concurrent;
using System.Runtime.InteropServices;
using System.Text.Json;
using System.Text.RegularExpressions;
namespace LooppixMeter.Core;

public static class AntigravityLocator {
    public static string? Find(string? custom,string? pathEnv=null,string? localAppData=null,Func<string,bool>? isNetworkDrive=null) {
        if(!string.IsNullOrWhiteSpace(custom)) {
            if(IsAcceptedExecutable(custom))return Path.GetFullPath(custom);
            return null;
        }
        var exeName=OperatingSystem.IsWindows()?"agy.exe":"agy";
        var local=localAppData??Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
        if(!string.IsNullOrEmpty(local)) {
            try {
                var standard=Path.Combine(local,"agy","bin",exeName);
                if(IsAcceptedExecutable(standard))return Path.GetFullPath(standard);
            }catch{}
        }
        var envPath=pathEnv??Environment.GetEnvironmentVariable("PATH")??"";
        var checkNetwork=isNetworkDrive??IsNetworkDrive;
        foreach(var rawDir in envPath.Split(Path.PathSeparator,StringSplitOptions.RemoveEmptyEntries).Distinct(StringComparer.OrdinalIgnoreCase)) {
            var dir=rawDir.Trim().Trim('"');
            if(!IsSafePathDirectory(dir,checkNetwork))continue;
            try {
                var candidate=Path.Combine(dir,exeName);
                if(IsAcceptedExecutable(candidate))return Path.GetFullPath(candidate);
            }catch{}
        }
        return null;
    }
    public static Task<string?> FindAsync(string? custom,CancellationToken ct=default) {
        ct.ThrowIfCancellationRequested();
        return Task.FromResult(Find(custom));
    }
    internal static bool IsSafePathDirectory(string dir,Func<string,bool> checkNetwork) {
        if(string.IsNullOrEmpty(dir))return false;
        if(dir.StartsWith(@"\\",StringComparison.Ordinal)||dir.StartsWith("//",StringComparison.Ordinal))return false;
        if(!Path.IsPathFullyQualified(dir))return false;
        try {
            if(checkNetwork(dir))return false;
        }catch{return false;}
        return true;
    }
    internal static bool IsNetworkDrive(string path) {
        if(!OperatingSystem.IsWindows())return false;
        var root=Path.GetPathRoot(path);
        if(string.IsNullOrEmpty(root))return true;
        return GetDriveTypeW(root)==4; // DRIVE_REMOTE
    }
    [DllImport("kernel32.dll",CharSet=CharSet.Unicode)] static extern uint GetDriveTypeW(string lpRootPathName);
    static bool IsAcceptedExecutable(string path) {
        try {
            if(!File.Exists(path))return false;
            if(OperatingSystem.IsWindows()&&!path.EndsWith(".exe",StringComparison.OrdinalIgnoreCase))return false;
            return true;
        }catch{return false;}
    }
}

public static class AntigravityVersion {
    public static readonly Version MinimumSupported=new(1,5,22);
    public static Version? Parse(string? text) {
        if(string.IsNullOrWhiteSpace(text))return null;
        var m=Regex.Match(text,@"\b(\d+)\.(\d+)\.(\d+)\b");
        if(!m.Success)return null;
        if(int.TryParse(m.Groups[1].Value,out var major)&&int.TryParse(m.Groups[2].Value,out var minor)&&int.TryParse(m.Groups[3].Value,out var patch))
            return new Version(major,minor,patch);
        return null;
    }
    public static bool IsSupported(Version version)=>version>=MinimumSupported;
}

public static class AntigravityQuotaParser {
    // The only wording documented for a signed-out non-interactive run:
    // https://antigravity.google/docs/cli/headless ("exits with an `authentication required` error").
    // Anything else is reported as a read failure instead of guessing.
    const string LoginMarker="authentication required";
    public static MeterState ClassifyErrorText(string? text) {
        return text?.Contains(LoginMarker,StringComparison.OrdinalIgnoreCase)==true?MeterState.Login:MeterState.Unavailable;
    }
    public static Snapshot Parse(JsonElement root,DateTimeOffset? time=null) {
        var now=time??DateTimeOffset.Now;
        if(root.ValueKind!=JsonValueKind.Object)return new([],now,true,null);
        var status=root.Get("status").Str();
        if(!string.Equals(status,"SUCCESS",StringComparison.Ordinal)) {
            var errText=root.Get("error").Str()??root.Get("message").Str()??root.Get("command").Get("error").Str();
            var classified=ClassifyErrorText(errText);
            if(classified==MeterState.Login)throw new ReaderException(MeterState.Login);
            return new([],now,true,null);
        }
        var groups=root.Get("command").Get("data").Get("groups");
        if(groups.ValueKind!=JsonValueKind.Array)return new([],now,true,null);
        const double Epsilon=0.000001;
        var windows=new List<QuotaWindow>();
        bool incomplete=false;
        int groupIndex=0;
        foreach(var group in groups.EnumerateArray()) {
            groupIndex++;
            if(group.ValueKind!=JsonValueKind.Object){incomplete=true;continue;}
            var groupName=group.Get("name").Str();
            if(string.IsNullOrWhiteSpace(groupName))groupName="Antigravity";
            var buckets=group.Get("buckets");
            if(buckets.ValueKind!=JsonValueKind.Array){incomplete=true;continue;}
            int bucketIndex=0;
            foreach(var bucket in buckets.EnumerateArray()) {
                bucketIndex++;
                if(bucket.ValueKind!=JsonValueKind.Object){incomplete=true;continue;}
                if(bucket.Get("remaining_fraction").Num() is not {} fraction||fraction<-Epsilon||fraction>1d+Epsilon){incomplete=true;continue;}
                var clamped=Math.Clamp(fraction,0d,1d);
                var remaining=clamped*100d;
                var windowKind=bucket.Get("window").Str();
                double? minutes=windowKind switch {
                    "5h"=>300,
                    "weekly"=>10080,
                    _=>null
                };
                var id=bucket.Get("id").Str();
                if(string.IsNullOrWhiteSpace(id))id=$"agy:{groupIndex}:{bucketIndex}:{windowKind??"unknown"}";
                DateTimeOffset? resetsAt=null;
                var resetElem=bucket.Get("reset_time");
                if(resetElem.ValueKind is JsonValueKind.String or JsonValueKind.Number)resetsAt=resetElem.Date();
                windows.Add(new QuotaWindow(id,groupName,groupName,remaining,minutes,resetsAt));
            }
        }
        if(windows.Count==0)return new([],now,true,null);
        return new Snapshot(windows,now,false,null,incomplete);
    }
}

public static class AntigravityGroups {
    public static string DisplayName(string raw)=>raw.Trim().ToLowerInvariant() switch {
        "gemini models"=>I18n.T("group.agy.gemini"),
        "claude and gpt models"=>I18n.T("group.agy.3p"),
        _=>raw
    };
    public static string TrayDisplayName(string raw)=>raw.Trim().ToLowerInvariant() switch {
        "gemini models"=>I18n.T("tray.group.agy.gemini"),
        "claude and gpt models"=>I18n.T("tray.group.agy.3p"),
        _=>raw
    };
    // Groups keep the order agy reported; windows inside a group run from short to long.
    public static IReadOnlyList<(string Title,IReadOnlyList<QuotaWindow> Windows)> Arrange(Snapshot snapshot)=>
        snapshot.Windows.GroupBy(w=>w.Bucket,StringComparer.Ordinal)
            .Select(g=>(DisplayName(g.Key),(IReadOnlyList<QuotaWindow>)g.OrderBy(w=>w.Minutes??double.MaxValue).ToList())).ToList();
}

public sealed class AntigravityClient {
    public const int DefaultMaxOutputBytes=512*1024;
    const int MaxErrorBytes=64*1024;
    readonly ConcurrentDictionary<(string Path,long Length,long WriteTicks),Version> versionCache=new();

    public async Task<Snapshot> FetchAsync(
        string path,
        CancellationToken cancellation=default,
        TimeSpan? versionTimeout=null,
        TimeSpan? usageTimeout=null,
        IReadOnlyList<string>? prefixArguments=null,
        int maxOutputBytes=DefaultMaxOutputBytes) {
        if(!File.Exists(path)&&prefixArguments is null)throw new ReaderException(MeterState.Missing);
        var totalLimit=usageTimeout??TimeSpan.FromSeconds(30);
        using var totalDeadline=CancellationTokenSource.CreateLinkedTokenSource(cancellation);
        totalDeadline.CancelAfter(totalLimit);
        var totalToken=totalDeadline.Token;
        var verLimit=versionTimeout??TimeSpan.FromSeconds(5);
        if(verLimit>totalLimit)verLimit=totalLimit;
        var version=await EnsureVersionAsync(path,cancellation,totalToken,verLimit,prefixArguments);
        if(!AntigravityVersion.IsSupported(version))throw new ReaderException(MeterState.UpdateRequired);
        var args=new List<string>();
        if(prefixArguments is not null)args.AddRange(prefixArguments);
        args.Add("usage");
        args.Add("--output-format");
        args.Add("json");
        var run=await RunProcessAsync(path,args,cancellation,totalToken,totalLimit,maxOutputBytes);
        if(run.ExitCode!=0) {
            var classified=AntigravityQuotaParser.ClassifyErrorText(run.Stderr+"\n"+run.Stdout);
            throw new ReaderException(classified);
        }
        JsonDocument doc;
        try{doc=JsonDocument.Parse(run.Stdout);}
        catch(JsonException){throw new ReaderException(MeterState.Unavailable);}
        using(doc) {
            var snapshot=AntigravityQuotaParser.Parse(doc.RootElement);
            if(snapshot.State==MeterState.Unavailable)throw new ReaderException(MeterState.Unavailable);
            return snapshot;
        }
    }

    async Task<Version> EnsureVersionAsync(string path,CancellationToken callerCancellation,CancellationToken totalToken,TimeSpan timeout,IReadOnlyList<string>? prefixArguments) {
        var cacheKey=BuildCacheKey(path);
        if(versionCache.TryGetValue(cacheKey,out var cached))return cached;
        var args=new List<string>();
        if(prefixArguments is not null)args.AddRange(prefixArguments);
        args.Add("--version");
        var run=await RunProcessAsync(path,args,callerCancellation,totalToken,timeout,MaxErrorBytes);
        if(run.ExitCode!=0)throw new ReaderException(MeterState.Unavailable);
        var parsed=AntigravityVersion.Parse(run.Stdout)??AntigravityVersion.Parse(run.Stderr);
        if(parsed is null)throw new ReaderException(MeterState.Unavailable);
        versionCache[cacheKey]=parsed;
        return parsed;
    }

    static (string Path,long Length,long WriteTicks) BuildCacheKey(string path) {
        try {
            if(File.Exists(path)) {
                var full=Path.GetFullPath(path);
                var info=new FileInfo(full);
                return (full,info.Length,info.LastWriteTimeUtc.Ticks);
            }
        }catch{}
        return (path,0,0);
    }

    static Task<(int ExitCode,string Stdout,string Stderr)> RunProcessAsync(string path,IReadOnlyList<string> args,
        CancellationToken callerCancellation,CancellationToken parentToken,TimeSpan timeout,int maxStdoutBytes)=>
        QuotaProcess.RunProcessAsync(path,args,callerCancellation,parentToken,timeout,maxStdoutBytes,start=>{
            start.Environment["AGY_CLI_DISABLE_AUTO_UPDATE"]="true";
            var dir=Path.GetDirectoryName(path);
            if(!string.IsNullOrEmpty(dir))start.Environment["PATH"]=dir+Path.PathSeparator+Environment.GetEnvironmentVariable("PATH");
        });
}

public sealed class AntigravityService:CliQuotaService {
    public AntigravityService(Func<CancellationToken,Task<string?>> resolver,Func<string,CancellationToken,Task<Snapshot>>? fetcher=null,
        bool enabled=true,Func<DateTimeOffset>? clock=null):base(QuotaToolId.Antigravity,resolver,fetcher??DefaultFetch(),enabled,clock){}
    static Func<string,CancellationToken,Task<Snapshot>> DefaultFetch(){
        var client=new AntigravityClient();
        return (path,ct)=>client.FetchAsync(path,ct);
    }
    public AntigravityService(Snapshot? demo,bool enabled=true):base(QuotaToolId.Antigravity,demo,enabled){}
}
