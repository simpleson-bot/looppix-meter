using System.Diagnostics;
using System.ComponentModel;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;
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
            throw new UpdateError(()=>I18n.T("win.update.restrict.unregistered"));
    }

    internal static Func<string>? InstallRestrictionProvider(){
        try{
            using var key=Registration();
            ValidateInstall(key,AppContext.BaseDirectory);
            using var index=File.OpenHandle(Path.Combine(AppContext.BaseDirectory,Index));
            const uint supportsTransactions=0x00200000;
            if(!GetVolumeInformationByHandleW(index,0,0,0,0,out var flags,0,0)||(flags&supportsTransactions)==0)
                return ()=>I18n.T("win.update.restrict.noTxf");
            using var probe=Begin();
            return null;
        }catch(UpdateError e){return e.Provider;}
        catch{return ()=>I18n.T("win.update.restrict.unknown");}
    }
    internal static string? InstallRestriction()=>InstallRestrictionProvider()?.Invoke();

    // Parent keeps the verified EXE open. Closing either event before commit
    // leaves the installed program untouched, including cancellation during extraction.
    internal static async Task Launch(string path,int build,CancellationToken token){
        using var registration=Registration();
        ValidateInstall(registration,AppContext.BaseDirectory);
        string id=Guid.NewGuid().ToString("N");
        using var ready=new EventWaitHandle(false,EventResetMode.ManualReset,id);
        using var commit=new EventWaitHandle(false,EventResetMode.ManualReset,id+"-commit");
        using var abort=new EventWaitHandle(false,EventResetMode.ManualReset,id+"-abort");
        token.ThrowIfCancellationRequested();
        var start=new ProcessStartInfo(path,"/S"){UseShellExecute=false,WorkingDirectory=Path.GetDirectoryName(path)!};
        start.Environment[Session]=$"{id} {Environment.ProcessId} {build}";
        using var installer=Process.Start(start)??throw new UpdateError(()=>I18n.T("win.update.err.startFailed"));
        // This method is the only writer of either outcome. After commit there
        // are no further cancellation points and the parent must finish exiting.
        try{
            while(!ready.WaitOne(0)){
                if(installer.HasExited) {
                    var code=installer.ExitCode;
                    throw new UpdateError(()=>I18n.T(code switch {
                        12=>"win.update.err.conflict",
                        13=>"win.update.err.noSpace",
                        _=>"win.update.err.prepareFailed"
                    }));
                }
                await Task.Delay(50,token);
            }
            token.ThrowIfCancellationRequested();
            commit.Set();
        }catch{
            abort.Set();
            // Do not return a retryable state while the old helper owns the gate.
            await installer.WaitForExitAsync();
            throw;
        }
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
            using var abort=EventWaitHandle.OpenExisting(parts[0]+"-abort");
            using var parent=Process.GetProcessById(int.Parse(parts[1]));
            string exe=parent.MainModule!.FileName,root=Path.GetDirectoryName(exe)!;
            if(!Path.GetFileName(exe).Equals(Program.ProductId+".exe",StringComparison.OrdinalIgnoreCase)||
               FileVersionInfo.GetVersionInfo(exe).FilePrivatePart>=MeterVersion.Build)return 10;
            using var registration=Registration();
            ValidateInstall(registration,root);
            using var gate=new Mutex(true,Gate,out var first);
            if(!first)return 10;
            using var files=new Replacement(root);
            void CheckAbort(){
                if(abort.WaitOne(0)||parent.HasExited)throw new OperationCanceledException();
            }
            files.Prepare(CheckAbort);
            var oldVersion=registration!.GetValue("DisplayVersion") as string;
            ready.Set();
            var timeout=Stopwatch.StartNew();
            while(!commit.WaitOne(25)){
                if(abort.WaitOne(0)||timeout.ElapsedMilliseconds>=15000)return 11;
                if(parent.HasExited&&!commit.WaitOne(0))return 11;
            }
            if(!parent.WaitForExit(15000))return 11;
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
        }catch(OperationCanceledException){return 11;}
        catch(InvalidDataException){return 12;}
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

    // One transaction for the whole switch, including deletions. A crash
    // closes the last handle, so the OS undoes even the rename of the EXE.
    // Never fall back to a sequence of non-transactional moves.
    [DllImport("kernel32.dll",ExactSpelling=true)]
    static extern bool GetVolumeInformationByHandleW(SafeFileHandle file,nint name,uint size,nint serial,nint max,out uint flags,nint fs,uint length);
    [DllImport("KtmW32.dll",SetLastError=true)]
    static extern SafeFileHandle CreateTransaction(nint attributes,nint uow,uint options,uint isolation,uint flags,uint timeout,nint description);
    [DllImport("KtmW32.dll",SetLastError=true)]
    static extern bool CommitTransaction(SafeFileHandle transaction);
    [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true,ExactSpelling=true)]
    static extern bool MoveFileTransactedW(string from,string to,nint progress,nint data,uint flags,SafeFileHandle transaction);
    [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true,ExactSpelling=true)]
    static extern SafeFileHandle CreateFileTransactedW(string path,uint access,uint share,nint security,uint disposition,uint flags,
        nint template,SafeFileHandle transaction,nint miniVersion,nint extended);
    static SafeFileHandle Begin(){
        var tx=CreateTransaction(0,0,0,0,0,0,0);
        if(tx.IsInvalid)throw new Win32Exception();
        return tx;
    }
    static void Move(SafeFileHandle tx,string from,string to){
        if(!MoveFileTransactedW(from,to,0,0,0,tx))throw new Win32Exception();
    }
    static string Hash(SafeFileHandle tx,string path){
        using var handle=CreateFileTransactedW(path,0x80000000,1,0,3,0,0,tx,0,0);
        if(handle.IsInvalid)throw new Win32Exception();
        using var stream=new FileStream(handle,FileAccess.Read);
        return Convert.ToHexString(SHA256.HashData(stream));
    }

    sealed class Replacement(string root):IDisposable {
        readonly string work=Path.Combine(root,".meter-"+Guid.NewGuid().ToString("N"));
        record Entry(string Target,string Temp,bool Owned,bool Remove,string Hash);
        readonly List<Entry> entries=[];
        readonly Stack<(string From,string To)> undo=new();
        bool committed;
        static Dictionary<string,string> Read(string dir)=>new(
            JsonSerializer.Deserialize<Dictionary<string,string>>(File.ReadAllBytes(Path.Combine(dir,Index)))??throw new InvalidDataException(),
            StringComparer.OrdinalIgnoreCase);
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
        static int Order(string name){
            if(name.Equals(Index,StringComparison.OrdinalIgnoreCase))return 3;
            if(name.Equals(Program.ProductId+".exe",StringComparison.OrdinalIgnoreCase))return 2;
            if(name.Equals(Program.ProductId+".Core.dll",StringComparison.OrdinalIgnoreCase))return 1;
            return 0;
        }
        string Temp()=>Path.Combine(work,entries.Count+".new");
        internal void Prepare(Action checkAbort){
            checkAbort();
            var prior=Read(root);
            var next=Read(AppContext.BaseDirectory);
            if(!next.ContainsKey(Program.ProductId+".exe"))throw new InvalidDataException();
            Directory.CreateDirectory(work);
            foreach(var (name,hash) in prior){
                if(!next.ContainsKey(name))entries.Add(new(Target(name),Temp(),true,true,hash));
            }
            foreach(var name in next.Keys.Append(Index).Append("Uninstall.exe").OrderBy(Order)){
                checkAbort();
                var target=Target(name);
                bool owned=prior.ContainsKey(name)||name is Index or "Uninstall.exe";
                if(!owned&&File.Exists(target))throw new InvalidDataException();
                Directory.CreateDirectory(Path.GetDirectoryName(target)!);
                string temp=Temp();
                using var source=File.OpenRead(Path.Combine(AppContext.BaseDirectory,name));
                using var output=new FileStream(temp,FileMode.CreateNew,FileAccess.Write);
                using var hash=IncrementalHash.CreateHash(HashAlgorithmName.SHA256);
                var buffer=new byte[65536];
                int n;
                while((n=source.Read(buffer))>0){
                    checkAbort();
                    hash.AppendData(buffer,0,n);
                    output.Write(buffer,0,n);
                }
                output.Flush(true);
                var digest=Convert.ToHexString(hash.GetHashAndReset());
                if(next.TryGetValue(name,out var expected)&&!digest.Equals(expected,StringComparison.OrdinalIgnoreCase))
                    throw new IOException();
                entries.Add(new(target,temp,owned,false,digest));
            }
            checkAbort();
        }
        internal void Install(){
            using var tx=Begin();
            foreach(var entry in entries){
                string target=Target(Path.GetRelativePath(root,entry.Target).Replace('\\','/'));
                if(File.Exists(target)){
                    if(!entry.Owned)throw new InvalidDataException();
                    if(entry.Remove&&!Hash(tx,target).Equals(entry.Hash,StringComparison.OrdinalIgnoreCase))continue;
                    string backup=entry.Temp+".bak";
                    Move(tx,target,backup);
                    undo.Push((backup,target));
                }
                if(entry.Remove)continue;
                Move(tx,entry.Temp,target);
                undo.Push((target,entry.Temp));
                if(Hash(tx,target)!=entry.Hash)throw new InvalidDataException();
            }
            if(!CommitTransaction(tx))throw new Win32Exception();
            committed=true;
        }
        internal void Complete(){
            committed=false;
            // Only after a confirmed start. Unknown names, subdirectories
            // and links are never followed or removed.
            try{
                foreach(string dir in Directory.EnumerateDirectories(root,".meter-*")){
                    if(Guid.TryParseExact(Path.GetFileName(dir)[7..],"N",out _))Clean(dir);
                }
            }catch(IOException){}catch(UnauthorizedAccessException){}
        }
        internal void Rollback(){
            if(!committed)return;
            for(int attempt=0;;attempt++){
                try{
                    using var tx=Begin();
                    foreach(var step in undo)Move(tx,step.From,step.To);
                    if(!CommitTransaction(tx))throw new Win32Exception();
                    committed=false;
                    return;
                }catch when(attempt<9){Thread.Sleep(100);}
            }
        }
        static void Clean(string dir){
            try{
                if(File.GetAttributes(dir).HasFlag(FileAttributes.ReparsePoint))return;
                foreach(var file in Directory.EnumerateFiles(dir)){
                    string name=Path.GetFileName(file);
                    int dot=name.IndexOf('.');
                    if(dot<=0||name[dot..] is not (".new" or ".new.bak")||
                       !name[..dot].All(char.IsAsciiDigit)||File.GetAttributes(file).HasFlag(FileAttributes.ReparsePoint))continue;
                    File.Delete(file);
                }
                Directory.Delete(dir);
            }catch(IOException){}catch(UnauthorizedAccessException){}
        }
        public void Dispose(){if(!committed)Clean(work);}
    }
}
