using System.Diagnostics;
using System.Text;
namespace LooppixMeter.Core;

internal static class QuotaProcess {
    const int MaxErrorBytes=64*1024;
    internal static async Task<(int ExitCode,string Stdout,string Stderr)> RunProcessAsync(
        string path,
        IReadOnlyList<string> args,
        CancellationToken callerCancellation,
        CancellationToken parentToken,
        TimeSpan timeout,
        int maxStdoutBytes,Action<ProcessStartInfo> configure,Func<ReadOnlySpan<byte>,bool>? shouldPause=null) {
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
        configure(start);
        using var process=new Process{StartInfo=start};
        using var output=new MemoryStream();
        using var error=new MemoryStream();
        bool Pause()=>shouldPause!=null&&(shouldPause(output.GetBuffer().AsSpan(0,(int)output.Length))||
            shouldPause(error.GetBuffer().AsSpan(0,(int)error.Length)));
        try {
            token.ThrowIfCancellationRequested();
            if(!process.Start())throw new ReaderException(MeterState.Unavailable);
            try{process.StandardInput.Close();}catch{}
            using var cancelReg=token.Register(()=>Kill(process));
            using var job=WindowsJob.Attach(process);
            var stdoutTask=ReadBoundedAsync(process.StandardOutput.BaseStream,output,maxStdoutBytes,token,()=>Kill(process));
            var stderrTask=ReadBoundedAsync(process.StandardError.BaseStream,error,MaxErrorBytes,token,null,truncate:true);
            await Task.WhenAll(stdoutTask,stderrTask);
            await process.WaitForExitAsync(token);
            token.ThrowIfCancellationRequested();
            if(Pause())throw new ReaderException(MeterState.Paused);
            return (process.ExitCode,stdoutTask.Result,stderrTask.Result);
        }catch(Exception e) when(e is not ReaderException{State:MeterState.Paused}&&Pause()){
            // Both readers have stopped. A known charge takes priority over cancellation and overflow.
            throw new ReaderException(MeterState.Paused);
        }catch(Exception e) when(e is not OperationCanceledException and not ReaderException{State:MeterState.Paused}&&callerCancellation.IsCancellationRequested) {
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

    static async Task<string> ReadBoundedAsync(Stream stream,MemoryStream output,int maxBytes,CancellationToken ct,Action? onOverflow,bool truncate=false) {
        var buffer=new byte[8192];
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
                output.Write(buffer,0,n); // Include the chunk that triggered the limit in the safety check.
                onOverflow?.Invoke();
                throw new ReaderException(MeterState.Unavailable);
            }
            output.Write(buffer,0,n);
        }
        return Encoding.UTF8.GetString(output.GetBuffer(),0,(int)output.Length);
    }

    static void Kill(Process p){try{if(!p.HasExited)p.Kill(entireProcessTree:true);}catch{}}
}

public abstract class CliQuotaService:IAsyncDisposable {
    readonly Func<CancellationToken,Task<string?>>? resolver;
    readonly Func<string,CancellationToken,Task<Snapshot>>? fetcher;
    readonly Func<DateTimeOffset> clock;
    readonly QuotaToolId tool;
    bool paused;
    public bool Paused {get{lock(gate)return paused;}}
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
    public TimeSpan RetryAfter {get{lock(gate)return resolver is null?TimeSpan.Zero:RefreshPolicy.RetryAfter(clock(),lastAttempt);}}
    public int ConsecutiveFailures {get{lock(gate)return consecutiveFailures;}}
    public MeterState State {
        get {
            lock(gate) {
                if(!enabled)return MeterState.Disabled;
                if(paused)return MeterState.Paused;
                if(resolver is not null&&(state.IsQuota()||state==MeterState.Incomplete)&&Snapshot is {} s&&!s.Fresh(clock()))return MeterState.Stale;
                return state;
            }
        }
    }
    public event Action? Changed;

