using System.Text.RegularExpressions;
namespace LooppixMeter.Core;
// Orca sends its workers a long standing introduction with the actual task below a line "=== TASK ===". Only the opening
// words and that line are relied on; everything in between may change.
public static partial class OrcaTask {
    // Stored sentinel in index caches when the task itself is not in the record; never localized in storage.
    public const string Unknown="Orca 任务";
    // Display label for Unknown, kept separate from the stored sentinel.
    public static string UnknownTitle=>I18n.T("usage.orcaUnknown");
    public static bool IsUnknown(string? text)=>string.Equals(text,Unknown,StringComparison.Ordinal);
    [GeneratedRegex(@"\A\s*You are\b[^\n]{0,40}\bOrca\b",RegexOptions.IgnoreCase|RegexOptions.CultureInvariant)] private static partial Regex Opening();
    [GeneratedRegex(@"^[ \t]*=+[ \t]*TASK[ \t]*=+[ \t]*\r?$",RegexOptions.Multiline|RegexOptions.CultureInvariant)] private static partial Regex Marker();
    public static bool Is(string? text)=>text is not null&&Opening().IsMatch(text);
    // Null when nothing follows, for example because the text was cut off before. The task may quote such a line itself, so the first counts.
    public static string? Body(string text)=>Marker().Match(text) is {Success:true} m&&text[(m.Index+m.Length)..].Trim() is {Length:>0} body?body:null;
    public static string Title(DateTimeOffset at)=>I18n.F("usage.orcaTitle",("label",UnknownTitle),("time",I18n.FormatMonthDayTime(at)));
    [GeneratedRegex(@"^[ \t]*## (?:My request:|我的请求：)",RegexOptions.Multiline|RegexOptions.CultureInvariant)] private static partial Regex Heading();
    // What was sent, without the context and the heading around it, or null when it does not come from Orca. Only the first
    // heading can be around it; later ones belong to the task.
    internal static string? Sent(string raw){
        var text=Instruction.WithoutContext(raw);
        if(Is(text))return text;
        return Heading().Match(text) is {Success:true} m&&text[(m.Index+m.Length)..] is var inner&&Is(inner)?inner:null;
    }
    // A task may start with such a heading of its own; one that is only mentioned further down stays.
    internal static string WithoutHeading(string task)=>Heading().Match(task) is {Success:true} m&&task[..m.Index].Trim().Length==0?task[(m.Index+m.Length)..]:task;
}
