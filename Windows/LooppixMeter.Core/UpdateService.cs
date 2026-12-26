namespace LooppixMeter.Core;

public enum UpdateState { Disabled,Idle,Checking,Current,Available,Downloading,Preparing,Installing,Failed,Cancelled }

/// <summary>Call on the UI thread. Only InstallAsync may start a downloaded installer.</summary>
public sealed class UpdateService:IAsyncDisposable {
    readonly Preferences prefs;
    readonly Action save;
    readonly UpdateClient client;
    readonly Func<string,int,CancellationToken,Task> launch;
    readonly string directory;
    readonly CancellationTokenSource lifetime=new();
    CancellationTokenSource? active;
    Task? running;
    bool online=true,sleeping,automatic,disposed;
    DateTimeOffset due;

    public UpdateState State {get;private set;}
    public string Message {get;private set;}="";
    public UpdateRelease? Release {get;private set;}
    public long DownloadedBytes {get;private set;}
    public DateTimeOffset? LastChecked {get;private set;}
    public bool PreviousInstallFailed {get;private set;}
    public bool AutoCheck=>prefs.AutoCheckUpdates;
    public bool ShouldNotify=>Release is {} r&&r.Build!=prefs.SkippedUpdateBuild;
    public bool Busy=>active!=null||State==UpdateState.Installing;
    public event Action? Changed;
    public event Action? ExitRequested;

    public UpdateService(Preferences prefs,Action save,Func<string,int,CancellationToken,Task> launch,bool preview=false)
        :this(prefs,save,launch,new UpdateClient(keys:preview?new Dictionary<string,string>():null),
              Path.Combine(Preferences.DataDirectory,"Updates")){}
    internal UpdateService(Preferences prefs,Action save,Func<string,int,CancellationToken,Task> launch,UpdateClient client,string directory){
        this.prefs=prefs;this.save=save;this.launch=launch;this.client=client;this.directory=directory;
        if(client.Enabled)State=UpdateState.Idle;
        else Message="更新功能尚未启用。";
    }