    protected CliQuotaService(QuotaToolId tool,
        Func<CancellationToken,Task<string?>> resolver,
        Func<string,CancellationToken,Task<Snapshot>> fetcher,
        bool enabled=true,
        Func<DateTimeOffset>? clock=null,bool paused=false) {
        this.tool=tool;this.paused=paused;
        this.resolver=resolver;
        this.fetcher=fetcher;
        this.enabled=enabled;
        this.clock=clock??(()=>DateTimeOffset.Now);
        state=enabled?MeterState.Loading:MeterState.Disabled;
    }

    // Preview/testing constructor: never launches a CLI. A given state is shown as it is.
    readonly MeterState demoState;
    protected CliQuotaService(QuotaToolId tool,Snapshot? demo,bool enabled=true,MeterState? shown=null) {
        this.tool=tool;
        this.clock=()=>DateTimeOffset.Now;
        this.enabled=enabled;
        Snapshot=demo;
        demoState=shown??demo?.State??MeterState.Missing;
        state=!enabled?MeterState.Disabled:demoState;
    }

    public QuotaToolStatus Status {
        get {
            var s=State;
            return new QuotaToolStatus(tool,tool.DisplayName(),Enabled,Busy,s,Snapshot,s.Title(tool),s.Detail(tool));
        }
    }

    public Task Refresh(bool manual=false,bool opened=false) {
        lock(gate) {
            if(resolver is null||stopped||!enabled||!online||sleeping||awaitingPath||Busy||paused&&!manual)return Task.CompletedTask;
            var now=clock();
            if(!RefreshPolicy.ShouldWithBackoff(now,lastAttempt,Snapshot?.FetchedAt,consecutiveFailures,manual,opened,state==MeterState.Login))return Task.CompletedTask;
            Busy=true;
            lastAttempt=now;
            job=new();
            var id=++generation;
            running=Read(id,job,running,manual&&paused);
            Changed?.Invoke();
            return running;
        }
    }

    async Task Read(int id,CancellationTokenSource owner,Task? previous,bool retryPaused) {
        using var lifetime=owner;
        var ct=owner.Token;
        await Task.Yield();
        try {
            if(previous is not null)await previous;
            ct.ThrowIfCancellationRequested();
            using var lookup=CancellationTokenSource.CreateLinkedTokenSource(ct);
            var lookupToken=lookup.Token;
            if(Paused&&!retryPaused)throw new ReaderException(MeterState.Paused);
            string? path;
            try{path=await Task.Run(()=>resolver!(lookupToken),lookupToken).WaitAsync(TimeSpan.FromSeconds(5));}
            catch(TimeoutException){_=lookup.CancelAsync();throw;}
            ct.ThrowIfCancellationRequested();
            if(path is null)throw new ReaderException(MeterState.Missing);
            var snapshot=await fetcher!(path,ct);
            lock(gate) {
                if(id!=generation||stopped||!enabled)return;
                if(retryPaused&&(snapshot.State.IsQuota()||snapshot.State==MeterState.Incomplete))paused=false;
                Snapshot=snapshot;
                state=snapshot.State;
                consecutiveFailures=snapshot.State.IsQuota()||snapshot.State==MeterState.Incomplete?0:Math.Min(consecutiveFailures+1,100);
            }
        }catch(OperationCanceledException) {}
        catch(ReaderException e) {
            lock(gate) {
                // Even a response racing a suspend or a path change can signal a paid turn.
                if(e.State==MeterState.Paused){paused=true;Snapshot=null;}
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

    public void SetEnabled(bool value,bool userAction=true) {
        bool trigger=false,retryPaused;
        lock(gate) {
            if(stopped||enabled==value&&!awaitingPath)return;
            retryPaused=!enabled&&value&&userAction&&paused;
            enabled=value;awaitingPath=false;
            if(!enabled) {
                CancelLocked();
                state=MeterState.Disabled;
            }else {
                CancelLocked();
                consecutiveFailures=0;
                state=resolver is null?demoState:online?MeterState.Loading:MeterState.Offline;
                trigger=resolver is not null&&online&&!sleeping;
            }
        }
        Changed?.Invoke();
        if(trigger)_=Refresh(manual:retryPaused);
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
