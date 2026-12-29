using System.Text.Json;
using System.Text.RegularExpressions;
namespace LooppixMeter.Core;
public sealed class Preferences {
    public string Language {get;set;}="system";
    public string Theme {get;set;}="system";
    public string FontSize {get;set;}="standard";
    public string Accent {get;set;}="#199A61";
    public string UsagePalette {get;set;}="green";
    public string[] CustomColors {get;set;}=["#17553B","#2C8958","#6DB98B","#B6DCC2"];
    public string Background {get;set;}="frosted";
    public double Transparency {get;set;}=80;
    public bool ShowPercentage {get;set;}
    public string? CodexPath {get;set;}
    public string? RecordsPath {get;set;}
    public bool? AntigravityEnabled {get;set;}
    public string? AntigravityPath {get;set;}
    public bool? ClaudeEnabled {get;set;}
    public string? ClaudePath {get;set;}
    public string? ClaudeConfigDir {get;set;}
    public bool LowQuotaAlerts {get;set;}=true;
    public bool RecoveryAlerts {get;set;}=true;
    public bool ClaudePaused {get;set;}
    public bool AutoCheckUpdates {get;set;}=true;
    public int SkippedUpdateBuild {get;set;}
    public string SelectedTool {get;set;}="codex";
    // Whether the user ever clicked a tab. Until then the first page follows what is installed.
    public bool ToolChosen {get;set;}
    public double FontScale=>FontSize switch {"small"=>.9,"large"=>1.15,"extraLarge"=>1.3,_=>1};
    public static string DataDirectory=>Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"Looppix Meter");
    public static string FilePath=>Path.Combine(DataDirectory,"settings.json");
    public string CodexHome=>RecordsPath??Environment.GetEnvironmentVariable("CODEX_HOME")??Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile),".codex");
    public void Normalize() {
        if(!new[]{"system","zh-Hans","zh-Hant","en"}.Contains(Language))Language="system";
        if(!new[]{"system","light","dark"}.Contains(Theme))Theme="system";
        if(!new[]{"small","standard","large","extraLarge"}.Contains(FontSize))FontSize="standard";
        if(!Palette.Valid(Accent))Accent="#199A61";
        if(!new[]{"green","colorful","custom"}.Contains(UsagePalette))UsagePalette="green";
        CustomColors=Enumerable.Range(0,4).Select(i=>CustomColors is not null&&i<CustomColors.Length&&Palette.Valid(CustomColors[i])?CustomColors[i].ToUpperInvariant():Palette.GreenLight[i]).ToArray();
        if(!new[]{"solid","translucent","frosted"}.Contains(Background))Background="frosted";
        if(SelectedTool is not ("codex" or "antigravity" or "claude"))SelectedTool="codex";
        Transparency=double.IsFinite(Transparency)?Math.Clamp(Transparency,0,100):80;
    }
    public void Save()=>SaveTo(FilePath);
    [System.Text.Json.Serialization.JsonIgnore] public bool ClaudePauseBackedUp {get;private set;}
    [System.Text.Json.Serialization.JsonIgnore] public bool ClaudePauseUncertain {get;private set;}
    static string Marker(string path)=>Path.Combine(Path.GetDirectoryName(path)??"","claude-paused");
    public void SaveTo(string path){
        ClaudePauseBackedUp=false;
        Normalize();
        var temp=path+".tmp";
        try{
            var dir=Path.GetDirectoryName(path);
            if(!string.IsNullOrEmpty(dir))Directory.CreateDirectory(dir);
            File.WriteAllText(temp,JsonSerializer.Serialize(this));
            File.Move(temp,path,true);
            if(!ClaudePaused){
                File.Delete(Marker(path));
                ClaudePauseUncertain=false;
            }
        }catch{
            try{File.Delete(temp);}catch{}
            if(ClaudePaused){
                try{
                    var marker=Marker(path);
                    if(!File.Exists(marker))File.Open(marker,FileMode.CreateNew,FileAccess.Write).Dispose();
                    ClaudePauseBackedUp=true;
                }catch{}
            }
            throw;
        }
    }
    public static Preferences Load()=>LoadFrom(FilePath);
    public static Preferences LoadFrom(string path){
        Preferences p;
        try{
            p=JsonSerializer.Deserialize<Preferences>(File.ReadAllText(path))??throw new JsonException();
            p.Normalize();
        }catch(Exception e) when(e is FileNotFoundException or DirectoryNotFoundException){p=new();}
        catch{p=new(){ClaudePaused=true,ClaudePauseUncertain=true};}
        try{File.GetAttributes(Marker(path));p.ClaudePaused=true;}
        catch(Exception e) when(e is FileNotFoundException or DirectoryNotFoundException){}
        catch{p.ClaudePaused=p.ClaudePauseUncertain=true;}
        return p;
    }
}
public static class Palette {
    public static readonly string[] GreenLight=["#17553B","#2C8958","#6DB98B","#B6DCC2"],GreenDark=["#2B8A60","#54B985","#8DD5AA","#CDEBD7"];
    public static bool Valid(string? s)=>s is not null&&Regex.IsMatch(s,"^#[0-9a-fA-F]{6}$");
    public static string[] Colors(Preferences p,bool dark)=>p.UsagePalette switch {"custom"=>p.CustomColors.ToArray(),"colorful"=>dark?["#75A4FF","#D19AFF","#4DD5DE","#B2BDCF"]:["#2863CF","#8E43BC","#007782","#596A83"],_=>dark?GreenDark:GreenLight};
    public static double Luminance(string hex){var a=RGB(hex).Select(v=>v<=.04045?v/12.92:Math.Pow((v+.055)/1.055,2.4)).ToArray();return a[0]*.2126+a[1]*.7152+a[2]*.0722;}
    public static double Contrast(string a,string b){double x=Luminance(a),y=Luminance(b);return (Math.Max(x,y)+.05)/(Math.Min(x,y)+.05);}
    public static double[] RGB(string hex)=>[Convert.ToInt32(hex[1..3],16)/255d,Convert.ToInt32(hex[3..5],16)/255d,Convert.ToInt32(hex[5..7],16)/255d];
    public static string Readable(string hex,bool dark,string? surface=null){surface??=dark?"#252629":"#FFFFFF";var rgb=RGB(hex);for(int i=0;i<100&&Contrast(hex,surface)<4.5;i++){rgb=rgb.Select(x=>dark?x+(1-x)*.035:x*.965).ToArray();hex="#"+string.Concat(rgb.Select(x=>((int)Math.Round(x*255)).ToString("X2")));}return hex;}
    public static string Status(Preferences p,MeterState state,bool dark,bool tray=false)=>state switch {MeterState.Green=>tray?p.Accent:Readable(p.Accent,dark,dark?"#1B1C1F":"#F8F8F5"),MeterState.Yellow=>tray?"#F5B029":Readable("#F5B029",dark),MeterState.Red=>tray?"#F24A4F":Readable("#F24A4F",dark),_=>dark?"#A0A1A4":"#77797F"};
    public static void Edit(Preferences p,int index,string value,bool dark){if(index<0||index>3||!Valid(value))return;var colors=Colors(p,dark);if(colors[index].Equals(value,StringComparison.OrdinalIgnoreCase))return;colors[index]=value.ToUpperInvariant();p.CustomColors=colors;p.UsagePalette="custom";}
}
