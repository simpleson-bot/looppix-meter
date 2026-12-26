using System.Diagnostics;
using System.Runtime.Versioning;
using System.Security.Cryptography;
using System.Text.Json;
using Microsoft.Win32;
using LooppixMeter.Core;

namespace LooppixMeter.Desktop;

[SupportedOSPlatform("windows")]
internal static class UpdateInstaller {
    const string Session="METER_UPDATE_SESSION",Index="meter-files.json";
    static string Gate=>@"Local\"+Program.ProductId+"-Updating-"+Environment.UserName;
    internal static bool Updating(){
        if(!Mutex.TryOpenExisting(Gate,out var mutex))return false;
        mutex.Dispose();return true;
    }
    static RegistryKey? Registration()=>Registry.CurrentUser.OpenSubKey(
        @"Software\Microsoft\Windows\CurrentVersion\Uninstall\"+Program.ProductId,true);
    static void ValidateInstall(RegistryKey? key,string root){
        if(key?.GetValue("UninstallString") is not string command||
           !command.Equals("\""+Path.Combine(root,"Uninstall.exe")+"\"",StringComparison.OrdinalIgnoreCase)||
           !File.Exists(Path.Combine(root,Index)))
            throw new UpdateError("当前目录不是已登记的安装版本，请从发布页手动安装。");
    }

    // Parent keeps the verified EXE open. Closing either event before commit
    // leaves the installed program untouched, including cancellation during extraction.
    internal static async Task Launch(string path,int build,CancellationToken token){
        using var registration=Registration();
        ValidateInstall(registration,AppContext.BaseDirectory);
        string id=Guid.NewGuid().ToString("N");
        using var ready=new EventWaitHandle(false,EventResetMode.ManualReset,id);
        using var commit=new EventWaitHandle(false,EventResetMode.ManualReset,id+"-commit");
        var start=new ProcessStartInfo(path,"/S"){UseShellExecute=false,WorkingDirectory=Path.GetDirectoryName(path)!};
        start.Environment[Session]=$"{id} {Environment.ProcessId} {build}";
        using var installer=Process.Start(start)??throw new UpdateError("安装程序未能启动。");
        while(!ready.WaitOne(0)){
            if(installer.HasExited)throw new UpdateError(installer.ExitCode switch {
                12=>"安装目录中有同名文件或链接，请检查后重试。",
                13=>"安装所需磁盘空间不足。",
                _=>"准备安装失败，请检查磁盘空间、目录权限和安装包版本。"
            });
            await Task.Delay(100,token);
        }
        token.ThrowIfCancellationRequested();
        commit.Set();
    }

    // Executed only from the NSIS private directory. Never accept a destination
    // from a command line. The old PID, registered path and signed build must agree.
    internal static int Apply(){
        try{
            var parts=Environment.GetEnvironmentVariable(Session)!.Split(' ');
            Environment.SetEnvironmentVariable(Session,null);
            if(parts.Length!=3||!Guid.TryParseExact(parts[0],"N",out _)||int.Parse(parts[2])!=MeterVersion.Build)return 10;
            using var ready=EventWaitHandle.OpenExisting(parts[0]);
            using var commit=EventWaitHandle.OpenExisting(parts[0]+"-commit");
            using var parent=Process.GetProcessById(int.Parse(parts[1]));
            string exe=parent.MainModule!.FileName,root=Path.GetDirectoryName(exe)!;
            if(!Path.GetFileName(exe).Equals(Program.ProductId+".exe",StringComparison.OrdinalIgnoreCase)||
               FileVersionInfo.GetVersionInfo(exe).FilePrivatePart>=MeterVersion.Build)return 10;
            using var registration=Registration();
            ValidateInstall(registration,root);
            using var gate=new Mutex(true,Gate,out var first);
            if(!first)return 10;
            using var files=new Replacement(root);
            files.Prepare();
            var oldVersion=registration!.GetValue("DisplayVersion") as string;
            ready.Set();
            if(!commit.WaitOne(15000)||!parent.WaitForExit(15000))return 11;
            bool changed=false;
            try{
                files.Install();
                registration.SetValue("DisplayVersion",MeterVersion.Name);
                changed=true;
                Start(exe,"--updated");
                files.Complete();
                return 0;
            }catch{
                files.Rollback();
                if(changed)try{registration.SetValue("DisplayVersion",oldVersion??"");}catch{}
                Start(exe,"--update-failed");
                return 14;
            }
        }catch(InvalidDataException){return 12;}
        catch(IOException e)when((e.HResult&65535) is 112 or 39){return 13;}
        catch{return 10;}
    }
    const string Started="METER_START_CONFIRMATION";
    internal static void ConfirmStartup(){
        if(Environment.GetEnvironmentVariable(Started) is not {} id)return;
        Environment.SetEnvironmentVariable(Started,null);
        if(EventWaitHandle.TryOpenExisting(id,out var ready))using(ready)ready.Set();
    }
    static void Start(string exe,string arg){
        var start=new ProcessStartInfo(exe,arg){UseShellExecute=false,WorkingDirectory=Path.GetDirectoryName(exe)!};
        string id=Guid.NewGuid().ToString("N");
        using var ready=new EventWaitHandle(false,EventResetMode.ManualReset,id);
        if(arg=="--updated")start.Environment[Started]=id;
        using var child=Process.Start(start)??throw new IOException();
        if(arg!="--updated")return;
        for(int i=0;i<300;i++){
            if(ready.WaitOne(100))return;
            if(child.HasExited)throw new IOException();
        }
        // Only the new process created here can be stopped, never the old instance.
        if(!child.HasExited){child.Kill();child.WaitForExit(5000);}
        throw new TimeoutException();
    }

    // All copies and hashes finish on the destination volume before exit.
    // Commit/undo are same-volume renames. Never recursively remove the installation.
    sealed class Replacement(string root):IDisposable {
        readonly string work=Path.Combine(root,".meter-"+Guid.NewGuid().ToString("N"));
        readonly List<(string Target,string New,string Backup,bool Owned)> entries=[];
        readonly Stack<(string From,string To)> undo=new();
        bool keep;
        static Dictionary<string,string> Read(string dir)=>JsonSerializer.Deserialize<Dictionary<string,string>>(
            File.ReadAllBytes(Path.Combine(dir,Index)))??throw new InvalidDataException();
        string Target(string relative){
            if(relative.Contains('\\')||relative.Contains(':')||relative.Split('/').Any(p=>p is "" or "." or ".."))
                throw new InvalidDataException();
            var path=root;
            foreach(string part in relative.Split('/')){
                path=Path.Combine(path,part);
                try{if(File.GetAttributes(path).HasFlag(FileAttributes.ReparsePoint))throw new InvalidDataException();}
                catch(FileNotFoundException){}catch(DirectoryNotFoundException){}
            }
            return path;
        }
        internal void Prepare(){
            var prior=Read(root);
            var next=Read(AppContext.BaseDirectory);
            if(!next.ContainsKey(Program.ProductId+".exe"))throw new InvalidDataException();
            Directory.CreateDirectory(work);
            foreach(var name in next.Keys.Append(Index).Append("Uninstall.exe")){
                var target=Target(name);
                bool owned=prior.ContainsKey(name)||name is Index or "Uninstall.exe";
                if(!owned&&File.Exists(target))throw new InvalidDataException();
                string temp=Path.Combine(work,entries.Count+".new");
                entries.Add((target,temp,temp+".bak",owned));
                Directory.CreateDirectory(Path.GetDirectoryName(target)!);
                File.Copy(Path.Combine(AppContext.BaseDirectory,name),temp);
                if(next.TryGetValue(name,out var expected)){
                    using var stream=File.OpenRead(temp);
                    if(!Convert.ToHexString(SHA256.HashData(stream)).Equals(expected,StringComparison.OrdinalIgnoreCase))
                        throw new IOException();
                }
            }
        }
        internal void Install(){
            foreach(var (target,temp,backup,owned) in entries){
                Target(Path.GetRelativePath(root,target).Replace('\\','/'));
                if(File.Exists(target)){
                    if(!owned)throw new InvalidDataException();
                    File.Move(target,backup);
                    undo.Push((backup,target));
                }
                File.Move(temp,target);
                undo.Push((target,temp));
            }
        }
        internal void Complete()=>undo.Clear();
        internal void Rollback(){
            while(undo.TryPop(out var step)){
                for(int attempt=0;;attempt++){
                    try{File.Move(step.From,step.To);break;}
                    catch when(attempt<9){Thread.Sleep(100);}
                    catch{keep=true;break;}
                }
            }
        }
        public void Dispose(){
            if(keep||undo.Count>0)return;
            foreach(var entry in entries)try{File.Delete(entry.New);File.Delete(entry.Backup);}catch{}
            try{Directory.Delete(work);}catch{}
        }
    }
}
