namespace LooppixMeter.Core;
// Which page comes first while the user has not picked one. Codex, unless it cannot be found and another tool can.
public static class FirstTool {
    static readonly QuotaToolId[] Order=[QuotaToolId.Claude,QuotaToolId.Antigravity,QuotaToolId.Codex];
    public static bool Found(QuotaToolStatus t)=>t.Enabled&&t.State is not (MeterState.Missing or MeterState.Disabled);
    // Null while something is still being looked for, and when there is nothing at all.
    public static QuotaToolId? Pick(IEnumerable<QuotaToolStatus> tools,bool searching){
        var all=tools.ToArray();var codex=all.First(t=>t.Id==QuotaToolId.Codex);
        if(codex.State==MeterState.Loading)return null;
        if(codex.State!=MeterState.Missing)return QuotaToolId.Codex;
        if(searching)return null;
        // A tool that needs signing in first, or whose reads are paused, only comes up when no other works.
        var found=all.Where(Found).OrderBy(t=>t.State is MeterState.Login or MeterState.UpdateRequired or MeterState.Unavailable or MeterState.Paused?1:0).ThenBy(t=>Array.IndexOf(Order,t.Id)).ToArray();
        return found.Length>0?found[0].Id:null;
    }
}
