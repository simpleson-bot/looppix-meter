using Avalonia;
using Avalonia.Automation;
using Avalonia.Controls;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Media.Imaging;
using Avalonia.Platform;
using LooppixMeter.Core;
using System.Text.RegularExpressions;
namespace LooppixMeter.Desktop;
static class Ui {
    static readonly FontFamily ZhHantFont=new("Microsoft JhengHei UI, Segoe UI, Microsoft YaHei UI, $Default");
    // The first family decides which Chinese glyphs are used; with Segoe UI in front Windows falls back to Simplified shapes.
    static readonly FontFamily LatinFont=new("Segoe UI, $Default");
    // Large figures and grades keep the thin Segoe UI digits in every language.
    public static TextBlock Figure(TextBlock t){if(I18n.Current==AppLanguage.ZhHant)t.FontFamily=LatinFont;return t;}
    public static void ApplyFont(Window w){if(I18n.Current==AppLanguage.ZhHant)w.FontFamily=ZhHantFont;else w.ClearValue(Avalonia.Controls.Primitives.TemplatedControl.FontFamilyProperty);}
    public static IBrush Brush(string s)=>new SolidColorBrush(Color.Parse(s));
    public static string Surface(bool dark)=>dark?"#1B1C1F":"#F8F8F5";
    public static string Ink(bool dark)=>dark?"#F2F2F2":"#202124";
    public static string Secondary(bool dark)=>dark?"#C6C7C9":"#5A5B60";
    public static TextBlock Text(MeterApp app,string text,double size=11,bool bold=false,string? color=null)=>new(){Text=text,FontSize=size*app.Controller.Prefs.FontScale,FontWeight=bold?FontWeight.SemiBold:FontWeight.Normal,Foreground=Brush(color??Ink(app.Dark)),TextTrimming=TextTrimming.CharacterEllipsis,VerticalAlignment=VerticalAlignment.Center};
    public static Button Button(MeterApp app,string text,Action action,double size=11,string? help=null){var b=new Button{Content=Text(app,text,size),Height=26,MinHeight=0,Padding=new Thickness(5,2),Background=Brushes.Transparent,HorizontalAlignment=HorizontalAlignment.Stretch,BorderThickness=new Thickness(0),CornerRadius=new CornerRadius(5)};b.Click+=(_,_)=>action();AutomationProperties.SetName(b,text);if(help is not null)ToolTip.SetTip(b,help);return b;}
    public static TextBlock Wrapped(MeterApp app,string text,double size,string color)=>new(){Text=text,FontSize=size*app.Controller.Prefs.FontScale,Foreground=Brush(color),TextWrapping=TextWrapping.Wrap};
    public static Border Dot(string color,double size=6)=>new(){Width=size,Height=size,CornerRadius=new CornerRadius(size/2),Background=Brush(color),VerticalAlignment=VerticalAlignment.Center};
    public static Control Icon(MeterApp app,string data,double size=15,string? color=null){
        // Size the box to the drawing; a square box would push wide icons such as the eye off centre.
        var shape=StreamGeometry.Parse(data);var scale=size/Math.Max(shape.Bounds.Width,shape.Bounds.Height);
        return new Avalonia.Controls.Shapes.Path{Data=shape,Stroke=Brush(color??Ink(app.Dark)),StrokeThickness=1.4,StrokeLineCap=PenLineCap.Round,StrokeJoin=PenLineJoin.Round,Width=shape.Bounds.Width*scale+1.4,Height=shape.Bounds.Height*scale+1.4,Stretch=Stretch.Uniform,HorizontalAlignment=HorizontalAlignment.Center,VerticalAlignment=VerticalAlignment.Center};
    }
    public static Button IconButton(MeterApp app,string data,string id,string help,Action action){var b=Button(app,"",action,help:help);b.Content=Icon(app,data);b.Width=28;b.HorizontalContentAlignment=HorizontalAlignment.Center;b.VerticalContentAlignment=VerticalAlignment.Center;AutomationProperties.SetName(b,help);AutomationProperties.SetAutomationId(b,id);return b;}
    // Back arrow and page title, the same on every page that has something to go back to.
    public static Border BackHeader(MeterApp app,string title,Button back,double left){
        var row=new StackPanel{Orientation=Orientation.Horizontal,Spacing=6,VerticalAlignment=VerticalAlignment.Center,Children={back,Text(app,title,14,true)}};
        return new(){Height=48,Margin=new Thickness(left,0,22,0),Child=row};
    }
    public static Button ActionButton(MeterApp app,string text,string id,Action action,bool primary){var b=Button(app,text,action,12);if(b.Content is TextBlock t)t.FontWeight=FontWeight.SemiBold;b.Height=34;b.CornerRadius=new CornerRadius(8);b.HorizontalContentAlignment=HorizontalAlignment.Center;b.VerticalContentAlignment=VerticalAlignment.Center;b.Background=primary?Brush(app.Dark?"#3B3D42":"#D9DBDF"):Brushes.Transparent;b.BorderBrush=Brush(app.Dark?"#55565A":"#CCCCCF");b.BorderThickness=new Thickness(1);if(primary)b.BorderBrush=b.Background;
        // Disabled must not look clickable: outline only, quieter text that still meets the contrast rule.
        b.Resources["ButtonBackgroundDisabled"]=Brushes.Transparent;b.Resources["ButtonBorderBrushDisabled"]=Brush(app.Dark?"#3A3B3E":"#DADADC");
        b.PropertyChanged+=(_,e)=>{if(e.Property==Avalonia.Input.InputElement.IsEnabledProperty&&b.Content is TextBlock label){label.Foreground=Brush(b.IsEnabled?Ink(app.Dark):Secondary(app.Dark));label.FontWeight=b.IsEnabled?FontWeight.SemiBold:FontWeight.Normal;}};AutomationProperties.SetAutomationId(b,id);return b;}
    // The page's main action in the Looppix green. Disabled keeps the quiet outline of ActionButton.
    public static Button FilledAction(MeterApp app,string text,string id,Action action){
        var b=ActionButton(app,text,id,action,true);b.Background=b.BorderBrush=Brush("#157F50");States(b,Brush("#0F6640"),Brush("#0A4A2E"),Brush("#0F6640"));
        void Label(){if(b.IsEnabled&&b.Content is TextBlock t)t.Foreground=Brushes.White;}Label();
        b.PropertyChanged+=(_,e)=>{if(e.Property==Avalonia.Input.InputElement.IsEnabledProperty)Label();};return b;
    }
    // A visible edge and fill, for places where a bare word would not read as something to click.
    public static Button Outlined(MeterApp app,string text,string id,Action action,string? help=null){
        var b=Button(app,text,action,11,help);b.Height=30;b.Padding=new Thickness(10,2);b.CornerRadius=new CornerRadius(7);b.HorizontalContentAlignment=HorizontalAlignment.Center;b.VerticalContentAlignment=VerticalAlignment.Center;b.BorderThickness=new Thickness(1);
        var (fill,edge,hover,pressed)=app.Dark?("#34363A","#5F6167","#45484E","#2C2E31"):("#F3F3F0","#BDBEC3","#E6E7E3","#DADBD7");
        b.Background=Brush(fill);b.BorderBrush=Brush(edge);States(b,Brush(hover),Brush(pressed),Brush(edge));AutomationProperties.SetAutomationId(b,id);return b;
    }
    // One of a few, all in view: the chosen one is raised. The ids stay the same, so a rebuild can find the button again.
    public static Border Segments(MeterApp app,double height,double size,double side,params (string Id,string Text,bool On,Action Choose)[] choices){
        var row=new StackPanel{Orientation=Orientation.Horizontal};
        foreach(var (id,text,on,choose) in choices){
            var b=Button(app,text,choose,size);b.Height=height-4;b.Padding=new Thickness(side,0);b.CornerRadius=new CornerRadius(6);b.VerticalContentAlignment=VerticalAlignment.Center;
            b.Content=Text(app,text,size,on,on?Ink(app.Dark):Secondary(app.Dark));if(on)b.Background=Brush(app.Dark?"#45474D":"#FFFFFF");
            AutomationProperties.SetName(b,on?I18n.F("common.spokenSelected",("name",text)):text);AutomationProperties.SetAutomationId(b,id);row.Children.Add(b);
        }
        return new(){Background=Brush(app.Dark?"#252629":"#E6E6E3"),CornerRadius=new CornerRadius(8),Padding=new Thickness(2),Height=height,Child=row,VerticalAlignment=VerticalAlignment.Top};
    }
    // The edge and rounded corners of the windows that have no title bar.
    public static Border Frame(MeterApp app,IBrush background,Control child)=>new(){Background=background,CornerRadius=new CornerRadius(14),BorderBrush=Brush(app.Dark?"#55565A":"#CCCCCF"),BorderThickness=new Thickness(.5),Child=child,ClipToBounds=true};
    // Marks that stand for "good" or "new", readable on both surfaces.
    public static string Good(bool dark)=>dark?"#3DB37C":"#157F50";
    // The one recommended choice of a group.
    public static Button Accented(MeterApp app,string text,string id,Action action){
        var b=Outlined(app,text,id,action);b.Background=b.BorderBrush=Brush("#157F50");States(b,Brush("#0F6640"),Brush("#0A4A2E"),Brush("#0F6640"));
        if(b.Content is TextBlock t){t.Foreground=Brushes.White;t.FontWeight=FontWeight.SemiBold;}return b;
    }
    // The theme swaps a button's own colours for its grey ones on hover; these keep them.
    static void States(Button b,IBrush hover,IBrush pressed,IBrush edge){b.Resources["ButtonBackgroundPointerOver"]=hover;b.Resources["ButtonBackgroundPressed"]=pressed;b.Resources["ButtonBorderBrushPointerOver"]=b.Resources["ButtonBorderBrushPressed"]=edge;}
    // Round colour choice. Selected is shown by a ring and a tick, never by the colour alone.
    public static Button Swatch(MeterApp app,string name,string id,string hex,bool selected,Action action){
        var mark=Palette.Contrast(hex,"#FFFFFF")>=3?"#FFFFFF":"#000000";
        var b=Button(app,"",action,help:selected?I18n.F("common.tooltipSelected",("name",name)):name);b.Width=b.Height=28;b.Padding=new Thickness(2);b.CornerRadius=new CornerRadius(14);b.BorderThickness=new Thickness(2);b.BorderBrush=selected?Brush(Ink(app.Dark)):Brushes.Transparent;States(b,Brushes.Transparent,Brushes.Transparent,b.BorderBrush);
        b.HorizontalContentAlignment=HorizontalAlignment.Center;b.VerticalContentAlignment=VerticalAlignment.Center;
        b.Content=new Border{Width=20,Height=20,CornerRadius=new CornerRadius(10),Background=Brush(hex),Child=selected?Icon(app,Icons.Check,10,mark):null};
        AutomationProperties.SetName(b,selected?I18n.F("common.spokenSelected",("name",name)):name);AutomationProperties.SetAutomationId(b,id);return b;
    }
    // Numbered colour that opens the editor.
    public static Button ColorChip(MeterApp app,string text,string name,string id,string hex,Action action){
        var b=Button(app,text,action,11,name);b.Width=b.Height=26;b.Padding=new Thickness(0);b.HorizontalContentAlignment=HorizontalAlignment.Center;b.VerticalContentAlignment=VerticalAlignment.Center;b.Background=Brush(hex);States(b,b.Background,b.Background,Brushes.Transparent);
        if(b.Content is TextBlock t)t.Foreground=Brush(Palette.Contrast(hex,"#FFFFFF")>=4.5?"#FFFFFF":"#000000");AutomationProperties.SetName(b,name);AutomationProperties.SetAutomationId(b,id);return b;
    }
    // Shows or hides less-used content. The words and the arrow both say which way it goes.
    public static Button Disclosure(MeterApp app,string id,Action action){var b=Outlined(app,"",id,action);b.HorizontalAlignment=HorizontalAlignment.Stretch;return b;}
    public static void SetDisclosure(MeterApp app,Button b,string text,string name,bool open){
        b.Content=new StackPanel{Orientation=Orientation.Horizontal,Spacing=7,Children={Text(app,text,11),Icon(app,open?Icons.Up:Icons.Down,9)}};AutomationProperties.SetName(b,I18n.F(open?"common.spokenExpanded":"common.spokenCollapsed",("name",name)));
    }
    // Different sizes on one line, sitting on the same baseline.
    public static StackPanel Baseline(double height,double spacing,params TextBlock[] parts){
        var line=new StackPanel{Orientation=Orientation.Horizontal,Height=height,Spacing=spacing};double? baseline=null;
        foreach(var t in parts){t.Measure(Size.Infinity);var top=baseline is {} b?b-t.TextLayout.Baseline:(height-t.DesiredSize.Height)/2;baseline??=top+t.TextLayout.Baseline;
            // Boxes stay inside the line; only empty line spacing is trimmed. A taller text centres itself in its box.
            var tall=top<0;t.VerticalAlignment=tall?VerticalAlignment.Center:VerticalAlignment.Top;t.Height=tall?height:Math.Min(t.DesiredSize.Height,height-top);t.Margin=new Thickness(0,tall?0:top,0,0);line.Children.Add(t);}
        return line;
    }
    public static Grid Row(Control left,Control right){var g=new Grid{ColumnDefinitions=new ColumnDefinitions("*,Auto")};g.Children.Add(left);Grid.SetColumn(right,1);g.Children.Add(right);return g;}
    public static StackPanel Column(params Control[] children){var p=new StackPanel();foreach(var c in children)p.Children.Add(c);return p;}
    public static Border Card(MeterApp app,Control child,double padding=10)=>new(){Background=Brush(app.Dark?"#252629":"#FFFFFF"),CornerRadius=new CornerRadius(10),Padding=new Thickness(padding),Child=child,ClipToBounds=true};
    public static Border Bar(MeterApp app,double percent,string color){var g=new Grid{Height=3,ClipToBounds=true};g.Children.Add(new Border{Background=Brush(app.Dark?"#3A3B3E":"#E5E5E7"),CornerRadius=new CornerRadius(2)});var fill=new Border{Background=Brush(color),CornerRadius=new CornerRadius(2),HorizontalAlignment=HorizontalAlignment.Left};g.Children.Add(fill);g.SizeChanged+=(_,_)=>fill.Width=g.Bounds.Width*Math.Clamp(percent,0,100)/100;return new Border{Height=3,Child=g};}
    // Dialogs stay open on their own, so a language change has to reach them too.
    static readonly List<Action> dialogs=[];
    public static void RelabelDialogs(){foreach(var relabel in dialogs.ToArray())relabel();}
    public static Window Dialog(MeterApp app,Func<string> titleText,TextBlock body,Func<string> bodyText){var title=titleText();var close=Outlined(app,I18n.T("common.ok"),"dialog-close",()=>{});close.IsDefault=close.IsCancel=true;close.HorizontalAlignment=HorizontalAlignment.Right;var w=new Window{Title=title,Width=400,SizeToContent=SizeToContent.Height,CanResize=false,WindowStartupLocation=WindowStartupLocation.CenterScreen,Background=Brush(Surface(app.Dark))};ApplyFont(w);var heading=Text(app,title,18,true);w.ActualThemeVariantChanged+=(_,_)=>{w.Background=Brush(Surface(app.Dark));heading.Foreground=Brush(Ink(app.Dark));body.Foreground=Brush(Ink(app.Dark));if(close.Content is TextBlock label)label.Foreground=Brush(Ink(app.Dark));};close.Click+=(_,_)=>w.Close();
        // On a low screen the text scrolls and the button stays in view.
        body.Margin=new Thickness(0,0,14,0);var scroll=new ScrollViewer{Content=body,Margin=new Thickness(0,16,-14,16)};Grid.SetRow(scroll,1);Grid.SetRow(close,2);
        w.Content=new Grid{Margin=new Thickness(22),RowDefinitions=new RowDefinitions("Auto,*,Auto"),Children={heading,scroll,close}};Fit(w);
        void Relabel(){ApplyFont(w);w.Title=heading.Text=titleText();body.Text=bodyText();if(close.Content is TextBlock label)label.Text=I18n.T("common.ok");AutomationProperties.SetName(close,I18n.T("common.ok"));}
        w.Opened+=(_,_)=>dialogs.Add(Relabel);w.Closed+=(_,_)=>dialogs.Remove(Relabel);return w;}
    public static void Fit(Window w){ApplyFont(w);w.Opened+=(_,_)=>{if(w.Screens.Primary is {} screen){w.MaxHeight=Math.Max(240,screen.WorkingArea.Height/screen.Scaling-24);w.MaxWidth=Math.Max(300,screen.WorkingArea.Width/screen.Scaling-24);}};}
    public static void OpenUrl(string url){if(Program.Preview)return;try{System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo(url){UseShellExecute=true});}catch{}}
    public static string Reset(DateTimeOffset? time)=>time is null?I18n.T("quota.reset.unknown"):time<=DateTimeOffset.Now?I18n.T("quota.reset.passed"):I18n.FormatResetAt(time.Value,DateTimeOffset.Now);
}
// Several texts that belong together, read out as one sentence.
sealed class Spoken:Decorator {
    internal string Words;
    public Spoken(string words,Control child){Words=words;Child=child;}
    protected override Avalonia.Automation.Peers.AutomationPeer OnCreateAutomationPeer()=>new Peer(this);
    sealed class Peer(Spoken owner):Avalonia.Automation.Peers.ControlAutomationPeer(owner) {
        protected override string GetNameCore()=>owner.Words;
        protected override Avalonia.Automation.Peers.AutomationControlType GetAutomationControlTypeCore()=>Avalonia.Automation.Peers.AutomationControlType.Text;
        protected override IReadOnlyList<Avalonia.Automation.Peers.AutomationPeer> GetOrCreateChildrenCore()=>[];
        protected override bool IsContentElementCore()=>true;
        protected override bool IsControlElementCore()=>true;
    }
}
static class Icons {
    public const string Back="M10,2 L4,8 L10,14";
    public const string Shield="M8,1 L14,3.4 V7.6 C14,11.2 11.6,13.9 8,15 C4.4,13.9 2,11.2 2,7.6 V3.4 Z M5.3,7.9 L7.3,9.9 L10.9,6.1";
    public const string Check="M2.5,8.5 L6.3,12.3 L13.5,4.2";
    public const string Down="M2,5 L8,11 L14,5";
    public const string Up="M2,11 L8,5 L14,11";
    public const string Pencil="M3,13 L3.8,9.8 L11,2.6 L13.4,5 L6.2,12.2 Z M9.4,4.2 L11.8,6.6";
    public const string Cross="M3,3 L13,13 M13,3 L3,13";
    public const string Eye="M1,8 C3,4.6 5.3,3 8,3 C10.7,3 13,4.6 15,8 C13,11.4 10.7,13 8,13 C5.3,13 3,11.4 1,8 Z M8,5.8 A2.2,2.2 0 1 1 7.99,5.8 Z";
    public const string EyeOff=Eye+" M2.5,14 L13.5,2";
}
static class Brand {
    static string? data;
    static Geometry Geometry {get{if(data is null){using var stream=AssetLoader.Open(new Uri("avares://LooppixMeter/Assets/looppix-mark.svg"));using var r=new StreamReader(stream);data=Regex.Match(r.ReadToEnd()," d=\"([^\"]+)\"").Groups[1].Value;}return StreamGeometry.Parse("F0 "+data);}}
    public static Control Mark(IBrush brush)=>new Avalonia.Controls.Shapes.Path{Data=Geometry,Fill=brush,Width=16,Height=25,Stretch=Stretch.Uniform};
    public static WindowIcon Tray(string color,double? percentage=null){var v=new TrayVisual(color,percentage){Width=32,Height=32};v.Measure(new Size(32,32));v.Arrange(new Rect(0,0,32,32));using var bitmap=new RenderTargetBitmap(new PixelSize(32,32),new Vector(96,96));bitmap.Render(v);using var ms=new MemoryStream();bitmap.Save(ms,PngBitmapEncoderOptions.Default);ms.Position=0;return new WindowIcon(ms);}
    internal static FormattedText TrayText(double n,string color)=>new(Math.Clamp(n,0,100).ToString("0.#",System.Globalization.CultureInfo.InvariantCulture),System.Globalization.CultureInfo.InvariantCulture,FlowDirection.LeftToRight,new Typeface(FontFamily.Default,FontStyle.Normal,FontWeight.Bold),8.5,Ui.Brush(color));
    sealed class TrayVisual(string color,double? percentage):Control {
        public override void Render(DrawingContext context){base.Render(context);var scale=percentage is null?.069:.04;var x=percentage is null?7:1;using(context.PushTransform(Matrix.CreateScale(scale,scale)*Matrix.CreateTranslation(x,2))){context.DrawGeometry(Ui.Brush(color),null,Geometry);}if(percentage is {} n){context.DrawText(TrayText(n,color),new Point(11,11));}}
    }
}
