using System.Collections.Concurrent;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text;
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
    static bool IsSafePathDirectory(string dir,Func<string,bool> checkNetwork) {
        if(string.IsNullOrEmpty(dir))return false;
        if(dir.StartsWith(@"\\",StringComparison.Ordinal)||dir.StartsWith("//",StringComparison.Ordinal))return false;
        if(!Path.IsPathFullyQualified(dir))return false;
        try {
            if(checkNetwork(dir))return false;
        }catch{return false;}
        return true;
    }
    static bool IsNetworkDrive(string path) {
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
        "gemini models"=>"Gemini 模型",
        "claude and gpt models"=>"Claude 与 GPT 模型",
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

    static async Task<(int ExitCode,string Stdout,string Stderr)> RunProcessAsync(
        string path,
        IReadOnlyList<string> args,
        CancellationToken callerCancellation,
        CancellationToken parentToken,
        TimeSpan timeout,
        int maxStdoutBytes) {
        using var deadline=CancellationTokenSource.CreateLinkedTokenSource(parentToken);
        deadline.CancelAfter(timeout);
        var token=deadline.Token;
        var start=new ProcessStartInfo(path) {
            UseShellExecute=false,
            RedirectStandardInput=true,
            RedirectStandardOutput=true,
            RedirectStandardError=true,
            CreateNoWindow=true
        };
        foreach(var arg in args)start.ArgumentList.Add(arg);
        start.Environment["AGY_CLI_DISABLE_AUTO_UPDATE"]="true";
        var dir=Path.GetDirectoryName(path);
        if(!string.IsNullOrEmpty(dir))start.Environment["PATH"]=dir+Path.PathSeparator+Environment.GetEnvironmentVariable("PATH");
        using var process=new Process{StartInfo=start};
        try {
            token.ThrowIfCancellationRequested();
            if(!process.Start())throw new ReaderException(MeterState.Unavailable);
            try{process.StandardInput.Close();}catch{}
            using var cancelReg=token.Register(()=>Kill(process));
            using var job=WindowsJob.Attach(process);
            var stdoutTask=ReadBoundedAsync(process.StandardOutput.BaseStream,maxStdoutBytes,token,()=>Kill(process));
            var stderrTask=ReadBoundedAsync(process.StandardError.BaseStream,MaxErrorBytes,token,null,truncate:true);
            await Task.WhenAll(stdoutTask,stderrTask);
            await process.WaitForExitAsync(token);
            token.ThrowIfCancellationRequested();
            return (process.ExitCode,stdoutTask.Result,stderrTask.Result);
        }catch(Exception e) when(e is not OperationCanceledException&&callerCancellation.IsCancellationRequested) {
            // Cancelling stops the process, which can look like a broken reply before the cancellation itself is seen.
            throw new OperationCanceledException(callerCancellation);
        }catch(OperationCanceledException) when(!callerCancellation.IsCancellationRequested) {
            throw new ReaderException(MeterState.Unavailable);
        }catch(Exception e) when(e is not ReaderException && e is not OperationCanceledException) {
            throw new ReaderException(File.Exists(path)?MeterState.Unavailable:MeterState.Missing);
        }finally {
            Kill(process);
            try{if(process.Id>0)await process.WaitForExitAsync().WaitAsync(TimeSpan.FromSeconds(2));}catch{}
        }
    }

    static async Task<string> ReadBoundedAsync(Stream stream,int maxBytes,CancellationToken ct,Action? onOverflow,bool truncate=false) {
        var buffer=new byte[8192];
        using var output=new MemoryStream();
        while(true) {
            int n=await stream.ReadAsync(buffer,ct);
            if(n==0)break;
            if(output.Length+n>maxBytes) {
                if(truncate) {
                    int remain=maxBytes-(int)output.Length;
                    if(remain>0)output.Write(buffer,0,remain);
                    // Drain silently until EOF or process exits
                    continue;
                }
                onOverflow?.Invoke();
                throw new ReaderException(MeterState.Unavailable);
            }
            output.Write(buffer,0,n);
        }
        return Encoding.UTF8.GetString(output.ToArray());
    }

    static void Kill(Process p){try{if(!p.HasExited)p.Kill(entireProcessTree:true);}catch{}}
}

public sealed class AntigravityService:IAsyncDisposable {
    readonly Func<CancellationToken,Task<string?>>? resolver;
    readonly Func<string,CancellationToken,Task<Snapshot>>? fetcher;
    readonly Func<DateTimeOffset> clock;
    readonly object gate=new();
    CancellationTokenSource? job;
    Task? running;
    int generation;
    bool online=true,sleeping,stopped,enabled,awaitingPath;
    DateTimeOffset? lastAttempt;
    int consecutiveFailures;
    MeterState state;

    public Snapshot? Snapshot {get;private set;}
    public bool Enabled {get{lock(gate)return enabled;}}
    public bool Busy {get;private set;}
    public int ConsecutiveFailures {get{lock(gate)return consecutiveFailures;}}
    public MeterState State {
        get {
            lock(gate) {
                if(!enabled)return MeterState.Disabled;
                if(resolver is not null&&(state.IsQuota()||state==MeterState.Incomplete)&&Snapshot is {} s&&!s.Fresh(clock()))return MeterState.Stale;
                return state;
            }
        }
    }
    public event Action? Changed;

    public AntigravityService(
        Func<CancellationToken,Task<string?>> resolver,
        Func<string,CancellationToken,Task<Snapshot>>? fetcher=null,
        bool enabled=true,
        Func<DateTimeOffset>? clock=null) {
        this.resolver=resolver;
        var defaultClient=fetcher is null?new AntigravityClient():null;
        this.fetcher=fetcher??((p,ct)=>defaultClient!.FetchAsync(p,ct));
        this.enabled=enabled;
        this.clock=clock??(()=>DateTimeOffset.Now);
        state=enabled?MeterState.Loading:MeterState.Disabled;
    }

