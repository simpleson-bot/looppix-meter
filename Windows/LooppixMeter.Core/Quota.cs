using System.Globalization;
using System.Text.Json;
namespace LooppixMeter.Core;
public enum MeterState { Green, Yellow, Red, Loading, Login, Offline, Missing, Unavailable, Stale, UpdateRequired, Disabled, Incomplete, Paused }
public enum QuotaToolId { Codex, Antigravity, Claude }
public sealed record QuotaToolStatus(QuotaToolId Id,string Name,bool Enabled,bool Busy,MeterState State,Snapshot? Snapshot,string StatusTitle,string StatusDetail);
public static class QuotaSummary {
    public static string DisplayName(this QuotaToolId tool)=>tool.ToString();
    // Windows cuts a tray hint after 127 characters.
    public const int TrayLimit=127;
    // The whole hint. When it would be cut, the model behind Claude's limit is left out first.
    public static string TrayTip(IReadOnlyList<QuotaToolStatus> tools) {
        const string head="Looppix Meter\n";
        var full=head+TrayText(tools);
        return full.Length<=TrayLimit?full:head+TrayText(tools,false);
    }
    // One line per tool; the tray icon itself follows SelectTrayTool.
    public static string TrayText(IEnumerable<QuotaToolStatus> tools,bool models=true)=>string.Join("\n",tools.Select(t=>{
        if(t.Enabled&&t.State.IsQuota()&&t.Snapshot?.Tightest is {} w) {
            if(t.Id==QuotaToolId.Antigravity)
                return I18n.F("tray.toolQuotaGrouped",("tool",t.Name),("percent",w.Percentage),("group",AntigravityGroups.TrayDisplayName(w.Bucket)),("period",w.TrayPeriod));
            var period=t.Id==QuotaToolId.Claude&&models?ClaudeTrayTitle(w):w.TrayPeriod;
            return I18n.F("tray.toolQuota",("tool",t.Name),("percent",w.Percentage),("period",period));
        }
        return I18n.F("tray.toolStatus",("tool",t.Name),("status",t.StatusTitle));
    }));
    static string ClaudeTrayTitle(QuotaWindow w)=>w.TrayPeriod+(ClaudeGroups.Name(w) is {} name?" · "+name:"");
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
        if(tool==QuotaToolId.Claude&&state==MeterState.Unavailable)return I18n.T("quota.state.claudeUnavailable");
        if(state==MeterState.Paused)return I18n.T("quota.state.paused");
        var name=tool.DisplayName();
        return state switch {
            MeterState.Green=>I18n.T("quota.state.green"),MeterState.Yellow=>I18n.T("quota.state.yellow"),MeterState.Red=>I18n.T("quota.state.red"),MeterState.Loading=>I18n.T("quota.state.loading"),
            MeterState.Login=>I18n.F("quota.state.login",("tool",name)),MeterState.Offline=>I18n.T("quota.state.offline"),MeterState.Missing=>I18n.F("quota.state.missing",("tool",name)),
            MeterState.Stale=>I18n.T("quota.state.stale"),MeterState.UpdateRequired=>I18n.F("quota.state.updateRequired",("tool",name)),MeterState.Disabled=>I18n.T("quota.state.disabled"),MeterState.Incomplete=>I18n.T("quota.state.incomplete"),_=>I18n.T("quota.state.unavailable") };
    }
    public static string Detail(this MeterState state)=>Detail(state,QuotaToolId.Codex);
    public static string Detail(this MeterState state,QuotaToolId tool) {
        if(tool==QuotaToolId.Claude)return state switch {
            MeterState.Login=>I18n.T("quota.detail.claude.login"),
            MeterState.Missing=>I18n.T("quota.detail.claude.missing"),
            MeterState.Disabled=>I18n.T("quota.detail.claude.disabled"),
            MeterState.Loading=>I18n.T("quota.detail.claude.loading"),
            MeterState.Paused=>I18n.T("quota.detail.claude.paused"),
            MeterState.Incomplete=>I18n.T("quota.detail.claude.incomplete"),
            MeterState.Unavailable=>I18n.T("quota.detail.claude.unavailable"),
            _=>Detail(state,QuotaToolId.Codex) };
        if(tool==QuotaToolId.Antigravity) return state switch {
            MeterState.Login=>I18n.T("quota.detail.agy.login"),MeterState.Offline=>I18n.T("quota.detail.agy.offline"),
            MeterState.Missing=>I18n.T("quota.detail.agy.missing"),MeterState.UpdateRequired=>I18n.T("quota.detail.agy.updateRequired"),
            MeterState.Disabled=>I18n.T("quota.detail.agy.disabled"),MeterState.Stale=>I18n.T("quota.detail.agy.stale"),
            MeterState.Incomplete=>I18n.T("quota.detail.agy.incomplete"),
            MeterState.Loading=>I18n.T("quota.detail.agy.loading"),_=>I18n.T("quota.detail.agy.unavailable") };
        return state switch {
            MeterState.Login=>I18n.T("quota.detail.codex.login"),MeterState.Offline=>I18n.T("quota.detail.codex.offline"),MeterState.Missing=>I18n.T("quota.detail.codex.missing"),
            MeterState.UpdateRequired=>I18n.T("quota.detail.codex.updateRequired"),MeterState.Disabled=>I18n.T("quota.detail.codex.disabled"),
            MeterState.Incomplete=>I18n.T("quota.detail.codex.incomplete"),
            MeterState.Stale=>I18n.T("quota.detail.codex.stale"),MeterState.Loading=>I18n.T("quota.detail.codex.loading"),_=>I18n.T("quota.detail.codex.unavailable") };
    }
}
public record QuotaWindow(string Id,string Bucket,string Label,double Remaining,double? Minutes,DateTimeOffset? ResetsAt) {
    public string Percentage=>Remaining.ToString("F1",CultureInfo.InvariantCulture)+"%";
    public string Period => Minutes switch {
        null=>I18n.T("quota.period.unknown"),
        10080=>I18n.T("quota.period.weekly"),
        double m when m%1440==0=>I18n.Plural("quota.period.days",m/1440,("n",(m/1440).ToString("0",CultureInfo.InvariantCulture))),
        double m when m%60==0=>I18n.Plural("quota.period.hours",m/60,("n",(m/60).ToString("0",CultureInfo.InvariantCulture))),
        double m=>I18n.Plural("quota.period.minutes",m,("n",m.ToString("0",CultureInfo.InvariantCulture)))
    };
    public string TrayPeriod => Minutes switch {
        null=>I18n.T("tray.period.unknown"),
        10080=>I18n.T("tray.period.weekly"),
        double m when m%1440==0=>I18n.F("tray.period.days",("n",(m/1440).ToString("0",CultureInfo.InvariantCulture))),
        double m when m%60==0=>I18n.F("tray.period.hours",("n",(m/60).ToString("0",CultureInfo.InvariantCulture))),
        double m=>I18n.F("tray.period.minutes",("n",m.ToString("0",CultureInfo.InvariantCulture)))
    };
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
