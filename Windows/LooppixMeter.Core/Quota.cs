using System.Globalization;
using System.Text.Json;
namespace LooppixMeter.Core;
public enum MeterState { Green, Yellow, Red, Loading, Login, Offline, Missing, Unavailable, Stale, UpdateRequired, Disabled, Incomplete, Paused }
public enum QuotaToolId { Codex, Antigravity, Claude }
public sealed record QuotaToolStatus(QuotaToolId Id,string Name,bool Enabled,bool Busy,MeterState State,Snapshot? Snapshot,string StatusTitle,string StatusDetail);
public static class QuotaSummary {
    public static string DisplayName(this QuotaToolId tool)=>tool.ToString();
    // One line per tool; the tray icon itself follows SelectTrayTool.
    public static string TrayText(IEnumerable<QuotaToolStatus> tools)=>string.Join("\n",tools.Select(t=>t.Name+"："+(
        t.Enabled&&t.State.IsQuota()&&t.Snapshot?.Tightest is {} w
            ?w.Percentage+" 剩余 · "+(t.Id==QuotaToolId.Antigravity?AntigravityGroups.DisplayName(w.Bucket)+" · ":"")+(t.Id==QuotaToolId.Claude?ClaudeGroups.Title(w):w.Period)
            :t.StatusTitle)));
    // Equal remainders are settled by this fixed order, not by the order the tools are shown in.
    static int TieRank(QuotaToolId tool)=>tool switch{QuotaToolId.Codex=>0,QuotaToolId.Claude=>1,_=>2};
    public static QuotaToolStatus? SelectTrayTool(IEnumerable<QuotaToolStatus> tools)=>
        tools.Where(t=>t.Enabled&&t.State.IsQuota()&&t.Snapshot?.Tightest is not null).OrderBy(t=>t.Snapshot!.Tightest!.Remaining).ThenBy(t=>TieRank(t.Id)).FirstOrDefault();
    public static MeterState TrayState(IEnumerable<QuotaToolStatus> tools)=>SelectTrayTool(tools)?.State??MeterState.Unavailable;
}
public static class States {
    public static MeterState FromRemaining(double value) => value > 65 ? MeterState.Green : value >= 35 ? MeterState.Yellow : MeterState.Red;
    public static bool IsQuota(this MeterState state) => state is MeterState.Green or MeterState.Yellow or MeterState.Red;
    public static string Title(this MeterState state) => Title(state,QuotaToolId.Codex);
    public static string Title(this MeterState state,QuotaToolId tool) {
        if(tool==QuotaToolId.Claude&&state==MeterState.Unavailable)return "暂时读不到";
        if(state==MeterState.Paused)return "已暂停自动读取";
        var spaced=" "+tool.DisplayName();
        return state switch {
            MeterState.Green=>"额度充足",MeterState.Yellow=>"留意用量",MeterState.Red=>"额度偏低",MeterState.Loading=>"正在连接",
            MeterState.Login=>"请先登录"+spaced,MeterState.Offline=>"当前没有网络",MeterState.Missing=>"未找到"+spaced,
            MeterState.Stale=>"等待更新额度",MeterState.UpdateRequired=>"需要更新"+spaced,MeterState.Disabled=>"已关闭",MeterState.Incomplete=>"额度资料不全",_=>"暂时无法读取额度" };
    }
    public static string Detail(this MeterState state)=>Detail(state,QuotaToolId.Codex);
    public static string Detail(this MeterState state,QuotaToolId tool) {
        if(tool==QuotaToolId.Claude)return state switch {
            MeterState.Login=>"请先在 Claude Code 登录，再刷新。",
            MeterState.Missing=>"没有找到 Claude Code。请到设置里重新选择 claude.exe，或恢复自动查找。",
            MeterState.Disabled=>"已关闭 Claude 额度读取和本机 Token 统计。",
            MeterState.Loading=>"正在读取本机 Claude 的额度。",
            MeterState.Paused=>"上次读取时，Claude Code 报告了对话轮次或费用，可能会消耗额度，所以先停了。要恢复，点面板右上角的 ↻，或到设置里把“读取 Claude 额度”关掉再打开。",
            MeterState.Incomplete=>"只读到一部分额度，下面是已读到的。请稍后刷新核对。",
            MeterState.Unavailable=>"请检查 Claude Code 和它的配置文件夹（.claude），稍后再刷新。",
            _=>Detail(state,QuotaToolId.Codex) };
        if(tool==QuotaToolId.Antigravity) return state switch {
            MeterState.Login=>"请在终端运行 agy login，登录后再刷新。",MeterState.Offline=>"网络恢复后会自动刷新。",
            MeterState.Missing=>"请先安装 Antigravity 命令行工具；已安装的话，在设置里选择 agy.exe。",MeterState.UpdateRequired=>"请将 agy 更新至 1.5.22 及以上版本。",
            MeterState.Disabled=>"已在设置中关闭 Antigravity 额度读取。",MeterState.Stale=>"这是之前的数据，点 ↻ 重新读取。",
            MeterState.Incomplete=>"部分额度窗口无法识别，已仅显示有效项；请稍后刷新核对。",
            MeterState.Loading=>"正在读取本机 Antigravity 的额度。",_=>"请稍后再刷新。若未登录，请先在终端运行 agy login。" };
        return state switch {
            MeterState.Login=>"打开 Codex，使用 ChatGPT 账号登录后重试。",MeterState.Offline=>"网络恢复后会自动刷新。",MeterState.Missing=>"已安装？请在设置中选择 Codex 可执行文件。",
            MeterState.UpdateRequired=>"请更新 Codex 后重试。",MeterState.Disabled=>"已关闭 Codex 额度读取。",
            MeterState.Incomplete=>"部分额度窗口无法识别，请稍后刷新核对。",
            MeterState.Stale=>"这是之前的数据，点 ↻ 重新读取。",MeterState.Loading=>"正在读取本机 Codex 的额度。",_=>"请确认 Codex 已登录 ChatGPT，稍后重试。" };
    }
}
public record QuotaWindow(string Id,string Bucket,string Label,double Remaining,double? Minutes,DateTimeOffset? ResetsAt) {
    public string Percentage=>Remaining.ToString("F1",CultureInfo.InvariantCulture)+"%";
    public string Period => Minutes switch {null=>"额度周期未提供",10080=>"每周额度",var m when m%1440==0=>$"{m/1440:0} 天额度",var m when m%60==0=>$"{m/60:0} 小时额度",var m=>$"{m:0} 分钟额度"};
}
public record ResetCredits(int? Count,List<DateTimeOffset?> Expirations);
public record Snapshot(List<QuotaWindow> Windows,DateTimeOffset FetchedAt,bool Unknown,ResetCredits? Resets,bool Incomplete=false) {
    public QuotaWindow? Tightest=>Windows.MinBy(x=>x.Remaining);
    public MeterState State {
        get {
            if(Unknown||Tightest is not {} w)return MeterState.Unavailable;
            var s=States.FromRemaining(w.Remaining);
            return Incomplete&&s==MeterState.Green?MeterState.Incomplete:s;
        }
    }
    public bool Fresh(DateTimeOffset now)=>now>=FetchedAt && now-FetchedAt<TimeSpan.FromMinutes(10);
}
public static class Json {
    public static JsonElement Get(this JsonElement e,string key)=>e.ValueKind==JsonValueKind.Object&&e.TryGetProperty(key,out var v)?v:default;
    public static string? Str(this JsonElement e)=>e.ValueKind==JsonValueKind.String?e.GetString():null;
    public static double? Num(this JsonElement e)=>e.ValueKind==JsonValueKind.Number&&e.TryGetDouble(out var n)&&double.IsFinite(n)?n:null;
    public static DateTimeOffset? Date(this JsonElement e) {
        if(e.Num() is {} n && n>=-62135596800 && n<=253402300799)return DateTimeOffset.UnixEpoch.AddSeconds(n);
        return e.Str() is {} s&&DateTimeOffset.TryParse(s,CultureInfo.InvariantCulture,DateTimeStyles.AssumeUniversal,out var d)?d:null;
    }
}
public static class QuotaParser {
    public static Snapshot Parse(JsonElement root,DateTimeOffset? time=null) {
        var now=time??DateTimeOffset.Now;var buckets=root.Get("rateLimitsByLimitId");var windows=new List<QuotaWindow>();bool unknown=false;
        var entries=new List<(string,JsonElement)>();
        if(buckets.ValueKind==JsonValueKind.Object&&buckets.EnumerateObject().Any())entries.AddRange(buckets.EnumerateObject().Select(x=>(x.Name,x.Value)));
        else if(root.Get("rateLimits") is {ValueKind:JsonValueKind.Object} legacy)entries.Add((legacy.Get("limitId").Str()??"codex",legacy));
        foreach(var (id,bucket) in entries.OrderBy(x=>x.Item1,StringComparer.Ordinal)) {
            if(bucket.ValueKind!=JsonValueKind.Object){unknown=true;continue;}
            var label=bucket.Get("limitName").Str();if(string.IsNullOrEmpty(label))label=id=="codex"?"Codex":id;
            foreach(var slot in new[]{"primary","secondary"}) {
                var w=bucket.Get(slot);if(w.ValueKind is JsonValueKind.Null or JsonValueKind.Undefined)continue;
                if(w.Get("usedPercent").Num() is not {} used){unknown=true;continue;}
                var minutes=w.Get("windowDurationMins").Num();if(!(minutes>0&&minutes<10_000_000))minutes=null;
                var reset=w.Get("resetsAt").Num()>0?w.Get("resetsAt").Date():null;
                windows.Add(new(id+":"+slot,id,label!,Math.Clamp(100-used,0,100),minutes,reset));
            }
        }
        ResetCredits? credits=null;var c=root.Get("rateLimitResetCredits");
        if(c.ValueKind==JsonValueKind.Object) {
            var n=c.Get("availableCount").Num();int? count=n is >=0 and <=1_000_000 && Math.Truncate(n.Value)==n?(int)n.Value:null;
            var expirations=new List<DateTimeOffset?>();
            if(c.Get("credits") is {ValueKind:JsonValueKind.Array} list)foreach(var item in list.EnumerateArray())
                if(item.Get("status").Str()=="available"&&item.Get("resetType").Str()=="codexRateLimits")expirations.Add(item.Get("expiresAt").Num()>0?item.Get("expiresAt").Date():null);
            credits=new(count,expirations);
        }
        return new(windows,now,unknown,credits);
    }
}
public static class RefreshPolicy {
    static readonly TimeSpan Floor=TimeSpan.FromSeconds(15);
    // How long a read by hand is still held back.
    public static TimeSpan RetryAfter(DateTimeOffset now,DateTimeOffset? attempt)=>attempt is {} a&&now>=a&&now-a<Floor?Floor-(now-a):TimeSpan.Zero;
    public static TimeSpan BackoffInterval(int consecutiveFailures)=>consecutiveFailures switch {
        <=0=>TimeSpan.FromMinutes(5),
        1=>TimeSpan.FromMinutes(10),
        2=>TimeSpan.FromMinutes(20),
        _=>TimeSpan.FromMinutes(30)
    };
    public static bool Should(DateTimeOffset now,DateTimeOffset? attempt,DateTimeOffset? fetched,bool manual=false,bool opened=false) {
        if(RetryAfter(now,attempt)>TimeSpan.Zero)return false;
        if(manual)return true;
        if(opened)return fetched is not {} f||now<f||now-f>=TimeSpan.FromMinutes(1);
        return attempt is not {} last||now<last||now-last>=TimeSpan.FromMinutes(5);
    }
    public static bool ShouldWithBackoff(DateTimeOffset now,DateTimeOffset? attempt,DateTimeOffset? fetched,int consecutiveFailures,bool manual=false,bool opened=false,bool signedOut=false) {
        if(RetryAfter(now,attempt)>TimeSpan.Zero)return false;
        if(manual)return true;
        // Signing in happens elsewhere; opening the panel afterwards is the moment to look again.
        if(opened&&signedOut)return attempt is not {} tried||now<tried||now-tried>=TimeSpan.FromMinutes(1);
        if(consecutiveFailures>0)return attempt is not {} last||now<last||now-last>=BackoffInterval(consecutiveFailures);
        return Should(now,attempt,fetched,manual:false,opened:opened);
    }
}
