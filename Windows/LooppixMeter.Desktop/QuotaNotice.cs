using LooppixMeter.Core;
namespace LooppixMeter.Desktop;

internal sealed record QuotaNotice(string Title,string Body) {
    public static QuotaNotice Format(IReadOnlyList<QuotaAlert> alerts,DateTimeOffset now){
        if(alerts.Count>1)return new($"有 {alerts.Count} 条额度提醒",string.Join("\n",alerts.Select(TitleFor)));
        var a=alerts.Single();
        if(a.Kind==QuotaAlertKind.Recovered)return new(TitleFor(a),"现在可以继续用了。");
        var body=a.Kind==QuotaAlertKind.Critical?"快用完了。":
            a.Estimate is {} e&&e.RunsOutAt>now?$"照现在的速度，约 {Math.Ceiling((e.RunsOutAt-now).TotalMinutes):0} 分钟后用完。":"请留意剩余额度。";
        if(a.Window.ResetsAt is {} reset){
            var local=reset.ToLocalTime();
            body+=local.ToString(local.Date==now.LocalDateTime.Date?"今天 HH:mm":"M月d日 HH:mm")+" 重置。";
        }
        return new(TitleFor(a),body);
    }
    static string TitleFor(QuotaAlert a){
        var w=a.Window;
        var group=a.Tool switch {
            QuotaToolId.Antigravity=>AntigravityGroups.DisplayName(w.Bucket)+" ",
            QuotaToolId.Claude when w.Minutes==10080&&w.Bucket!="all models"=>w.Bucket+" ",
            QuotaToolId.Codex when w.Bucket!="codex"=>w.Label+" ",
            _=>""
        };
        return $"{a.Tool.DisplayName()} {group}{w.Period}"+(a.Kind==QuotaAlertKind.Recovered?"已恢复":$"剩 {w.Remaining:0.#}%");
    }
}
