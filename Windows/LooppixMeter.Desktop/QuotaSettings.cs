using Avalonia;
using Avalonia.Automation;
using Avalonia.Controls;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Platform.Storage;
using LooppixMeter.Core;
namespace LooppixMeter.Desktop;
// The two groups of settings for quota notices and for Claude.
sealed partial class SettingsWindow {
    CheckBox? lowOn,recoveryOn,claudeOn;TextBlock? claudeStatus;Place? claudeProgram,claudeFolder;bool programInvalid,folderInvalid;
    CheckBox Tick(string text,string id,Action change){
        var box=new CheckBox{Content=text,FontSize=12*P.FontScale};AutomationProperties.SetAutomationId(box,id);
        // Showing the present state is not a choice by the user, so it must not save anything.
        box.IsCheckedChanged+=(_,_)=>{if(!syncing)change();};return box;
    }
    void Sync(Action show){var before=syncing;syncing=true;try{show();}finally{syncing=before;}}
    // Explains the tick above it, on screen and when the box is read out.
    TextBlock Hint(CheckBox box,string text){var t=Note(text);t.Margin=new Thickness(28,-6,0,0);AutomationProperties.SetHelpText(box,text);return t;}

    Control AlertSection(){
        lowOn=Tick(I18n.T("settings.alerts.low"),"alert-low",SaveAlerts);recoveryOn=Tick(I18n.T("settings.alerts.recovery"),"alert-recovery",SaveAlerts);ShowAlerts();
        return Section("alerts",I18n.T("settings.group.alerts"),lowOn,Hint(lowOn,I18n.T("settings.alerts.lowHint")),recoveryOn);
    }
    // Without the first notice there is nothing to recover from, so the second one is switched off with it.
    void SaveAlerts(){var low=lowOn!.IsChecked==true;app.Controller.SetQuotaAlerts(low,low&&recoveryOn!.IsChecked==true);ShowAlerts();}
    void ShowAlerts(){
        if(lowOn is null||recoveryOn is null)return;
        Sync(()=>{lowOn.IsChecked=P.LowQuotaAlerts;recoveryOn.IsChecked=P.LowQuotaAlerts&&P.RecoveryAlerts;recoveryOn.IsEnabled=P.LowQuotaAlerts;});
    }

