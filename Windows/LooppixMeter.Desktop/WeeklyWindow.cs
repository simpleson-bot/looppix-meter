using Avalonia;
using Avalonia.Automation;
using Avalonia.Controls;
using Avalonia.Input;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Media.Imaging;
using Avalonia.Platform.Storage;
using Avalonia.Threading;
using LooppixMeter.Core;
using System.Globalization;
namespace LooppixMeter.Desktop;
// Shows the very picture that is copied or saved. Nothing chosen here is remembered: names are hidden again next time.
sealed class WeeklyWindow:Window {
    enum Pick { All,Claude,Codex }
    // Null until the user chooses: then both tools when both have figures, otherwise the one that has.
    readonly MeterApp app;bool hide=true;bool? dark;Pick? pick;bool syncing;readonly Dictionary<Pick,RadioButton> picks=[];
    (bool Dark,double Font,AppLanguage Lang)? built;(IndexResult Usage,DateTimeOffset? Indexed,ClaudeUsageState Claude,string? Gap,DateTime Day,Pick? Pick,bool Hide,bool Dark,AppLanguage Lang)? drawn;
    Image view=null!;Border frame=null!;TextBlock reason=null!,hint=null!,status=null!;Button copy=null!,save=null!;DispatcherTimer? fade;
    WeeklyReport? report;internal RenderTargetBitmap? Picture {get;private set;}
    internal TimeSpan FadeAfter=TimeSpan.FromSeconds(2.5);
    // Checks replace both ways out.
    internal Func<byte[],Task> ToClipboard;internal Func<string,byte[],Task<bool>> ToFile;
    public WeeklyWindow(MeterApp app){
        this.app=app;Title=I18n.T("app.title.weekly");Width=460;Height=712;CanResize=false;WindowStartupLocation=WindowStartupLocation.CenterScreen;Ui.ApplyFont(this);Ui.Fit(this);
        ToClipboard=png=>ImageClipboard.SetAsync(png,TryGetPlatformHandle()?.Handle??IntPtr.Zero);ToFile=PickAndWrite;
        KeyDown+=(_,e)=>{if(e.Key==Key.Escape){e.Handled=true;Close();}};Closed+=(_,_)=>fade?.Stop();Refresh();
    }
    bool PictureDark=>dark??app.Dark;
    internal string FileName=>$"looppix-{string.Join("-",report!.Sources).ToLowerInvariant()}-weekly-{report.EndDate.ToString("yyyyMMdd",CultureInfo.InvariantCulture)}.png";
    public void Refresh(){
        var look=(app.Dark,app.Controller.Prefs.FontScale,I18n.Current);if(built!=look){Title=I18n.T("app.title.weekly");Ui.ApplyFont(this);Build();built=look;drawn=null;}
        var m=app.Controller;var now=DateTimeOffset.Now;var claude=m.ClaudeUsage;var gap=m.ClaudeUsageGap(claude,7,now);var key=(m.Usage,m.IndexedAt,claude,gap,now.Date,pick,hide,PictureDark,I18n.Current);if(drawn==key)return;drawn=key;
        WeeklyReport? Of(Pick which)=>WeeklyReportBuilder.Build(which==Pick.Codex?null:claude.Result,which==Pick.Claude?null:m.Usage,!hide,now).Report;
        var codexGap=WeeklyReportBuilder.Build(m.Usage,now:now).HasData?null:m.IndexedAt is null?I18n.T("panel.tokens.indexing"):m.Usage.Files==0?I18n.T("weekly.codexGap.noFiles"):I18n.T("panel.tokens.noRecentTasks");
        var usable=new[]{Pick.All,Pick.Claude,Pick.Codex}.Where(p=>(p==Pick.Codex||gap is null)&&(p==Pick.Claude||codexGap is null)).ToArray();
        // A choice that has lost its figures gives way until they are back.
        var shown=pick is {} chosen&&usable.Contains(chosen)?chosen:usable.Cast<Pick?>().FirstOrDefault();
        syncing=true;
        foreach(var (which,button) in picks){
            button.IsEnabled=usable.Contains(which);button.IsChecked=which==shown;
            var why=button.IsEnabled?null:which==Pick.Claude?I18n.F("weekly.source.toolGap",("tool","Claude"),("reason",gap)):which==Pick.Codex?I18n.F("weekly.source.toolGap",("tool","Codex"),("reason",codexGap)):I18n.T("weekly.source.needBoth");
            ToolTip.SetTip(button,why);AutomationProperties.SetHelpText(button,why??"");
        }
        syncing=false;
        report=shown is {} source?Of(source):null;Picture=report is null?null:WeeklyCard.Draw(report,PictureDark);
        view.Source=Picture;frame.IsVisible=copy.IsEnabled=save.IsEnabled=report is not null;
        AutomationProperties.SetName(view,report is null?"":report.TaskCount is {} tasks
            ?I18n.Plural("weekly.previewSpokenTasks",tasks,("range",report.DateRangeText),("source",report.SourceName),("tokens",report.TotalTokensText),("n",tasks))
            :I18n.F("weekly.previewSpoken",("range",report.DateRangeText),("source",report.SourceName),("tokens",report.TotalTokensText)));
        reason.IsVisible=report is null;
        // Still being read counts first; "nothing found" only when that is true of both tools.
        reason.Text=m.IndexedAt is null||m.Claude.Enabled&&claude.Result is null?I18n.T("weekly.reason.indexing"):m.Usage.Files==0&&(claude.Result?.Files??0)==0?I18n.T("weekly.reason.noFiles"):I18n.T("weekly.reason.noData");
        hint.Text=report switch{{IsIncomplete:true}=>I18n.F("weekly.hint.incomplete",("text",report.IncompleteText)),{IsSparse:true}=>I18n.T("weekly.hint.sparse"),_=>""};hint.IsVisible=hint.Text!="";
    }
    void Build(){
        var secondary=Ui.Secondary(app.Dark);var font=app.Controller.Prefs.FontScale;Background=Ui.Brush(Ui.Surface(app.Dark));
        view=new Image{Stretch=Stretch.Uniform};RenderOptions.SetBitmapInterpolationMode(view,BitmapInterpolationMode.HighQuality);AutomationProperties.SetAutomationId(view,"weekly-picture");
        // The thin edge belongs to the window, not to the picture; otherwise a picture in the window's own tone has no visible end.
        frame=new Border{BorderBrush=Ui.Brush(app.Dark?"#55565A":"#BDBEC3"),BorderThickness=new Thickness(1),HorizontalAlignment=HorizontalAlignment.Center,VerticalAlignment=VerticalAlignment.Center,Child=view};
        reason=Ui.Wrapped(app,"",13,secondary);reason.TextAlignment=TextAlignment.Center;reason.VerticalAlignment=VerticalAlignment.Center;reason.Margin=new Thickness(30);AutomationProperties.SetAutomationId(reason,"weekly-reason");
        var hidden=new CheckBox{Content=I18n.T("weekly.hideNames"),IsChecked=hide,FontSize=12*font,MinHeight=30,Padding=new Thickness(8,0,0,0)};hidden.IsCheckedChanged+=(_,_)=>{hide=hidden.IsChecked==true;Refresh();};ToolTip.SetTip(hidden,I18n.T("weekly.hideNamesTip"));AutomationProperties.SetAutomationId(hidden,"weekly-hide");
        RadioButton Tone(string text,bool value,string id){var b=new RadioButton{Content=text,GroupName="weekly-tone",IsChecked=PictureDark==value,FontSize=12*font,MinHeight=30,Padding=new Thickness(6,0,0,0)};b.IsCheckedChanged+=(_,_)=>{if(b.IsChecked!=true||PictureDark==value)return;dark=value;Refresh();};AutomationProperties.SetName(b,I18n.F("weekly.tone.spoken",("tone",text)));AutomationProperties.SetAutomationId(b,id);return b;}
        var tones=new StackPanel{Orientation=Orientation.Horizontal,Spacing=14,Children={Tone(I18n.T("weekly.tone.light"),false,"weekly-light"),Tone(I18n.T("weekly.tone.dark"),true,"weekly-dark")}};
        hint=Ui.Wrapped(app,"",11,secondary);AutomationProperties.SetAutomationId(hint,"weekly-hint");
        copy=Ui.FilledAction(app,I18n.T("weekly.copy"),"weekly-copy",()=>_=Copy());save=Ui.ActionButton(app,I18n.T("weekly.save"),"weekly-save",()=>_=Save(),primary:true);
        var buttons=new Grid{ColumnDefinitions=new ColumnDefinitions("*,8,*")};buttons.Children.Add(copy);Grid.SetColumn(save,2);buttons.Children.Add(save);
        // Keeps its line while empty, so that nothing moves when a message comes and goes.
        status=Ui.Wrapped(app,"",11,secondary);status.MinHeight=17*font;status.TextAlignment=TextAlignment.Center;AutomationProperties.SetLiveSetting(status,AutomationLiveSetting.Polite);AutomationProperties.SetAutomationId(status,"weekly-status");
        var bottom=new StackPanel{Spacing=8,Margin=new Thickness(0,10,0,0),Children={Ui.Row(hidden,tones),hint,buttons,status}};
        var title=Ui.Text(app,I18n.T("weekly.title"),18,true);AutomationProperties.SetHeadingLevel(title,1);
        picks.Clear();var sources=new StackPanel{Orientation=Orientation.Horizontal,Spacing=12};
        foreach(var (which,text) in new[]{(Pick.All,I18n.T("weekly.source.all")),(Pick.Claude,"Claude"),(Pick.Codex,"Codex")}){
            var b=new RadioButton{Content=text,GroupName="weekly-source",FontSize=12*font,MinHeight=30,MinWidth=0,Padding=new Thickness(6,0,0,0)};b.IsCheckedChanged+=(_,_)=>{if(syncing||b.IsChecked!=true)return;pick=which;Refresh();};
            // A choice that cannot be made says why.
            ToolTip.SetShowOnDisabled(b,true);AutomationProperties.SetName(b,which==Pick.All?I18n.T("weekly.source.allSpoken"):I18n.F("weekly.source.onlySpoken",("tool",text)));AutomationProperties.SetAutomationId(b,"weekly-from-"+which);picks[which]=b;sources.Children.Add(b);
        }
        var head=Ui.Row(title,sources);head.Margin=new Thickness(0,0,0,12);
        DockPanel.SetDock(head,Dock.Top);DockPanel.SetDock(bottom,Dock.Bottom);
        Content=new DockPanel{Margin=new Thickness(22,16,22,8),Children={head,bottom,new Panel{Children={frame,reason}}}};
    }
    void Say(string text,bool failed=false){
        fade?.Stop();status.Text=text;status.Foreground=Ui.Brush(failed?Palette.Readable("#F24A4F",app.Dark,Ui.Surface(app.Dark)):Ui.Good(app.Dark));
        // A reason for a failure stays until the next try.
        if(failed||text=="")return;fade=new DispatcherTimer{Interval=FadeAfter};fade.Tick+=(_,_)=>{fade.Stop();status.Text="";};fade.Start();
    }
    internal async Task Copy(){
        if(Picture is not {} picture)return;Say("");
        try{await ToClipboard(WeeklyCard.Png(picture));Say(I18n.T("weekly.copied"));}catch(IOException e){Say(e.Message,true);}catch{Say(I18n.T("weekly.copyFailed"),true);}
    }
    internal async Task Save(){
        if(Picture is not {} picture)return;Say("");
        // What was on show when the button was pressed, even if new records arrive behind the dialog.
        try{if(await ToFile(FileName,WeeklyCard.Png(picture)))Say(I18n.T("weekly.saved"));}
        catch(UnauthorizedAccessException){Say(I18n.T("weekly.saveNoPerm"),true);}catch(IOException){Say(I18n.T("weekly.saveIoError"),true);}catch{Say(I18n.T("weekly.saveFailed"),true);}
    }
    async Task<bool> PickAndWrite(string name,byte[] png){
        var file=await StorageProvider.SaveFilePickerAsync(new(){Title=I18n.T("weekly.saveDialogTitle"),SuggestedFileName=name,DefaultExtension="png",ShowOverwritePrompt=true,FileTypeChoices=[new FilePickerFileType(I18n.T("weekly.saveDialogFilter")){Patterns=["*.png"]}]});
        if(file is null)return false;
        using(file){await using var to=await file.OpenWriteAsync();if(to.CanSeek)to.SetLength(0);await to.WriteAsync(png);}
        return true;
    }
}
