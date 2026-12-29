using LooppixMeter.Core;
namespace LooppixMeter.Desktop;

internal sealed record QuotaNotice(string Title,string Body) {
    // The one wording for the forecast, in the panel and in notices: whole minutes, from an hour on half hours.
    public static string RunsOut(DateTimeOffset end,DateTimeOffset now){
        var minutes=Math.Max(1,Math.Ceiling((end-now).TotalMinutes));
        if(minutes<60)return I18n.Plural("forecast.minutes",minutes,("n",minutes.ToString("0",System.Globalization.CultureInfo.InvariantCulture)));
        var hours=Math.Round(minutes/30,MidpointRounding.AwayFromZero)/2;
        return I18n.Plural("forecast.hours",hours,("n",hours.ToString("0.#",System.Globalization.CultureInfo.InvariantCulture)));
    }
    public static QuotaNotice Format(IReadOnlyList<QuotaAlert> alerts,DateTimeOffset now){
        if(alerts.Count>1)return new(I18n.Plural("notice.multiTitle",alerts.Count,("n",alerts.Count)),string.Join("\n",alerts.Select(TitleFor)));
        var a=alerts.Single();
        if(a.Kind==QuotaAlertKind.Recovered)return new(TitleFor(a),I18n.T("notice.recoveredBody"));
        var body=a.Kind==QuotaAlertKind.Critical?I18n.T("notice.criticalBody"):
            a.Estimate is {} e&&e.RunsOutAt>now?I18n.F("notice.paceBody",("runsOut",RunsOut(e.RunsOutAt,now))):I18n.T("notice.watchBody");
        if(a.Window.ResetsAt is {} reset)
            body=I18n.F("notice.bodyWithReset",("body",body),("reset",I18n.FormatResetAt(reset,now,sentence:true)));
        return new(TitleFor(a),body);
    }
    static string TitleFor(QuotaAlert a){
        var w=a.Window;
        var group=a.Tool switch {
            QuotaToolId.Antigravity=>AntigravityGroups.TrayDisplayName(w.Bucket)+" ",
            QuotaToolId.Claude when ClaudeGroups.Name(w) is {} name=>name+" ",
            QuotaToolId.Codex when w.Bucket!="codex"=>w.Label+" ",
            _=>""
        };
        return a.Kind==QuotaAlertKind.Recovered
            ?I18n.F("notice.recoveredTitle",("tool",a.Tool.DisplayName()),("group",group),("period",w.Period))
            :I18n.F("notice.lowTitle",("tool",a.Tool.DisplayName()),("group",group),("period",w.Period),("percent",w.Remaining.ToString("0.#",System.Globalization.CultureInfo.InvariantCulture)));
    }
}