    // One chosen location: its name, the path cut to fit with the full one in the tooltip and read out, and what is wrong with it.
    sealed record Place(string Label,Spoken Row,TextBlock Value,TextBlock Problem);
    Place PlaceRow(string label,string id){
        var name=Ui.Text(app,label,11);var value=Ui.Text(app,"",11,color:Ui.Secondary(app.Dark));value.TextTrimming=TextTrimming.PathSegmentEllipsis;value.HorizontalAlignment=HorizontalAlignment.Right;
        value.Background=Brushes.Transparent;AutomationProperties.SetAutomationId(value,id);
        var grid=new Grid{ColumnDefinitions=new ColumnDefinitions("Auto,12,*"),Margin=new Thickness(0,4,0,0)};grid.Children.Add(name);Grid.SetColumn(value,2);grid.Children.Add(value);
        var problem=Ui.Wrapped(app,"",11,Palette.Readable("#F24A4F",app.Dark,app.Dark?"#252629":"#FFFFFF"));AutomationProperties.SetAutomationId(problem,id+"-problem");AutomationProperties.SetLiveSetting(problem,AutomationLiveSetting.Polite);
        return new(label,new Spoken(label,grid),value,problem);
    }
    static void ShowPlace(Place place,string? path,string automatic,string? problem){
        place.Value.Text=path??automatic;ToolTip.SetTip(place.Value,path);place.Row.Words=I18n.F("settings.placeSpoken",("label",place.Label),("value",path??automatic));
        if(place.Problem.Text!=(problem??""))place.Problem.Text=problem??"";place.Problem.IsVisible=problem is not null;
    }
    Control ClaudeSection(){
        claudeOn=Tick(I18n.T("settings.claude.enable"),"claude-on",()=>app.Controller.SetClaudeEnabled(claudeOn!.IsChecked==true));
        claudeStatus=Note("");AutomationProperties.SetAutomationId(claudeStatus,"claude-status");
        claudeProgram=PlaceRow(I18n.T("settings.claude.program"),"claude-path");claudeFolder=PlaceRow(I18n.T("settings.claude.folder"),"claude-folder");
        var pick=Ui.Outlined(app,I18n.T("settings.claude.pick"),"claude-pick",async()=>{var items=await StorageProvider.OpenFilePickerAsync(new(){Title=I18n.T("settings.claude.pickTitle"),AllowMultiple=false,FileTypeFilter=[new FilePickerFileType(I18n.T("settings.claude.pickFilter")){Patterns=["claude.exe"]}]});if(items.Count>0)PickClaude(items[0].TryGetLocalPath()??"");},I18n.T("settings.claude.pickTip"));
        var auto=Ui.Outlined(app,I18n.T("settings.claude.auto"),"claude-auto",()=>PickClaude(null),I18n.T("settings.claude.autoTip"));
        var folder=Ui.Outlined(app,I18n.T("settings.claude.folderPick"),"claude-folder-pick",async()=>{var items=await StorageProvider.OpenFolderPickerAsync(new(){Title=I18n.T("settings.claude.folderPickTitle"),AllowMultiple=false});if(items.Count>0)PickClaudeFolder(items[0].TryGetLocalPath()??"");},I18n.T("settings.claude.folderPickTip"));
        var standard=Ui.Outlined(app,I18n.T("settings.claude.folderAuto"),"claude-folder-auto",()=>PickClaudeFolder(null),I18n.T("settings.claude.folderAutoTip"));
        claudeMore=More("Claude",claudeProgram.Row,claudeProgram.Problem,Pair(pick,auto),claudeFolder.Row,claudeFolder.Problem,Pair(folder,standard));
        ShowClaude();
        return Section("Claude","Claude",claudeOn,Hint(claudeOn,I18n.T("settings.claude.hint")),claudeStatus,claudeMore.Toggle,claudeMore.Content);
    }
    // Null goes back to looking for it. A file that cannot be used changes nothing.
    internal void PickClaude(string? path){
        programInvalid=!(path is null||path.Length>0&&ClaudeLocator.Find(path) is not null);
        if(!programInvalid)app.Controller.SetClaudePath(path);ShowClaude();
    }
    internal void PickClaudeFolder(string? path){
        folderInvalid=!(path!=""&&app.Controller.SetClaudeConfigDir(path));ShowClaude();
    }
    // What the choices under "高级" may help with. Switched off by the user, nothing is wrong.
    bool ClaudeTrouble{get{
        var c=app.Controller;if(P.ClaudeEnabled==false)return false;
        if(!c.Claude.Enabled)return P.ClaudeEnabled is null&&!c.ClaudeSearching;
        return c.Claude.State is MeterState.Missing or MeterState.Login or MeterState.Unavailable||!c.ConfigDirValid(P.ClaudeConfigDir);
    }}
    string ClaudeStatus{get{
        var claude=app.Controller.ClaudeStatus;
        if(!claude.Enabled&&P.ClaudeEnabled is null){
            if(app.Controller.ClaudeSearching)return I18n.T("settings.claude.statusSearching");
            return I18n.T("settings.claude.statusNotFoundAuto");
        }
        if(claude.State==MeterState.Missing)return I18n.T(P.ClaudePath is null?"settings.claude.statusNotFoundAuto":"settings.claude.statusNotFoundChosen");
        return claude.State is MeterState.Paused or MeterState.Login or MeterState.Unavailable
            ?I18n.F("settings.claude.statusDetail",("title",claude.StatusTitle),("detail",claude.StatusDetail))
            :I18n.F("settings.claude.statusPlain",("title",claude.StatusTitle));
    }}
    void ShowClaude(){
        if(claudeOn is null||claudeStatus is null||claudeProgram is null||claudeFolder is null)return;
        var c=app.Controller;Sync(()=>claudeOn.IsChecked=c.Claude.Enabled);claudeStatus.Text=ClaudeStatus;
        ShowPlace(claudeProgram,P.ClaudePath,I18n.T("settings.claude.autoLabel"),programInvalid?I18n.T("settings.claude.invalidProgram"):P.ClaudePath is not null&&c.Claude.State==MeterState.Missing?I18n.T("settings.claude.missingProgram"):null);
        ShowPlace(claudeFolder,P.ClaudeConfigDir,I18n.T("settings.claude.defaultLabel"),folderInvalid?I18n.T("settings.claude.invalidFolder"):c.ConfigDirValid(P.ClaudeConfigDir)?null:I18n.T("settings.claude.missingFolder"));
    }
}
