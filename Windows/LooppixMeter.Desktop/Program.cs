using Avalonia;
namespace LooppixMeter.Desktop;
static class Program {
    static Mutex? mutex;
    internal static bool VisualTesting;
    public static bool Preview=>VisualTesting||!OperatingSystem.IsWindows()||Environment.GetCommandLineArgs().Contains("--preview");
    [STAThread] public static int Main(string[] args) {
        if(OperatingSystem.IsWindows()&&!Preview){mutex=new Mutex(true,"Local\\LooppixMeter-"+Environment.UserName,out var first);if(!first){try{using var show=EventWaitHandle.OpenExisting("Local\\LooppixMeterShow-"+Environment.UserName);show.Set();}catch{}return 0;}}
        try{BuildAvaloniaApp().StartWithClassicDesktopLifetime(args,Avalonia.Controls.ShutdownMode.OnExplicitShutdown);return 0;}
        catch{if(!Preview)try{Directory.CreateDirectory(LooppixMeter.Core.Preferences.DataDirectory);File.AppendAllText(Path.Combine(LooppixMeter.Core.Preferences.DataDirectory,"diagnostics.log"),DateTimeOffset.Now.ToString("O")+" startup failed; no account details logged\n");}catch{}return 1;}
        finally{mutex?.Dispose();}
    }
    public static AppBuilder BuildAvaloniaApp()=>AppBuilder.Configure<MeterApp>().UsePlatformDetect().LogToTrace();
}
