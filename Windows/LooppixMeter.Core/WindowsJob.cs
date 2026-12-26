using System.Diagnostics;
using System.Runtime.InteropServices;
namespace LooppixMeter.Core;
// A job owns only the local app-server spawned by this reader. It closes the
// process tree even if the tray app is terminated unexpectedly.
sealed class WindowsJob : IDisposable {
    IntPtr handle;
    public static WindowsJob? Attach(Process process) {
        if(!OperatingSystem.IsWindows())return null;
        var job=new WindowsJob{handle=CreateJobObject(IntPtr.Zero,null)};
        if(job.handle==IntPtr.Zero)return null;
        var limits=new ExtendedLimit{Basic=new BasicLimit{Flags=0x2000}};
        if(!SetInformationJobObject(job.handle,9,ref limits,(uint)Marshal.SizeOf<ExtendedLimit>())||!AssignProcessToJobObject(job.handle,process.Handle)){job.Dispose();return null;}
        return job;
    }
    public void Dispose(){if(handle!=IntPtr.Zero){CloseHandle(handle);handle=IntPtr.Zero;}}
    [StructLayout(LayoutKind.Sequential)] struct BasicLimit{public long PerProcess,PerJob;public uint Flags;public UIntPtr MinWorking,MaxWorking;public uint Active;public UIntPtr Affinity;public uint Priority,Scheduling;}
    [StructLayout(LayoutKind.Sequential)] struct Io{public ulong ReadOps,WriteOps,OtherOps,ReadBytes,WriteBytes,OtherBytes;}
    [StructLayout(LayoutKind.Sequential)] struct ExtendedLimit{public BasicLimit Basic;public Io Io;public UIntPtr ProcessMemory,JobMemory,PeakProcess,PeakJob;}
    [DllImport("kernel32.dll",CharSet=CharSet.Unicode)] static extern IntPtr CreateJobObject(IntPtr attributes,string? name);
    [DllImport("kernel32.dll")] static extern bool SetInformationJobObject(IntPtr job,int info,ref ExtendedLimit limits,uint length);
    [DllImport("kernel32.dll")] static extern bool AssignProcessToJobObject(IntPtr job,IntPtr process);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr handle);
}
