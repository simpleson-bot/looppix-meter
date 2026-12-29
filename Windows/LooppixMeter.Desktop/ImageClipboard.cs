using Avalonia;
using Avalonia.Media.Imaging;
using Avalonia.Platform;
using LooppixMeter.Core;
using System.Buffers.Binary;
using System.Runtime.InteropServices;
namespace LooppixMeter.Desktop;
// Puts a picture on the clipboard as PNG and as a classic bottom-up bitmap. Avalonia's own bitmap is stored top-down,
// which some programs cannot read. The data is handed over at once, so it stays after Looppix Meter has quit.
static class ImageClipboard {
    // Checks run in a window station of their own; without one they must never reach the user's clipboard.
    internal static bool Isolated;
    public static async Task SetAsync(byte[] png,IntPtr owner){
        if(!OperatingSystem.IsWindows())throw new IOException(I18n.T("win.clipboard.windowsOnly"));
        if(Program.VisualTesting&&!Isolated)throw new IOException(I18n.T("win.clipboard.noVisualTest"));
        var parts=new List<(uint Format,IntPtr Memory)>();
        try{
            parts.Add((RegisterClipboardFormatW("PNG"),Memory(png)));parts.Add((8,Memory(Dib(png))));
            for(var i=0;!OpenClipboard(owner);i++){if(i==10)throw new IOException(I18n.T("win.clipboard.busy"));await Task.Delay(50);}
            try{
                if(!EmptyClipboard())throw new IOException(I18n.T("win.clipboard.writeFailed"));
                // From here on Windows owns each block it has accepted.
                while(parts.Count>0){if(SetClipboardData(parts[0].Format,parts[0].Memory)==IntPtr.Zero)throw new IOException(I18n.T("win.clipboard.writeFailed"));parts.RemoveAt(0);}
            }finally{CloseClipboard();}
        }finally{foreach(var part in parts)GlobalFree(part.Memory);}
    }
    // 24 bits per pixel, last row first: the oldest and most widely read form.
    internal static byte[] Dib(byte[] png){
        using var picture=WriteableBitmap.Decode(new MemoryStream(png));using var pixels=picture.Lock();
        int width=pixels.Size.Width,height=pixels.Size.Height,stride=(width*3+3)/4*4;var data=new byte[40+stride*height];
        void Int(int at,int value)=>BinaryPrimitives.WriteInt32LittleEndian(data.AsSpan(at),value);
        Int(0,40);Int(4,width);Int(8,height);data[12]=1;data[14]=24;Int(20,stride*height);
        var red=pixels.Format==PixelFormats.Rgba8888?0:2;var row=new byte[width*4];
        for(var y=0;y<height;y++){
            Marshal.Copy(pixels.Address+y*pixels.RowBytes,row,0,row.Length);var to=40+(height-1-y)*stride;
            for(var x=0;x<width;x++){data[to++]=row[x*4+2-red];data[to++]=row[x*4+1];data[to++]=row[x*4+red];}
        }
        return data;
    }
    static IntPtr Memory(byte[] data){
        var block=GlobalAlloc(2,(nuint)data.Length);if(block==IntPtr.Zero)throw new IOException(I18n.T("win.clipboard.noMemory"));
        Marshal.Copy(data,0,GlobalLock(block),data.Length);GlobalUnlock(block);return block;
    }
    [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern uint RegisterClipboardFormatW(string name);
    [DllImport("user32.dll")] static extern bool OpenClipboard(IntPtr owner);
    [DllImport("user32.dll")] static extern bool EmptyClipboard();
    [DllImport("user32.dll")] static extern bool CloseClipboard();
    [DllImport("user32.dll")] static extern IntPtr SetClipboardData(uint format,IntPtr memory);
    [DllImport("kernel32.dll")] static extern IntPtr GlobalAlloc(uint flags,nuint size);
    [DllImport("kernel32.dll")] static extern IntPtr GlobalLock(IntPtr memory);
    [DllImport("kernel32.dll")] static extern bool GlobalUnlock(IntPtr memory);
    [DllImport("kernel32.dll")] static extern IntPtr GlobalFree(IntPtr memory);
}
