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
    (bool Dark,double Font)? built;(IndexResult Usage,DateTimeOffset? Indexed,ClaudeUsageState Claude,string? Gap,DateTime Day,Pick? Pick,bool Hide,bool Dark)? drawn;
    Image view=null!;Border frame=null!;TextBlock reason=null!,hint=null!,status=null!;Button copy=null!,save=null!;DispatcherTimer? fade;
    WeeklyReport? report;internal RenderTargetBitmap? Picture {get;private set;}
    internal TimeSpan FadeAfter=TimeSpan.FromSeconds(2.5);
    // Checks replace both ways out.
    internal Func<byte[],Task> ToClipboard;internal Func<string,byte[],Task<bool>> ToFile;
    public WeeklyWindow(MeterApp app){
        this.app=app;Title="Looppix Meter · 分享周报";Width=460;Height=712;CanResize=false;WindowStartupLocation=WindowStartupLocation.CenterScreen;Ui.Fit(this);
        ToClipboard=png=>ImageClipboard.SetAsync(png,TryGetPlatformHandle()?.Handle??IntPtr.Zero);ToFile=PickAndWrite;
        KeyDown+=(_,e)=>{if(e.Key==Key.Escape){e.Handled=true;Close();}};Closed+=(_,_)=>fade?.Stop();Refresh();
    }
    bool PictureDark=>dark??app.Dark;
    internal string FileName=>$"looppix-{string.Join("-",report!.Sources).ToLowerInvariant()}-weekly-{report.EndDate.ToString("yyyyMMdd",CultureInfo.InvariantCulture)}.png";
    public void Refresh(){
        var look=(app.Dark,app.Controller.Prefs.FontScale);if(built!=look){Build();built=look;drawn=null;}
        var m=app.Controller;var now=DateTimeOffset.Now;var claude=m.ClaudeUsage;var gap=m.ClaudeUsageGap(claude,7,now);var key=(m.Usage,m.IndexedAt,claude,gap,now.Date,pick,hide,PictureDark);if(drawn==key)return;drawn=key;
        WeeklyReport? Of(Pick which)=>WeeklyReportBuilder.Build(which==Pick.Codex?null:claude.Result,which==Pick.Claude?null:m.Usage,!hide,now).Report;
        var codexGap=WeeklyReportBuilder.Build(m.Usage,now:now).HasData?null:m.IndexedAt is null?"正在整理本机任务记录…":m.Usage.Files==0?"没有找到 Codex 任务记录":"近 7 天没有已结束的任务";
        var usable=new[]{Pick.All,Pick.Claude,Pick.Codex}.Where(p=>(p==Pick.Codex||gap is null)&&(p==Pick.Claude||codexGap is null)).ToArray();
        // A choice that has lost its figures gives way until they are back.
        var shown=pick is {} chosen&&usable.Contains(chosen)?chosen:usable.Cast<Pick?>().FirstOrDefault();
        syncing=true;
        foreach(var (which,button) in picks){
            button.IsEnabled=usable.Contains(which);button.IsChecked=which==shown;
            var why=button.IsEnabled?null:which==Pick.Claude?"Claude："+gap:which==Pick.Codex?"Codex："+codexGap:"Claude 和 Codex 都有用量时才能合在一起";
            ToolTip.SetTip(button,why);AutomationProperties.SetHelpText(button,why??"");
        }
        syncing=false;
        report=shown is {} source?Of(source):null;Picture=report is null?null:WeeklyCard.Draw(report,PictureDark);
        view.Source=Picture;frame.IsVisible=copy.IsEnabled=save.IsEnabled=report is not null;
        AutomationProperties.SetName(view,report is null?"":$"周报预览，{report.DateRangeText}，{report.SourceName}，{report.TotalTokensText} Token{(report.TaskCount is {} tasks?$"，{tasks} 次任务":"")}");
        reason.IsVisible=report is null;
        // Still being read counts first; "nothing found" only when that is true of both tools.
        reason.Text=m.IndexedAt is null||m.Claude.Enabled&&claude.Result is null?"正在整理本机记录，稍后会显示在这里。":m.Usage.Files==0&&(claude.Result?.Files??0)==0?"暂未找到可读取的 Claude 或 Codex 记录，还不能做周报。":"近 7 天没有用量，还不能做周报。";
        hint.Text=report switch{{IsIncomplete:true}=>report.IncompleteText+"，图上也写明了。",{IsSparse:true}=>"这周的记录还比较少，过几天再分享会更完整。",_=>""};hint.IsVisible=hint.Text!="";
    }
    void Build(){
        var secondary=Ui.Secondary(app.Dark);var font=app.Controller.Prefs.FontScale;Background=Ui.Brush(Ui.Surface(app.Dark));
        view=new Image{Stretch=Stretch.Uniform};RenderOptions.SetBitmapInterpolationMode(view,BitmapInterpolationMode.HighQuality);AutomationProperties.SetAutomationId(view,"weekly-picture");
        // The thin edge belongs to the window, not to the picture; otherwise a picture in the window's own tone has no visible end.
        frame=new Border{BorderBrush=Ui.Brush(app.Dark?"#55565A":"#BDBEC3"),BorderThickness=new Thickness(1),HorizontalAlignment=HorizontalAlignment.Center,VerticalAlignment=VerticalAlignment.Center,Child=view};
        reason=Ui.Wrapped(app,"",13,secondary);reason.TextAlignment=TextAlignment.Center;reason.VerticalAlignment=VerticalAlignment.Center;reason.Margin=new Thickness(30);AutomationProperties.SetAutomationId(reason,"weekly-reason");
        var hidden=new CheckBox{Content="隐藏项目名",IsChecked=hide,FontSize=12*font,MinHeight=30,Padding=new Thickness(8,0,0,0)};hidden.IsCheckedChanged+=(_,_)=>{hide=hidden.IsChecked==true;Refresh();};ToolTip.SetTip(hidden,"每次打开都会先隐藏");AutomationProperties.SetAutomationId(hidden,"weekly-hide");
        RadioButton Tone(string text,bool value,string id){var b=new RadioButton{Content=text,GroupName="weekly-tone",IsChecked=PictureDark==value,FontSize=12*font,MinHeight=30,Padding=new Thickness(6,0,0,0)};b.IsCheckedChanged+=(_,_)=>{if(b.IsChecked!=true||PictureDark==value)return;dark=value;Refresh();};AutomationProperties.SetName(b,text+"图片");AutomationProperties.SetAutomationId(b,id);return b;}
        var tones=new StackPanel{Orientation=Orientation.Horizontal,Spacing=14,Children={Tone("浅色",false,"weekly-light"),Tone("深色",true,"weekly-dark")}};
        hint=Ui.Wrapped(app,"",11,secondary);AutomationProperties.SetAutomationId(hint,"weekly-hint");
        copy=Ui.FilledAction(app,"复制图片","weekly-copy",()=>_=Copy());save=Ui.ActionButton(app,"保存图片…","weekly-save",()=>_=Save(),primary:true);
        var buttons=new Grid{ColumnDefinitions=new ColumnDefinitions("*,8,*")};buttons.Children.Add(copy);Grid.SetColumn(save,2);buttons.Children.Add(save);
        // Keeps its line while empty, so that nothing moves when a message comes and goes.
        status=Ui.Wrapped(app,"",11,secondary);status.MinHeight=17*font;status.TextAlignment=TextAlignment.Center;AutomationProperties.SetLiveSetting(status,AutomationLiveSetting.Polite);AutomationProperties.SetAutomationId(status,"weekly-status");
        var bottom=new StackPanel{Spacing=8,Margin=new Thickness(0,10,0,0),Children={Ui.Row(hidden,tones),hint,buttons,status}};
        var title=Ui.Text(app,"分享周报",18,true);AutomationProperties.SetHeadingLevel(title,1);
        picks.Clear();var sources=new StackPanel{Orientation=Orientation.Horizontal,Spacing=12};
        foreach(var (which,text) in new[]{(Pick.All,"全部"),(Pick.Claude,"Claude"),(Pick.Codex,"Codex")}){
            var b=new RadioButton{Content=text,GroupName="weekly-source",FontSize=12*font,MinHeight=30,MinWidth=0,Padding=new Thickness(6,0,0,0)};b.IsCheckedChanged+=(_,_)=>{if(syncing||b.IsChecked!=true)return;pick=which;Refresh();};
            // A choice that cannot be made says why.
            ToolTip.SetShowOnDisabled(b,true);AutomationProperties.SetName(b,which==Pick.All?"Claude 和 Codex 合在一起":"只看 "+text);AutomationProperties.SetAutomationId(b,"weekly-from-"+which);picks[which]=b;sources.Children.Add(b);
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
        try{await ToClipboard(WeeklyCard.Png(picture));Say("已复制");}catch(IOException e){Say(e.Message,true);}catch{Say("没能复制，请重试",true);}
    }
    internal async Task Save(){
        if(Picture is not {} picture)return;Say("");
        // What was on show when the button was pressed, even if new records arrive behind the dialog.
        try{if(await ToFile(FileName,WeeklyCard.Png(picture)))Say("已保存");}
        catch(UnauthorizedAccessException){Say("没有权限写到这里，请换个位置",true);}catch(IOException){Say("没能保存，可能是文件被占用或磁盘已满，请换个位置",true);}catch{Say("没能保存，请重试",true);}
    }
    async Task<bool> PickAndWrite(string name,byte[] png){
        var file=await StorageProvider.SaveFilePickerAsync(new(){Title="保存周报图片",SuggestedFileName=name,DefaultExtension="png",ShowOverwritePrompt=true,FileTypeChoices=[new FilePickerFileType("PNG 图片"){Patterns=["*.png"]}]});
        if(file is null)return false;
        using(file){await using var to=await file.OpenWriteAsync();if(to.CanSeek)to.SetLength(0);await to.WriteAsync(png);}
        return true;
    }
}
