using Avalonia;
using Avalonia.Controls;
using System.Runtime.InteropServices;
namespace LooppixMeter.Desktop;
// Puts settings where the panel is, so that going there and back does not jump across the screen.
static class Placement {
    // Right and bottom edges as the user sees them line up with the panel, and the whole frame stays in the work area.
    // Everything is in screen pixels except the content size. chrome: title bar and visible borders, none for settings today.
    // hidden: from the corner Windows positions to the visible corner, because classic frames carry invisible edges.
    internal static (PixelPoint Position,Size Content) Beside(PixelRect panel,PixelRect area,double scale,Size wanted,PixelSize chrome,PixelPoint hidden) {
        // Whole pixels, rounded down, so a shrunken window never sticks out by a fraction.
        double Fit(double size,int extra,int room)=>Math.Min(size,Math.Max(1,Math.Floor((room-extra)/scale)));
        var content=new Size(Fit(wanted.Width,chrome.Width,area.Width),Fit(wanted.Height,chrome.Height,area.Height));
        int width=(int)Math.Ceiling(content.Width*scale)+chrome.Width,height=(int)Math.Ceiling(content.Height*scale)+chrome.Height;
        int x=Math.Max(area.X,Math.Min(panel.Right,area.Right)-width),y=Math.Max(area.Y,Math.Min(panel.Bottom,area.Bottom)-height);
        return (new(x-hidden.X,y-hidden.Y),content);
    }
    internal static void Beside(Window window,PixelRect panel,Size wanted) {
        // On the panel's screen first: its scale decides the size of the frame.
        window.Position=panel.Position;
        if((window.Screens.ScreenFromPoint(panel.Center)??window.Screens.Primary) is not {} screen)return;
        window.UpdateLayout();
        var scale=window.DesktopScaling;var content=PixelSize.FromSize(window.ClientSize,scale);
        var (outer,visible)=Frame(window);
        var (position,size)=Beside(panel,screen.WorkingArea,scale,wanted,
            new(visible.Width-content.Width,visible.Height-content.Height),new(visible.X-outer.X,visible.Y-outer.Y));
        window.MaxWidth=window.Width=size.Width;window.MaxHeight=window.Height=size.Height;
        window.UpdateLayout();window.Position=position;
    }
    internal static PixelRect Visible(Window window)=>Frame(window).Visible;
    static (PixelRect Outer,PixelRect Visible) Frame(Window window) {
        if(Handle(window) is {} handle&&GetWindowRect(handle,out var outer)&&DwmGetWindowAttribute(handle,9,out var visible,16)==0&&visible.Right>visible.Left)
            return (outer.Pixels,visible.Pixels);
        var plain=new PixelRect(window.Position,PixelSize.FromSize(window.FrameSize??window.ClientSize,window.DesktopScaling));return (plain,plain);
    }
    // A cloaked window is laid out, drawn and active but not on screen yet. If Windows refuses, it is simply visible sooner.
    internal static void Cloak(Window window,bool on) {
        if(Handle(window) is not {} handle)return;
        var value=on?1:0;_=DwmSetWindowAttribute(handle,13,ref value,4);
    }
    static IntPtr? Handle(Window window)=>OperatingSystem.IsWindows()&&window.TryGetPlatformHandle() is {HandleDescriptor:"HWND"} h&&h.Handle!=IntPtr.Zero?h.Handle:null;
    [StructLayout(LayoutKind.Sequential)] struct Edges {
        public int Left,Top,Right,Bottom;
        public readonly PixelRect Pixels=>new(Left,Top,Right-Left,Bottom-Top);
    }
    [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr window,out Edges edges);
    [DllImport("dwmapi.dll")] static extern int DwmGetWindowAttribute(IntPtr window,int name,out Edges value,int size);
    [DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr window,int name,ref int value,int size);
}
