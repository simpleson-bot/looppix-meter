using LooppixMeter.Core;
namespace LooppixMeter.Desktop;
// Which tools have a page, which one is on show, and how long until the next read by hand.
public sealed partial class MeterController {
    internal bool AntigravitySearching {get;private set;}
    // Never switched by the user and not there: something else than switched off.
    internal bool AntigravityUnfound=>Prefs.AntigravityEnabled is null&&(!Antigravity.Enabled||Antigravity.State==MeterState.Missing);
    // The controller already leaves out Claude while it has no page of its own.
    internal QuotaToolStatus[] Pages=>Tools.Where(t=>t.Id!=QuotaToolId.Antigravity||t.Enabled&&t.State!=MeterState.Missing).ToArray();
    internal IEnumerable<QuotaToolStatus> TrayTools=>Tools.Where(t=>t.Id!=QuotaToolId.Antigravity||!AntigravityUnfound);
    // A lookup overtaken by the user's own switch never reports back.
    bool Searching=>Prefs.ClaudeEnabled is null&&ClaudeSearching||Prefs.AntigravityEnabled is null&&AntigravitySearching;
    // Picked once and then kept, so that the page does not change under the user's eyes. Never saved.
    QuotaToolId? automatic;
    // Before ToolChosen was saved, any page but Codex could only come from a click.
    bool ToolChosen=>Prefs.ToolChosen||Prefs.SelectedTool!="codex";
    internal QuotaToolId ShownTool{get{
        var pages=Pages;var chosen=Prefs.SelectedTool switch{"antigravity"=>QuotaToolId.Antigravity,"claude"=>QuotaToolId.Claude,_=>QuotaToolId.Codex};
        if(ToolChosen&&pages.Any(t=>t.Id==chosen))return chosen;
        if(automatic is not {} kept||!pages.Any(t=>t.Id==kept&&t.State!=MeterState.Missing))automatic=FirstTool.Pick(pages,Searching);
        return automatic??QuotaToolId.Codex;
    }}
    internal void ChooseTool(QuotaToolId tool){
        Prefs.SelectedTool=tool switch{QuotaToolId.Antigravity=>"antigravity",QuotaToolId.Claude=>"claude",_=>"codex"};Prefs.ToolChosen=true;Save();
    }
    // Antigravity keeps no records; Codex stands in for it, or Claude where there is nothing of Codex.
    internal QuotaToolId AnalysisTool=>ShownTool switch{
        QuotaToolId.Antigravity when ClaudeVisible&&Service.State==MeterState.Missing&&Usage.Files==0=>QuotaToolId.Claude,
        QuotaToolId.Antigravity=>QuotaToolId.Codex,var shown=>shown};
    // Codex is missing and so is everything else. A tool the user switched off is no reason to ask for it.
    bool OnlyMissing=>Service.State==MeterState.Missing&&Prefs.ClaudeEnabled!=false&&Prefs.AntigravityEnabled!=false&&!Pages.Any(FirstTool.Found);
    internal bool NothingFound=>OnlyMissing&&!Searching;
    internal bool StillLooking=>OnlyMissing&&Searching;
    internal const string NothingFoundText="还没有找到 Claude Code、Antigravity 或 Codex，装好任意一个就能用";
    // Whole seconds until ↻ does something again; the preview, which reads nothing, takes them from DemoWait.
    internal Func<QuotaToolId,int>? DemoWait;
    internal int RefreshWait(QuotaToolId tool)=>DemoWait?.Invoke(tool)??(int)Math.Ceiling((tool switch{
        QuotaToolId.Claude=>Claude.RetryAfter,QuotaToolId.Antigravity=>Antigravity.RetryAfter,_=>Service.RetryAfter}).TotalSeconds);
    // The same three signs of missing figures as in the analysis window.
    internal bool CodexUsageIncomplete(int days)=>Usage.Unreadable>0||Usage.Skipped>0||UsageSummary.Filter(Usage.Tasks,days,DateTimeOffset.Now).Any(t=>t.Partial);
}
