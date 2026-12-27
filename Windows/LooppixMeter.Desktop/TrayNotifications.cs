using Avalonia.Controls;
using Avalonia.Threading;
using System.Reflection;
using System.Runtime.InteropServices;

namespace LooppixMeter.Desktop;

// Avalonia 12.1.4 owns the only tray icon. Use its existing hWnd, ID and callback
// without replacing the icon, intercepting ordinary clicks or changing its version.
internal sealed class TrayNotifications:IDisposable {
    const uint Modify=1,Info=0x10,NoSound=0x10,RespectQuietTime=0x80,BalloonShow=0x402,BalloonClick=0x405;
    const BindingFlags Instance=BindingFlags.Instance|BindingFlags.NonPublic|BindingFlags.Public;
    internal readonly nint hwnd;
    internal readonly uint iconId,message;
    readonly Action open;
    // Static thunk remains valid even if the window disappears during shutdown.
    static readonly SubclassProc callback=WindowMessage;
    static TrayNotifications? active;
    internal bool Shown {get;private set;}
    internal bool Clicked {get;private set;}

    TrayNotifications(nint window,uint id,uint msg,Action onClick){
        hwnd=window;iconId=id;message=msg;open=onClick;
    }
    internal static TrayNotifications? Attach(TrayIcon tray,Action open){
        if(!OperatingSystem.IsWindows()||active!=null||!Dispatcher.UIThread.CheckAccess())return null;
        try {
            var impl=typeof(TrayIcon).GetField("_impl",Instance)?.GetValue(tray);
            if(impl?.GetType() is not {} type||type.FullName!="Avalonia.Win32.TrayIconImpl")return null;
            var platform=type.Assembly.GetType("Avalonia.Win32.Win32Platform");
            var win32=platform?.GetProperty("Instance",BindingFlags.Static|BindingFlags.NonPublic)?.GetValue(null);
            var code=type.GetNestedType("CustomWindowsMessage",BindingFlags.NonPublic|BindingFlags.Public)?
                .GetField("WM_TRAYMOUSE")?.GetRawConstantValue();
            if(code==null||type.GetField("_uniqueId",Instance)?.GetValue(impl) is not int id||id<=0||
                platform?.GetProperty("Handle",Instance)?.GetValue(win32) is not nint window||window==0)return null;
            var notices=new TrayNotifications(window,(uint)id,Convert.ToUInt32(code),open);
            if(!SetWindowSubclass(window,callback,(uint)id,0))return null;
            return active=notices;
        }catch{return null;}
    }
    static nint WindowMessage(nint window,uint msg,nuint wParam,nint lParam,nuint subclassId,nuint data){
        try {
            if(active is {} n&&n.hwnd==window&&n.message==msg&&wParam==n.iconId){
                if(lParam==BalloonShow)n.Shown=true;
                if(lParam==BalloonClick)Dispatcher.UIThread.Post(()=>{
                    if(active!=n)return;
                    try{n.open();n.Clicked=true;}catch{}
                });
            }
        }catch{}
        return DefSubclassProc(window,msg,wParam,lParam);
    }
    internal static string Limit(string text,int max){
        if(text.Length<=max)return text;
        int keep=max-1;
        if(char.IsHighSurrogate(text[keep-1]))keep--;
        return text[..keep]+"…";
    }
    internal bool Send(QuotaNotice notice){
        if(active!=this)return false;
        try {
            var data=new IconData{
                Size=(uint)Marshal.SizeOf<IconData>(),Window=hwnd,Id=iconId,Flags=Info,
                Title=Limit(notice.Title,63),Body=Limit(notice.Body,255),InfoFlags=NoSound|RespectQuietTime
            };
            return Shell_NotifyIconW(Modify,ref data);
        }catch{return false;}
    }
    public void Dispose(){
        if(active!=this)return;
        active=null;
        try{RemoveWindowSubclass(hwnd,callback,iconId);}catch{}
    }
    [StructLayout(LayoutKind.Sequential,CharSet=CharSet.Unicode)]
    struct IconData {
        public uint Size;
        public nint Window;
        public uint Id,Flags,Callback;
        public nint Icon;
        [MarshalAs(UnmanagedType.ByValTStr,SizeConst=128)] public string? Tip;
        public uint State,StateMask;
        [MarshalAs(UnmanagedType.ByValTStr,SizeConst=256)] public string Body;
        public uint Version;
        [MarshalAs(UnmanagedType.ByValTStr,SizeConst=64)] public string Title;
        public uint InfoFlags;
        public Guid Guid;
        public nint BalloonIcon;
    }
    delegate nint SubclassProc(nint window,uint msg,nuint wParam,nint lParam,nuint id,nuint data);
    [DllImport("comctl32.dll")]static extern bool SetWindowSubclass(nint window,SubclassProc proc,nuint id,nuint data);
    [DllImport("comctl32.dll")]static extern bool RemoveWindowSubclass(nint window,SubclassProc proc,nuint id);
    [DllImport("comctl32.dll")]static extern nint DefSubclassProc(nint window,uint msg,nuint wParam,nint lParam);
    [DllImport("shell32.dll",ExactSpelling=true)]static extern bool Shell_NotifyIconW(uint action,ref IconData data);
}
