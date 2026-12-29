using Avalonia;
using Avalonia.Automation;
using Avalonia.Controls;
using Avalonia.Controls.Documents;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Media.Imaging;
using LooppixMeter.Core;
using System.Buffers.Binary;
using System.Text;
namespace LooppixMeter.Desktop;
// The shared picture. Always 1080 × 1350 pixels with its own sizes and colours: neither the screen scale nor the
// user's font size or palette changes it. Everything on it comes from the report, which holds no paths or task texts.
static class WeeklyCard {
    internal const string Address="github.com/simpleson-bot/looppix-meter";
    internal static readonly PixelSize Pixels=new(1080,1350);
    sealed record Look(string Back,string Ink,string Quiet,string Bar,string Accent,string[] Parts);
    static readonly Look Light=new("#F8F8F4","#1B1C1E","#65676C","#E3E3DE","#157F50",["#17553B","#2C8958","#6DB98B","#B6DCC2"]);
    static readonly Look Dark=new("#1B1C1F","#F4F4F5","#A7A9AF","#36383C","#35B97C",["#B6DCC2","#6DB98B","#2C8958","#1F6243"]);
    public static RenderTargetBitmap Draw(WeeklyReport report,bool dark){
        var card=Build(report,dark);var size=new Size(Pixels.Width,Pixels.Height);card.Measure(size);card.Arrange(new Rect(size));
        var picture=new RenderTargetBitmap(Pixels,new Vector(96,96));picture.Render(card);return picture;
    }
    internal static Control Build(WeeklyReport r,bool dark){
        var look=dark?Dark:Light;
        TextBlock Text(string text,double size,string? color=null,FontWeight weight=FontWeight.Normal)=>new(){Text=text,FontSize=size,FontWeight=weight,Foreground=Ui.Brush(color??look.Ink),VerticalAlignment=VerticalAlignment.Center};
        StackPanel Line(double spacing,params Control[] parts){var s=new StackPanel{Orientation=Orientation.Horizontal,Spacing=spacing};s.Children.AddRange(parts);return s;}
        // Very large numbers get smaller instead of running off the picture.
        Viewbox Shrink(Control c,HorizontalAlignment at)=>new(){Child=c,Stretch=Stretch.Uniform,StretchDirection=StretchDirection.DownOnly,HorizontalAlignment=at};
        var page=new Grid{RowDefinitions=new RowDefinitions("Auto,Auto,Auto,Auto,*,Auto,Auto,Auto"),Margin=new Thickness(70,64,70,50)};
        void Put(Control c,int row,double top=0){c.Margin=new Thickness(0,top,0,0);Grid.SetRow(c,row);page.Children.Add(c);}

        var mark=Brand.Mark(Ui.Brush(look.Ink));mark.Height=83;mark.Width=51;
        var name=Text("LOOPPIX",35,weight:FontWeight.Bold);name.LetterSpacing=8.4;
        var brand=Line(28,mark,Ui.Column(name,Text("Meter",32,look.Quiet)));((Control)brand.Children[1]).VerticalAlignment=VerticalAlignment.Center;
        var head=new Grid{ColumnDefinitions=new ColumnDefinitions("Auto,40,*")};head.Children.Add(brand);
        var dates=Shrink(Text(r.DateRangeText,34,look.Quiet),HorizontalAlignment.Right);Grid.SetColumn(dates,2);head.Children.Add(dates);Put(head,0);

        Put(Text(I18n.F("weekly.card.lead",("source",r.SourceName)),41,look.Quiet),1,48);
        var (number,unit)=r.HeroNumber;var hero=Text(number,190,weight:FontWeight.Light);Ui.Figure(hero).LetterSpacing=-4;
        Put(Shrink(Ui.Baseline(236,20,hero,Text(unit==""?I18n.T("weekly.card.unitToken"):I18n.F("weekly.card.unitScaled",("unit",unit)),51,look.Quiet)),HorizontalAlignment.Left),2);
        Control Fact(string before,string strong,string after)=>Line(9,new[]{(before,false),(strong,true),(after,false)}.Where(x=>x.Item1!="").Select(x=>(Control)Text(x.Item1,38,x.Item2?null:look.Quiet,x.Item2?FontWeight.SemiBold:FontWeight.Normal)).ToArray());
        var facts=Line(44,Fact("",r.ActiveDays.ToString(),I18n.Plural("weekly.card.activeDays",r.ActiveDays)));
        // Claude Code writes down no tasks; the figure is left out instead of being shown as none.
        if(r.TaskCount is {} tasks)facts.Children.Insert(0,Fact("",tasks.ToString("N0"),I18n.Plural("weekly.card.tasks",tasks)));
        if(r.Comparison is {} change)facts.Children.Add(Fact(I18n.T("weekly.card.vsLastWeek"),change.SummaryText,""));
        Put(Shrink(facts,HorizontalAlignment.Left),3,10);

        var chart=new Grid{ColumnDefinitions=new ColumnDefinitions(string.Join(",29,",Enumerable.Repeat("*",7)))};var top=Math.Max(1,r.PeakDay.Tokens);
        for(var i=0;i<r.Days.Count;i++){
            var day=r.Days[i];var peak=day.IsPeak;var column=new Grid{RowDefinitions=[new(GridLength.Auto),new(new GridLength(top-day.Tokens,GridUnitType.Star)),new(new GridLength(day.Tokens,GridUnitType.Star)){MinHeight=6},new(GridLength.Auto)]};
            // Every column keeps the room for the label, so that all bars share one scale.
            var amount=Shrink(Text(peak?day.TokensText:" ",32,look.Accent,FontWeight.SemiBold),HorizontalAlignment.Center);amount.Height=46;column.Children.Add(amount);
            var bar=new Border{Background=Ui.Brush(peak?look.Accent:look.Bar),CornerRadius=new CornerRadius(day.Tokens*60>top?9:3)};Grid.SetRow(bar,2);column.Children.Add(bar);
            var label=Text(day.WeekdayLabel,32,look.Quiet);label.HorizontalAlignment=HorizontalAlignment.Center;label.Margin=new Thickness(0,8,0,0);Grid.SetRow(label,3);column.Children.Add(label);
            Grid.SetColumn(column,i*2);chart.Children.Add(column);
        }
        Put(chart,4,44);

        var share=new Grid{Height=16};var list=new Grid{ColumnDefinitions=new ColumnDefinitions("*,57,*"),RowDefinitions=new RowDefinitions(r.Projects.Count>2?"Auto,12,Auto":"Auto")};
        for(var i=0;i<r.Projects.Count;i++){
            var p=r.Projects[i];var color=Ui.Brush(look.Parts[i]);
            if(i>0)share.ColumnDefinitions.Add(new(new GridLength(6)));share.ColumnDefinitions.Add(new(new GridLength(p.Tokens,GridUnitType.Star)){MinWidth=8});
            var part=new Border{Background=color,CornerRadius=new CornerRadius(5)};Grid.SetColumn(part,i*2);share.Children.Add(part);
            var row=new Grid{ColumnDefinitions=new ColumnDefinitions("22,19,*,20,Auto")};
            row.Children.Add(new Border{Width=22,Height=22,CornerRadius=new CornerRadius(6),Background=color,VerticalAlignment=VerticalAlignment.Center});
            // Tooltips are never seen here; this one tells the checks that shortening is meant.
            var title=Text(p.Label,35);title.TextTrimming=TextTrimming.CharacterEllipsis;AutomationProperties.SetAutomationId(title,"project-"+i);ToolTip.SetTip(title,p.Label);Grid.SetColumn(title,2);row.Children.Add(title);
            var percent=Text(p.SharePercent<1?p.PercentageText:p.RoundedPercentageText,35,weight:FontWeight.SemiBold);Grid.SetColumn(percent,4);row.Children.Add(percent);
            Grid.SetColumn(row,i%2*2);Grid.SetRow(row,i/2*2);list.Children.Add(row);
        }
        Put(share,5,38);Put(list,6,24);

        var notes=new StackPanel{Spacing=4};
        if(r.IsIncomplete)notes.Children.Add(Text(r.IncompleteText,30,look.Quiet));
        notes.Children.Add(Shrink(Text(I18n.F("weekly.card.footnote",("records",r.RecordsName),("cached",r.CachedShareText)),30,look.Quiet),HorizontalAlignment.Left));
        notes.Children.Add(Text(Address,30,weight:FontWeight.SemiBold));Put(notes,7,32);

        var card=new Border{Width=Pixels.Width,Height=Pixels.Height,Background=Ui.Brush(look.Back),Child=page};
        // Fixed fonts and grey smoothing: coloured edges only suit the screen the picture was made on.
        var family=I18n.Current==AppLanguage.ZhHant?"Microsoft JhengHei UI, Segoe UI, Microsoft YaHei UI, $Default":"Segoe UI, Microsoft YaHei UI, $Default";
        card.SetValue(TextElement.FontFamilyProperty,new FontFamily(family));TextOptions.SetTextRenderingMode(card,TextRenderingMode.Antialias);
        return card;
    }
    // Only the parts a PNG cannot do without. No text, time or program name can ride along.
    public static byte[] Png(Bitmap picture){
        using var full=new MemoryStream();picture.Save(full,PngBitmapEncoderOptions.Default);var data=full.ToArray();
        using var clean=new MemoryStream();clean.Write(data,0,8);
        for(var at=8;at+12<=data.Length;){
            var length=BinaryPrimitives.ReadInt32BigEndian(data.AsSpan(at))+12;
            if(Encoding.ASCII.GetString(data,at+4,4) is "IHDR" or "PLTE" or "sRGB" or "IDAT" or "IEND")clean.Write(data,at,length);
            at+=length;
        }
        return clean.ToArray();
    }
}
