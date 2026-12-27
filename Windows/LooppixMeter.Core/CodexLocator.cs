using System.Diagnostics;
namespace LooppixMeter.Core;
public static class CodexLocator {
    public static async Task<string?> FindAsync(string? custom,CancellationToken ct=default) {
        ct.ThrowIfCancellationRequested();
        if(!string.IsNullOrEmpty(custom)&&File.Exists(custom)&&(!OperatingSystem.IsWindows()||custom.EndsWith(".exe",StringComparison.OrdinalIgnoreCase)))return NativeExecutable(Path.GetFullPath(custom),ct);
        if(OperatingSystem.IsWindows()) {
            foreach(var name in new[]{"codex","ChatGPT"})foreach(var p in Process.GetProcessesByName(name)){using(p)try{ct.ThrowIfCancellationRequested();var path=p.MainModule?.FileName;if(path is not null){var result=name=="ChatGPT"?Search(Path.Combine(Path.GetDirectoryName(path)!,"resources"),7,ct):NativeExecutable(path,ct);if(result is not null)return result;}}catch(OperationCanceledException){throw;}catch{}}
        }
        var local=Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);var roaming=Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData);var home=Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
        var bases=new List<string>{Path.Combine(local,"Programs","OpenAI","Codex","bin"),Path.Combine(home,".local","bin"),Path.Combine(home,".cargo","bin"),Path.Combine(local,"Microsoft","WinGet","Links")};
        bases.AddRange((Environment.GetEnvironmentVariable("PATH")??"").Split(Path.PathSeparator,StringSplitOptions.RemoveEmptyEntries));
        foreach(var dir in bases.Distinct()) {ct.ThrowIfCancellationRequested();var candidate=Path.Combine(dir,OperatingSystem.IsWindows()?"codex.exe":"codex");if(File.Exists(candidate)&&NativeExecutable(candidate,ct) is {} cli)return cli;}
        var roots=new List<string>{Path.Combine(local,"Programs","Codex"),Path.Combine(local,"Programs","ChatGPT"),Path.Combine(local,"Programs","OpenAI"),Path.Combine(roaming,"npm","node_modules","@openai"),Path.Combine(home,".codex","packages")};
        if(OperatingSystem.IsWindows()) {
            // Enumerate installed package locations; no command text includes user paths.
            ct.ThrowIfCancellationRequested();
            try{var ps=new ProcessStartInfo("powershell.exe"){UseShellExecute=false,RedirectStandardOutput=true,RedirectStandardError=true,CreateNoWindow=true};foreach(var arg in new[]{"-NoProfile","-NonInteractive","-Command","Get-AppxPackage | Where-Object { $_.Name -match 'OpenAI|Codex|ChatGPT' } | Select-Object -ExpandProperty InstallLocation"})ps.ArgumentList.Add(arg);
                using var p=Process.Start(ps);if(p is not null){try{using var timeout=CancellationTokenSource.CreateLinkedTokenSource(ct);timeout.CancelAfter(4000);var output=await p.StandardOutput.ReadToEndAsync(timeout.Token);await p.WaitForExitAsync(timeout.Token);roots.AddRange(output.Split(['\r','\n'],StringSplitOptions.RemoveEmptyEntries));}finally{try{if(!p.HasExited)p.Kill(true);}catch{}}}
            }catch{}
        }
        foreach(var dir in roots.Distinct()){ct.ThrowIfCancellationRequested();var result=Search(dir,7,ct);if(result is not null)return result;}
        return null;
    }
    public static string? NativeExecutable(string path,CancellationToken ct=default) {
        ct.ThrowIfCancellationRequested();
        if(!File.Exists(path))return null;
        var folder=Path.GetDirectoryName(path)!;
        var electron=File.Exists(Path.Combine(folder,"chrome_100_percent.pak"))||File.Exists(Path.Combine(folder,"resources","app.asar"));
        if(electron)return Search(Path.Combine(folder,"resources"),7,ct);
        return path;
    }
    static string? Search(string root,int depth,CancellationToken ct) {
        ct.ThrowIfCancellationRequested();
        if(depth<0||!Directory.Exists(root))return null;
        try{foreach(var p in Directory.EnumerateFiles(root,"codex.exe")){if(NativeExecutable(p,ct) is {} native)return native;}
            foreach(var d in Directory.EnumerateDirectories(root).OrderBy(x=>x,StringComparer.Ordinal)){if((File.GetAttributes(d)&FileAttributes.ReparsePoint)!=0)continue;var p=Search(d,depth-1,ct);if(p is not null)return p;}
        }catch(UnauthorizedAccessException){}catch(IOException){}return null;
    }
}
public sealed class MeterService:IAsyncDisposable {
    readonly Func<CancellationToken,Task<string?>>? resolver;
    public MeterService(Func<CancellationToken,Task<string?>> resolver){this.resolver=resolver;}
    // A demo has no executable resolver, even when refresh is called directly.
    public MeterService(Snapshot demo){Snapshot=demo;state=demo.State;}
    readonly object gate=new();CancellationTokenSource? job;Task? running;int generation;bool online=true,sleeping,stopped;
    DateTimeOffset? lastAttempt;
    public Snapshot? Snapshot {get;private set;}
    MeterState state=MeterState.Loading;
    public MeterState State=>resolver is not null&&state.IsQuota()&&Snapshot is {} s&&!s.Fresh(DateTimeOffset.Now)?MeterState.Stale:state;
    public bool Busy {get;private set;}
    public TimeSpan RetryAfter {get{lock(gate)return resolver is null?TimeSpan.Zero:RefreshPolicy.RetryAfter(DateTimeOffset.Now,lastAttempt);}}
    public event Action? Changed;
    public Task Refresh(bool manual=false,bool opened=false) {
        lock(gate){if(resolver is null||stopped||!online||sleeping||Busy||!RefreshPolicy.Should(DateTimeOffset.Now,lastAttempt,Snapshot?.FetchedAt,manual,opened))return Task.CompletedTask;
            Busy=true;lastAttempt=DateTimeOffset.Now;job=new();var id=++generation;running=Read(id,job,running);Changed?.Invoke();return running;}
    }
    async Task Read(int id,CancellationTokenSource owner,Task? previous) {
        using var lifetime=owner;var ct=owner.Token;
        // Ensure assignment of the running task completes before callbacks can fire.
        await Task.Yield();
        try{
            // Cancellation invalidates results immediately, but the next read waits for cleanup.
            if(previous is not null)await previous;
            ct.ThrowIfCancellationRequested();
            // Resolve off the UI thread. Allow the 4s package probe plus 1s for lookup.
            // After timeout discard the lookup. Only this method can start its RPC.
            using var lookup=CancellationTokenSource.CreateLinkedTokenSource(ct);
            var token=lookup.Token;
            string? path;
            try{path=await Task.Run(()=>resolver!(token),token).WaitAsync(TimeSpan.FromSeconds(5));}
            catch(TimeoutException){_ =lookup.CancelAsync();throw;}
            ct.ThrowIfCancellationRequested();
            if(path is null)throw new ReaderException(MeterState.Missing);
            var snapshot=await new RpcClient().FetchAsync(path,ct);
            lock(gate){if(id!=generation||stopped)return;Snapshot=snapshot;state=snapshot.State;}
        }catch(OperationCanceledException){}catch(ReaderException e){lock(gate){if(id==generation&&!stopped)state=e.State;}}
        catch{lock(gate){if(id==generation&&!stopped)state=MeterState.Unavailable;}}
        finally{lock(gate){if(id==generation){Busy=false;job=null;}}Changed?.Invoke();}
    }
    void Cancel(){generation++;if(job is not null)_=job.CancelAsync();job=null;Busy=false;lastAttempt=null;}
    public void Network(bool available){lock(gate){if(resolver is null||stopped)return;online=available;if(!available){Cancel();state=MeterState.Offline;}}Changed?.Invoke();if(available)_=Refresh();}
    public void Sleep(){lock(gate){if(resolver is null||stopped)return;sleeping=true;Cancel();}Changed?.Invoke();}
    public void Wake(){lock(gate){if(resolver is null||stopped)return;sleeping=false;lastAttempt=null;} _=Refresh();}
    public void Reconnect(){lock(gate){if(resolver is null||stopped)return;Cancel();} _=Refresh();}
    public async ValueTask DisposeAsync(){Task? task;lock(gate){stopped=true;Cancel();task=running;}if(task is not null)try{await task.WaitAsync(TimeSpan.FromSeconds(3));}catch{}}
}