    public void Start(bool available,bool previousFailure){
        online=available;
        PreviousInstallFailed=previousFailure;
        if(previousFailure)Set(UpdateState.Failed,"上次安装失败，已保留原版本。请检查磁盘空间和文件占用。");
        if(client.Enabled)_=Schedule();
    }
    async Task Schedule(){
        try{
            due=DateTimeOffset.UtcNow.AddSeconds(30);
            // The NSIS process still held its executable on the last exit.
            await Task.Delay(TimeSpan.FromSeconds(5),lifetime.Token);
            try{
                if(Directory.Exists(directory))foreach(string path in Directory.EnumerateFiles(directory,"*.exe")){
                    if(Guid.TryParseExact(Path.GetFileNameWithoutExtension(path),"N",out _)&&!Busy)Remove(path);
                }
            }catch(IOException){}catch(UnauthorizedAccessException){}
            while(!disposed){
                await Task.Delay(TimeSpan.FromSeconds(25),lifetime.Token);
                if(!Busy&&online&&!sleeping&&AutoCheck&&DateTimeOffset.UtcNow>=due)
                    await CheckAsync(true);
            }
        }catch(OperationCanceledException){}
    }
    public void Network(bool available){online=available;if(!online)Cancel();}
    public void Sleep(bool value){sleeping=value;if(value)Cancel();}
    public void SetAutoCheck(bool enabled){
        prefs.AutoCheckUpdates=enabled;
        if(!enabled&&automatic)Cancel();
        save();Changed?.Invoke();
    }
    public void Skip(){
        if(Release is null||Busy)return;
        prefs.SkippedUpdateBuild=Release.Build;Release=null;
        save();Set(UpdateState.Idle,"已跳过此版本。");
    }
    public void Cancel()=>active?.Cancel();
    public Task CheckAsync()=>CheckAsync(false);
    internal Task CheckAsync(bool auto){
        if(Busy||disposed||auto&&!AutoCheck)return Task.CompletedTask;
        if(!client.Enabled){Set(UpdateState.Disabled,"更新功能尚未启用。");return Task.CompletedTask;}
        return running=Run(auto,null);
    }
    public Task InstallAsync()=>Busy||disposed||Release is null?Task.CompletedTask:running=Run(false,Release);
    async Task Run(bool auto,UpdateRelease? install){
        if(!online||sleeping){if(!auto)Set(UpdateState.Failed,"网络不可用，请稍后重试。");return;}
        automatic=auto;
        var previous=(State,Message);
        using var cts=CancellationTokenSource.CreateLinkedTokenSource(lifetime.Token);
        active=cts;
        using var deadline=CancellationTokenSource.CreateLinkedTokenSource(cts.Token);
        deadline.CancelAfter(TimeSpan.FromSeconds(install is null?20:600));
        var token=deadline.Token;
        string? file=null;
        try{
            if(install is null){
                due=DateTimeOffset.UtcNow.AddDays(1);
                if(!auto)Set(UpdateState.Checking,"正在检查更新…");
                var release=await client.Check(token);
                token.ThrowIfCancellationRequested();
                LastChecked=DateTimeOffset.Now;
                Release=auto&&release?.Build==prefs.SkippedUpdateBuild?null:release;
                if(Release!=null)Set(UpdateState.Available,"可更新到 "+Release.Version);
                else if(auto)Set(UpdateState.Idle,"");
                else Set(UpdateState.Current,"已是最新版本。");
            }else{
                DownloadedBytes=0;
                Set(UpdateState.Downloading,"正在下载安装包…");
                Directory.CreateDirectory(directory);
                file=Path.Combine(directory,Guid.NewGuid().ToString("N")+".part");
                await client.Download(install.Package,file,n=>{
                    long before=DownloadedBytes;DownloadedBytes=n;
                    if(n==install.Package.Bytes||n/524288!=before/524288)Changed?.Invoke();
                },token);
                token.ThrowIfCancellationRequested();
                string verified=Path.ChangeExtension(file,".exe");
                File.Move(file,verified);file=verified;
                Set(UpdateState.Preparing,"正在核对并准备安装…");
                await UpdateClient.Launch(install,file,launch,token);
                Set(UpdateState.Installing,"正在退出并安装更新…");
            }
        }catch(Exception ex){
            if(auto){(State,Message)=previous;if(cts.IsCancellationRequested)due=DateTimeOffset.UtcNow;}
            else if(cts.IsCancellationRequested)Set(UpdateState.Cancelled,online&&!sleeping?"已取消。":"网络中断或电脑休眠，已停止更新。");
            else Set(UpdateState.Failed,ex switch {
                UpdateError=>ex.Message,
                OperationCanceledException=>"更新请求超时，请重试。",
                HttpRequestException or HttpIOException=>"连接更新服务器失败，请检查网络。",
                UnauthorizedAccessException=>"无法写入更新文件，请检查目录权限。",
                IOException e when (e.HResult&65535) is 112 or 39=>"磁盘空间不足，请清理后重试。",
                IOException=>"更新文件读写中断，请检查磁盘空间和文件占用。",
                System.Security.Cryptography.CryptographicException=>"无法验证更新签名。",
                System.Text.Json.JsonException or FormatException=>"更新清单格式错误。",
                System.ComponentModel.Win32Exception=>"Windows 未能启动安装程序，请检查系统限制。",
                _=>"无法完成更新，请稍后重试。"
            });
        }finally{
            if(file!=null)Remove(file);
            automatic=false;active=null;
            if(!disposed)Changed?.Invoke();
        }
        if(State==UpdateState.Installing)ExitRequested?.Invoke();
    }
    static void Remove(string path){try{File.Delete(path);}catch(IOException){}catch(UnauthorizedAccessException){}}
    void Set(UpdateState state,string message){State=state;Message=message;Changed?.Invoke();}
    public async ValueTask DisposeAsync(){
        if(disposed)return;
        disposed=true;lifetime.Cancel();
        if(running!=null)await running;
        client.Dispose();lifetime.Dispose();
    }
}
