using Avalonia;
namespace LooppixMeter.Desktop;
static class Program {
    internal const string ProductId="LooppixMeter";
    static Mutex? mutex;
    internal static bool VisualTesting;
    public static bool Preview=>VisualTesting||!OperatingSystem.IsWindows()||Environment.GetCommandLineArgs().Contains("--preview");
    // --preview --update <state> shows one simulated update state; --preview --purity <scene> picks the simulated check result.
    // --preview --claude <scene> shows one simulated Claude page; --preview --estimate <minutes> adds a simulated forecast to every 5-hour window.
    // --preview --open settings opens that window at once; weekly, weekly-partial and weekly-none open the weekly picture;
    // compare opens the network page with five made-up exits.
    // --preview --claude ready --usage <scene> picks the made-up Claude records: ready, partial, none, quiet, busy, unreadable.
    internal static string? PreviewUsage=>After("--usage");
    internal static string? PreviewOpen=>After("--open");
    internal static string? PreviewUpdate=>After("--update");
    internal static string? PreviewPurity=>After("--purity");
    internal static string? PreviewClaude=>After("--claude");
    internal static double? PreviewEstimate=>double.TryParse(After("--estimate"),System.Globalization.CultureInfo.InvariantCulture,out var m)&&m is >0 and <=300?m:null;
    static string? After(string name){var a=Environment.GetCommandLineArgs();var i=Array.IndexOf(a,name);return i>=0&&i+1<a.Length?a[i+1]:null;}
    [STAThread] public static int Main(string[] args) {
        if(OperatingSystem.IsWindows()&&!Preview){
            if(args is ["--apply-update"])return UpdateInstaller.Apply();
            if(args is not (["--updated"] or ["--update-failed"])&&UpdateInstaller.Updating())return 0;
            mutex=new Mutex(true,"Local\\LooppixMeter-"+Environment.UserName,out var first);if(!first){try{using var show=EventWaitHandle.OpenExisting("Local\\LooppixMeterShow-"+Environment.UserName);show.Set();}catch{}return 0;}}
        try{BuildAvaloniaApp().StartWithClassicDesktopLifetime(args,Avalonia.Controls.ShutdownMode.OnExplicitShutdown);return 0;}
        catch{if(!Preview)try{Directory.CreateDirectory(LooppixMeter.Core.Preferences.DataDirectory);File.AppendAllText(Path.Combine(LooppixMeter.Core.Preferences.DataDirectory,"diagnostics.log"),DateTimeOffset.Now.ToString("O")+" startup failed; no account details logged\n");}catch{}return 1;}
        finally{mutex?.Dispose();}
    }
    public static AppBuilder BuildAvaloniaApp()=>AppBuilder.Configure<MeterApp>().UsePlatformDetect().LogToTrace();
}
