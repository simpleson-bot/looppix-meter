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
    CheckBox? lowOn,recoveryOn,claudeOn;TextBlock? claudeStatus;Place? claudeProgram,claudeFolder;string? programError,folderError;
    CheckBox Tick(string text,string id,Action change){
        var box=new CheckBox{Content=text,FontSize=12*P.FontScale};AutomationProperties.SetAutomationId(box,id);
        // Showing the present state is not a choice by the user, so it must not save anything.
        box.IsCheckedChanged+=(_,_)=>{if(!syncing)change();};return box;
    }
    void Sync(Action show){var before=syncing;syncing=true;try{show();}finally{syncing=before;}}
    // Explains the tick above it, on screen and when the box is read out.
    TextBlock Hint(CheckBox box,string text){var t=Note(text);t.Margin=new Thickness(28,-6,0,0);AutomationProperties.SetHelpText(box,text);return t;}

    Control AlertSection(){
        lowOn=Tick("额度快用完时提醒我","alert-low",SaveAlerts);recoveryOn=Tick("用完后恢复时也提醒我","alert-recovery",SaveAlerts);ShowAlerts();
        return Section("alerts","额度提醒",lowOn,Hint(lowOn,"剩 20% 和 5% 时各提醒一次。"),recoveryOn);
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
        place.Value.Text=path??automatic;ToolTip.SetTip(place.Value,path);place.Row.Words=place.Label+"，"+(path??automatic);
        if(place.Problem.Text!=(problem??""))place.Problem.Text=problem??"";place.Problem.IsVisible=problem is not null;
    }
    Control ClaudeSection(){
        claudeOn=Tick("读取 Claude 额度","claude-on",()=>app.Controller.SetClaudeEnabled(claudeOn!.IsChecked==true));
        claudeStatus=Note("");AutomationProperties.SetAutomationId(claudeStatus,"claude-status");
        claudeProgram=PlaceRow("Claude Code 程序","claude-path");claudeFolder=PlaceRow("Claude Code 配置文件夹（.claude）","claude-folder");
        var pick=Ui.Outlined(app,"选择 claude.exe…","claude-pick",async()=>{var items=await StorageProvider.OpenFilePickerAsync(new(){Title="选择 Claude Code 命令行程序（claude.exe），不是 Claude 桌面版",AllowMultiple=false,FileTypeFilter=[new FilePickerFileType("Claude Code 命令行程序"){Patterns=["claude.exe"]}]});if(items.Count>0)PickClaude(items[0].TryGetLocalPath()??"");},"手动选择 Claude Code 程序");
        var auto=Ui.Outlined(app,"恢复自动查找","claude-auto",()=>PickClaude(null),"让软件自己查找 Claude Code");
        var folder=Ui.Outlined(app,"选择文件夹…","claude-folder-pick",async()=>{var items=await StorageProvider.OpenFolderPickerAsync(new(){Title="选择 Claude Code 配置文件夹（通常为用户目录下 .claude）",AllowMultiple=false});if(items.Count>0)PickClaudeFolder(items[0].TryGetLocalPath()??"");},"Claude Code 换过配置文件夹位置时才需要选");
        var standard=Ui.Outlined(app,"恢复默认位置","claude-folder-auto",()=>PickClaudeFolder(null),"改回 Claude Code 默认的配置文件夹");
        claudeMore=More("Claude",claudeProgram.Row,claudeProgram.Problem,Pair(pick,auto),claudeFolder.Row,claudeFolder.Problem,Pair(folder,standard));
        ShowClaude();
        return Section("Claude","Claude",claudeOn,Hint(claudeOn,"通过 Claude Code 读取，不读登录信息。若报告对话轮次或费用，会暂停自动读取。关闭后也不再统计本机 Claude Code 的 Token。"),claudeStatus,claudeMore.Toggle,claudeMore.Content);
    }
    // Null goes back to looking for it. A file that cannot be used changes nothing.
    internal void PickClaude(string? path){
        programError=path is null||path.Length>0&&ClaudeLocator.Find(path) is not null?null:"这个文件不能用，设置没有改。请选本机磁盘上的 claude.exe，不能是网络位置或链接。";
        if(programError is null)app.Controller.SetClaudePath(path);ShowClaude();
    }
    internal void PickClaudeFolder(string? path){
        folderError=path!=""&&app.Controller.SetClaudeConfigDir(path)?null:"这个文件夹不能用，设置没有改。请选本机磁盘上的文件夹，不能是网络位置或链接。";ShowClaude();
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
            if(app.Controller.ClaudeSearching)return "当前状态：正在查找 Claude Code";
            return "当前状态：没有找到 Claude Code。已安装的话，请在“高级”里选择 claude.exe。";
        }
        if(claude.State==MeterState.Missing)return "当前状态：没有找到 Claude Code。"+(P.ClaudePath is null?"已安装的话，请在“高级”里选择 claude.exe。":"请在“高级”里重新选择。");
        return "当前状态："+claude.StatusTitle+(claude.State is MeterState.Paused or MeterState.Login or MeterState.Unavailable?"。"+claude.StatusDetail:"");
    }}
    void ShowClaude(){
        if(claudeOn is null||claudeStatus is null||claudeProgram is null||claudeFolder is null)return;
        var c=app.Controller;Sync(()=>claudeOn.IsChecked=c.Claude.Enabled);claudeStatus.Text=ClaudeStatus;
        ShowPlace(claudeProgram,P.ClaudePath,"自动查找",programError??(P.ClaudePath is not null&&c.Claude.State==MeterState.Missing?"所选程序打不开，可能已移走。请重新选择，或恢复自动查找。":null));
        ShowPlace(claudeFolder,P.ClaudeConfigDir,"默认位置",folderError??(c.ConfigDirValid(P.ClaudeConfigDir)?null:"所选文件夹打不开，可能已移走。请重新选择，或恢复默认位置。"));
    }
}
