using LooppixMeter.Core;

namespace LooppixMeter.Desktop;

public sealed record ClaudeUsageState(ClaudeUsageResult? Result=null,bool Busy=false,DateTimeOffset? IndexedAt=null){
    public bool Empty=>Result is {Messages:0,Incomplete:false};
    public bool Incomplete=>Result?.Incomplete==true;
}

// Independent from quota reads and the Codex index. A large first scan must not delay either.
internal sealed class ClaudeUsageMonitor(Action changed,string cachePath) {
    readonly object gate=new();
    string? home;
    CancellationTokenSource? active;
    Task worker=Task.CompletedTask;
    volatile ClaudeUsageState state=new();
    public ClaudeUsageState State=>state;

    public Task Select(string? directory,Func<bool>? stillCurrent=null){
        lock(gate){
            if(home==directory||stillCurrent?.Invoke()==false)return worker;
            active?.Cancel();
            active=null;
            home=directory;
            state=new(Busy:directory!=null);
            if(directory!=null){
                var source=active=new();
                var previous=worker;
                worker=Task.Run(async ()=>{
                    // Only one writer may replace the shared cache, even on a rapid A -> B -> A switch.
                    using(source){
                        await previous.ConfigureAwait(false);
                        await Run(directory,source.Token).ConfigureAwait(false);
                    }
                });
            }
            return worker;
        }
    }

    async Task Run(string directory,CancellationToken ct){
        var index=new ClaudeUsageIndex(directory,cachePath);
        string? previousRoot=null;
        try{
            while(!ct.IsCancellationRequested){
                var root=ClaudeUsageIndex.ResolveProjects(directory);
                if(!string.Equals(previousRoot,root,StringComparison.OrdinalIgnoreCase)){
                    lock(gate){
                        if(ct.IsCancellationRequested)return;
                        state=new(Busy:true);
                    }
                    changed();
                    previousRoot=root;
                }
                ClaudeUsageResult result;
                try{result=index.ScanRoot(root,ct);}
                catch(Exception e) when(e is IOException or UnauthorizedAccessException or ArgumentException){
                    result=new([],0,0,1,0);
                }
                ct.ThrowIfCancellationRequested();
                if(!string.Equals(root,ClaudeUsageIndex.ResolveProjects(directory),StringComparison.OrdinalIgnoreCase))continue;
                bool notify;
                lock(gate){
                    if(ct.IsCancellationRequested)return;
                    var old=state.Result;
                    notify=state.Busy||old==null||result.Files!=old.Files||result.Skipped!=old.Skipped||
                        result.Unreadable!=old.Unreadable||!ReferenceEquals(result.Rows,old.Rows)&&!result.Rows.SequenceEqual(old.Rows);
                    if(notify)state=new(result,false,DateTimeOffset.Now);
                }
                if(notify)changed();
                await Task.Delay(5000,ct).ConfigureAwait(false);
            }
        }catch(OperationCanceledException) when(ct.IsCancellationRequested){}
        finally{
            using var deadline=new CancellationTokenSource(TimeSpan.FromSeconds(3));
            try{index.Flush(deadline.Token);}catch(OperationCanceledException){}
        }
    }
}

public sealed partial class MeterController {
    volatile ClaudeUsageMonitor? claudeIndex;
    int usageGeneration;
    // The preview reads no records; its made-up ones follow the switch like real ones.
    internal ClaudeUsageState? DemoClaudeUsage;
    public ClaudeUsageState ClaudeUsage=>DemoClaudeUsage is {} demo?Claude.Enabled?demo:new():claudeIndex?.State??new();
    // Why there is nothing of Claude to show, in the same words everywhere. Null when these days have figures.
    internal string? ClaudeUsageGap(ClaudeUsageState usage,int days,DateTimeOffset now){
        if(!Claude.Enabled)return Prefs.ClaudeEnabled==false?I18n.T("usage.claude.off"):ClaudeSearching?I18n.T("usage.claude.searching"):I18n.T("usage.claude.notFound");
        if(usage.Result is not {} result)return I18n.T("usage.claude.indexing");
        if(result.Messages==0)return result.Incomplete?I18n.T("usage.claude.unreadable"):I18n.T("usage.claude.noLogs");
        if(ClaudeUsageSummary.Sum(ClaudeUsageSummary.Filter(result.Rows,days,now)).Total>0)return null;
        return days switch{0=>I18n.T("usage.claude.noUsageAll"),1=>I18n.T("usage.claude.noUsageToday"),_=>I18n.Plural("usage.claude.noUsageDays",days,("n",days))};
    }
    void SyncClaudeUsage(){
        if(claudeIndex is null)return;
        // Claude.Changed can arrive from a CLI thread while the user switches directories.
        // Do not take the service's Enabled lock inside our selection lock.
        var version=Interlocked.Increment(ref usageGeneration);
        var directory=Claude.Enabled&&!sleeping?ClaudeUsageIndex.ConfigDirectory(Prefs.ClaudeConfigDir):null;
        _=claudeIndex.Select(directory,()=>version==Volatile.Read(ref usageGeneration)&&!stopping.IsCancellationRequested);
    }
    internal void StartClaudeUsage(string cachePath){
        claudeIndex=new(Notify,cachePath);
        SyncClaudeUsage();
    }
}