    // Preview/testing constructor: never launches agy.
    public AntigravityService(Snapshot? demo,bool enabled=true) {
        this.clock=()=>DateTimeOffset.Now;
        this.enabled=enabled;
        Snapshot=demo;
        state=!enabled?MeterState.Disabled:demo?.State??MeterState.Missing;
    }

    public QuotaToolStatus Status {
        get {
            var s=State;
            return new QuotaToolStatus(QuotaToolId.Antigravity,QuotaToolId.Antigravity.DisplayName(),Enabled,Busy,s,Snapshot,s.Title(QuotaToolId.Antigravity),s.Detail(QuotaToolId.Antigravity));
        }
    }

    public Task Refresh(bool manual=false,bool opened=false) {
        lock(gate) {
            if(resolver is null||stopped||!enabled||!online||sleeping||awaitingPath||Busy)return Task.CompletedTask;
            var now=clock();
            if(!RefreshPolicy.ShouldWithBackoff(now,lastAttempt,Snapshot?.FetchedAt,consecutiveFailures,manual,opened))return Task.CompletedTask;
            Busy=true;
            lastAttempt=now;
            job=new();
            var id=++generation;
            running=Read(id,job,running);
            Changed?.Invoke();
            return running;
        }
    }

    async Task Read(int id,CancellationTokenSource owner,Task? previous) {
        using var lifetime=owner;
        var ct=owner.Token;
        await Task.Yield();
        try {
            if(previous is not null)await previous;
            ct.ThrowIfCancellationRequested();
            using var lookup=CancellationTokenSource.CreateLinkedTokenSource(ct);
            var lookupToken=lookup.Token;
            string? path;
            try{path=await Task.Run(()=>resolver!(lookupToken),lookupToken).WaitAsync(TimeSpan.FromSeconds(5));}
            catch(TimeoutException){_=lookup.CancelAsync();throw;}
            ct.ThrowIfCancellationRequested();
            if(path is null)throw new ReaderException(MeterState.Missing);
            var snapshot=await fetcher!(path,ct);
            lock(gate) {
                if(id!=generation||stopped||!enabled)return;
                Snapshot=snapshot;
                state=snapshot.State;
                consecutiveFailures=snapshot.State.IsQuota()||snapshot.State==MeterState.Incomplete?0:Math.Min(consecutiveFailures+1,100);
            }
        }catch(OperationCanceledException) {}
        catch(ReaderException e) {
            lock(gate) {
                if(id==generation&&!stopped&&enabled) {
                    state=e.State;
                    consecutiveFailures=Math.Min(consecutiveFailures+1,100);
                }
            }
        }catch {
            lock(gate) {
                if(id==generation&&!stopped&&enabled) {
                    state=MeterState.Unavailable;
                    consecutiveFailures=Math.Min(consecutiveFailures+1,100);
                }
            }
        }finally {
            lock(gate){if(id==generation){Busy=false;job=null;}}
            Changed?.Invoke();
        }
    }

    public void SetEnabled(bool value) {
        bool trigger=false;
        lock(gate) {
            if(stopped||enabled==value&&!awaitingPath)return;
            enabled=value;awaitingPath=false;
            if(!enabled) {
                CancelLocked();
                state=MeterState.Disabled;
            }else {
                CancelLocked();
                consecutiveFailures=0;
                state=resolver is null?Snapshot?.State??MeterState.Missing:online?MeterState.Loading:MeterState.Offline;
                trigger=resolver is not null&&online&&!sleeping;
            }
        }
        Changed?.Invoke();
        if(trigger)_=Refresh();
    }

    void CancelLocked(){generation++;if(job is not null)_=job.CancelAsync();job=null;Busy=false;lastAttempt=null;}

    public void Network(bool available) {
        bool trigger=false;
        lock(gate) {
            if(resolver is null||stopped)return;
            online=available;
            if(!available) {
                CancelLocked();
                if(enabled)state=MeterState.Offline;
            }else if(enabled) {
                consecutiveFailures=0;
                trigger=true;
            }
        }
        Changed?.Invoke();
        if(trigger)_=Refresh();
    }

    public void Sleep(){lock(gate){sleeping=true;CancelLocked();}Changed?.Invoke();}
    public void Wake(){bool trigger;lock(gate){sleeping=false;lastAttempt=null;trigger=enabled&&online&&resolver is not null;}if(trigger)_=Refresh();}
    // The path changed and is still being looked up: drop everything read from the old one and wait for Reconnect or SetEnabled.
    public void AwaitPath(){lock(gate){if(!ForgetPathLocked())return;awaitingPath=true;}Changed?.Invoke();}
    // Drops everything read from the old path and reads the current one straight away.
    public void Reconnect(){lock(gate){if(!ForgetPathLocked())return;awaitingPath=false;}Changed?.Invoke();_=Refresh();}
    bool ForgetPathLocked(){
        if(resolver is null||stopped)return false;
        CancelLocked();
        consecutiveFailures=0;
        Snapshot=null;
        state=!enabled?MeterState.Disabled:online?MeterState.Loading:MeterState.Offline;
        return true;
    }

    public async ValueTask DisposeAsync() {
        Task? task;
        lock(gate){stopped=true;CancelLocked();task=running;}
        if(task is not null)try{await task.WaitAsync(TimeSpan.FromSeconds(3));}catch{}
    }
}
