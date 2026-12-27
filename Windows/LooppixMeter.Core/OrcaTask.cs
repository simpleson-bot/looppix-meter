using System.Text.RegularExpressions;
namespace LooppixMeter.Core;
// Orca sends its workers a long standing introduction with the actual task below a line "=== TASK ===". Only the opening
// words and that line are relied on; everything in between may change.
public static partial class OrcaTask {
    // Stands in when the task itself is not in the record; whoever shows it adds the time.
    public const string Unknown="Orca 任务";
    [GeneratedRegex(@"\A\s*You are\b[^\n]{0,40}\bOrca\b",RegexOptions.IgnoreCase|RegexOptions.CultureInvariant)] private static partial Regex Opening();
    [GeneratedRegex(@"^[ \t]*=+[ \t]*TASK[ \t]*=+[ \t]*\r?$",RegexOptions.Multiline|RegexOptions.CultureInvariant)] private static partial Regex Marker();
    public static bool Is(string? text)=>text is not null&&Opening().IsMatch(text);
    // Null when nothing follows, for example because the text was cut off before. The task may quote such a line itself, so the first counts.
    public static string? Body(string text)=>Marker().Match(text) is {Success:true} m&&text[(m.Index+m.Length)..].Trim() is {Length:>0} body?body:null;
    public static string Title(DateTimeOffset at)=>Unknown+" · "+at.ToLocalTime().ToString("M月d日 HH:mm");
    // Caches of earlier versions kept the beginning of the introduction only; such files are read once more.
    internal static bool Outdated(LogState? state)=>state is not null&&
        (Is(state.Pending?.Instruction?.Text)||state.Tasks?.Values.Any(t=>Is(t?.Instruction?.Text))==true||state.Early?.Values.Any(i=>Is(i?.Text))==true);
}
