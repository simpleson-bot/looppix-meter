using LooppixMeter.Core;
using System.Net;
using System.Security.Cryptography;
using System.Text.Json;

static class UpdateChecks {
    internal static async Task Run(string temp,Action<bool,string> check){
        byte[] PublicKey(string id){
            var spki=Convert.FromBase64String(UpdateManifest.Keys[id]);
            using var key=ECDsa.Create();
            key.ImportSubjectPublicKeyInfo(spki,out var read);
            check(read==spki.Length&&key.ExportParameters(false).Curve.Oid.Value==ECCurve.NamedCurves.nistP256.Oid.Value,
                id+" update public key is P-256");
            return key.ExportSubjectPublicKeyInfo();
        }
        check(!PublicKey("primary").SequenceEqual(PublicKey("backup")),"independent update public keys");
        using var main=ECDsa.Create(ECCurve.NamedCurves.nistP256);
        using var reserve=ECDsa.Create(ECCurve.NamedCurves.nistP256);
        var keys=new Dictionary<string,string>{
            ["primary"]=Convert.ToBase64String(main.ExportSubjectPublicKeyInfo()),
            ["backup"]=Convert.ToBase64String(reserve.ExportSubjectPublicKeyInfo())
        };
        var options=UpdateManifest.Json;
        byte[] content="simulated setup"u8.ToArray();
        var package=new UpdatePackage(new Uri("https://github.com/test/setup.exe"),content.Length,Convert.ToHexString(SHA256.HashData(content)));
        var release=new UpdateRelease(1,"beta",MeterVersion.Name,MeterVersion.Build+1,DateTimeOffset.UtcNow,
            "模拟更新\n第二行",new("https://github.com/test/release"),package,package);
        byte[] Encode<T>(T item)=>JsonSerializer.SerializeToUtf8Bytes(item,options);
        byte[] Signed(UpdateRelease data){
            var payload=Encode(data);
            return Encode(new Envelope("primary",payload,main.SignData(payload,HashAlgorithmName.SHA256)));
        }
        void Reject(byte[] data,string title){
            try{UpdateManifest.Verify(data,keys);check(false,title);}
            catch(UpdateError){check(true,title);}
        }
        var current=release with{Build=MeterVersion.Build};
        var signed=UpdateManifest.Sign(Encode(current),"backup",reserve,keys);
        check(UpdateManifest.Verify(signed,keys)==current,"backup key signs and self verifies exact bytes");
        MacUpdateChecks.Run(keys,main,signed,check);
        var envelope=JsonSerializer.Deserialize<Envelope>(signed,options)!;
        Reject(Encode(envelope with{KeyId="other"}),"unknown key id");
        Reject(Encode(envelope with{KeyId="primary"}),"swapped key id");
        Reject(Encode(envelope with{Payload=[0xff]}),"invalid payload rejected before JSON parsing");
        envelope.Signature[0]^=1;
        Reject(Encode(envelope),"changed signature");
        Reject(Signed(release with{Channel="wrong"}),"wrong update channel");
        Reject(Signed(release with{Arm64=package with{Url=new("http://github.com/unsafe")}}),"validate both architectures");
        Reject(new byte[UpdateManifest.MaxBytes+1],"reject oversized envelope");

        var dir=Path.Combine(temp,"updates");
        int calls=0,launches=0,saves=0;
        string mode="ok";
        byte[] manifest=Signed(release);
        HttpResponseMessage Ok(byte[] bytes)=>new(HttpStatusCode.OK){Content=new ByteArrayContent(bytes)};
        async Task<HttpResponseMessage> Server(HttpRequestMessage req,CancellationToken ct){
            calls++;
            check(req.Method==HttpMethod.Get&&!req.Headers.Any(),"anonymous update GET");
            if(mode=="redirect")return new(HttpStatusCode.Redirect){Headers={Location=new Uri("https://github.com.evil.invalid/")}};
            if(mode=="offline")throw new HttpRequestException();
            if(req.RequestUri==UpdateManifest.Sources[0])return Ok(manifest);
            if(mode=="cancel")await Task.Delay(Timeout.Infinite,ct);
            if(mode=="hash")return Ok(new byte[content.Length]);
            if(mode=="length")return Ok([0]);
            if(mode=="disk")throw new IOException("simulated disk full",unchecked((int)0x80070070));
            if(mode=="cut")return new(HttpStatusCode.OK){Content=new StreamContent(new InterruptedStream())};
            if(req.RequestUri==package.Url)return new(HttpStatusCode.Redirect){Headers={Location=new("https://release-assets.githubusercontent.com/asset")}};
            return Ok(content);
        }
        Task Launch(string path,int build,CancellationToken ct){
            launches++;
            check(File.ReadAllBytes(path).SequenceEqual(content)&&build==release.Build,"verified package handed off");
            if(OperatingSystem.IsWindows()){
                try{File.Delete(path);check(false,"prevent replacement while executing");}
                catch(IOException){check(true,"locked through execution");}
            }
            return Task.CompletedTask;
        }
        var prefs=new Preferences();
        await using(var preview=new UpdateService(prefs,()=>{},Launch,preview:true)){
            check(!preview.Enabled,"preview has no update keys even when production keys are set");
            preview.Simulate(UpdateState.Available,release:release);
            check(preview.ShouldNotify&&preview.Release==release,"preview can simulate an available update");
        }
        var emptyKeys=new Dictionary<string,string>{["primary"]="",["backup"]=""};
        await using(var disabled=new UpdateService(prefs,()=>{},Launch,new UpdateClient(new FakeHandler(Server),emptyKeys),dir)){
            disabled.Start(true,false);await disabled.CheckAsync(true);await disabled.CheckAsync();await disabled.InstallAsync();
            check(calls==0&&disabled.State==UpdateState.Disabled&&!disabled.IsRollbackFailure,"no key means no network");
        }
        // Structured rollback state: set on startup rollback, preserved across failed automatic checks, cleared on manual attempts.
        {
            var rollbackOffline=true;
            var rollbackHandler=new FakeHandler((_,_)=>rollbackOffline?throw new HttpRequestException():Task.FromResult(Ok(manifest)));
            await using var rolledBack=new UpdateService(new Preferences(),()=>{},Launch,new UpdateClient(rollbackHandler,keys),dir);
            rolledBack.Start(true,previousFailure:true);
            check(rolledBack.State==UpdateState.Failed&&rolledBack.PreviousInstallFailed&&rolledBack.IsRollbackFailure,"startup rollback sets structured rollback flag");
            await rolledBack.CheckAsync(true);
            check(rolledBack.State==UpdateState.Failed&&rolledBack.PreviousInstallFailed&&rolledBack.IsRollbackFailure,"failed automatic check preserves rollback flag");
            await rolledBack.CheckAsync();
            check(rolledBack.State==UpdateState.Failed&&rolledBack.PreviousInstallFailed&&!rolledBack.IsRollbackFailure,"manual check failure clears rollback flag while keeping previous failure");
            rollbackOffline=false;
            await rolledBack.CheckAsync();
            check(rolledBack.State==UpdateState.Available&&rolledBack.PreviousInstallFailed&&!rolledBack.IsRollbackFailure,"later available check keeps previous failure without rollback failure");
        }
        int requests=0;
        var missing=new FakeHandler((_,_)=>{
            requests++;
            return Task.FromResult(new HttpResponseMessage(HttpStatusCode.NotFound));
        });
        await using(var unpublished=new UpdateService(prefs,()=>{},Launch,new UpdateClient(missing),dir)){
            await unpublished.CheckAsync(true);
            check(requests==1&&unpublished.State==UpdateState.Idle&&!unpublished.ShouldNotify&&unpublished.Message=="",
                "automatic 404 stays quiet without an update dot");
            await unpublished.CheckAsync();
            check(requests==2&&unpublished.State==UpdateState.Failed&&!unpublished.ShouldNotify&&
                unpublished.Message=="暂时找不到更新信息，请稍后再试。","manual 404 explains the missing update");
        }
        int downloads=0;
        var portableHandler=new FakeHandler((req,_)=>{
            if(req.RequestUri!=UpdateManifest.Sources[0])downloads++;
            return Task.FromResult(Ok(manifest));
        });
        string? restriction="未登记";
        await using(var portable=new UpdateService(prefs,()=>{},Launch,new UpdateClient(portableHandler,keys),dir){CheckInstall=()=>restriction}){
            await portable.CheckAsync();
            await portable.InstallAsync();
            check(portable.ShouldNotify&&portable.InstallRestriction!=null&&downloads==0&&launches==0,"portable update never downloads");
            restriction=null;await portable.CheckAsync();restriction="登记已变更";
            await portable.InstallAsync();
            check(portable.InstallRestriction==restriction&&downloads==0&&launches==0,"recheck registration before download");
        }
        foreach(string stop in new[]{"cancel","offline","sleep","exit"}){
            var preparing=new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
            Task Hold(string path,int build,CancellationToken token){
                preparing.SetResult();
                return Task.Delay(Timeout.Infinite,token);
            }
            var handler=new FakeHandler((req,_)=>Task.FromResult(Ok(req.RequestUri==UpdateManifest.Sources[0]?manifest:content)));
            await using var pending=new UpdateService(prefs,()=>{},Hold,new UpdateClient(handler,keys),dir);
            bool requestedExit=false;
            pending.ExitRequested+=()=>requestedExit=true;
            await pending.CheckAsync();
            var attempt=pending.InstallAsync();
            await preparing.Task.WaitAsync(TimeSpan.FromSeconds(3));
            switch(stop){
                case "offline":pending.Network(false);break;
                case "sleep":pending.Sleep(true);break;
                case "exit":await pending.DisposeAsync().AsTask().WaitAsync(TimeSpan.FromSeconds(3));break;
                default:pending.Cancel();break;
            }
            await attempt.WaitAsync(TimeSpan.FromSeconds(3));
            check(!requestedExit&&pending.State==UpdateState.Cancelled&&!Directory.EnumerateFiles(dir).Any(),
                "stop during installer preparation: "+stop);
        }
        await using var service=new UpdateService(prefs,()=>saves++,Launch,new UpdateClient(new FakeHandler(Server),keys),dir);
        service.SetAutoCheck(false);await service.CheckAsync(true);check(calls==0,"disable automatic checks");
        service.SetAutoCheck(true);service.Network(false);await service.CheckAsync();
        check(calls==0&&service.State==UpdateState.Failed,"no network while offline");
        service.Network(true);service.Sleep(true);await service.CheckAsync(true);check(calls==0,"no checks while sleeping");
        service.Sleep(false);mode="redirect";await service.CheckAsync();
        check(calls==1&&service.State==UpdateState.Failed&&service.Message.Contains("HTTPS"),"block redirect before sending");
        mode="ok";manifest=new byte[UpdateManifest.MaxBytes+1];await service.CheckAsync();
        check(service.State==UpdateState.Failed&&service.Message.Contains("过大"),"limit response size");
        foreach(int build in new[]{MeterVersion.Build-1,MeterVersion.Build}){
            manifest=Signed(release with{Build=build});await service.CheckAsync();
            check(service.State==UpdateState.Current&&service.Release==null,"reject equal and lower builds");
        }
        manifest=Signed(release);await service.CheckAsync(true);
        check(service.ShouldNotify&&launches==0,"automatic check never installs");
        service.Skip();await service.CheckAsync(true);
        check(saves==3&&!service.ShouldNotify&&service.Release==null&&prefs.SkippedUpdateBuild==release.Build,"persist and suppress skipped build");
        manifest=Signed(release with{Build=release.Build+1});await service.CheckAsync(true);
        check(service.ShouldNotify,"higher build resumes notifications");
        manifest=Signed(release);await service.CheckAsync();
        check(!service.ShouldNotify&&service.Release==release,"manual check shows skipped build");
        mode="offline";await service.CheckAsync(true);check(service.State==UpdateState.Available,"automatic failures silent");
        foreach(var failure in new[]{"cut","length","hash","redirect","disk","cancel"}){
            mode=failure;
            var task=service.InstallAsync();
            if(mode=="cancel")service.Cancel();
            await task.WaitAsync(TimeSpan.FromSeconds(3));
            if(mode=="disk")check(service.Message.Contains("磁盘空间不足"),"disk full message");
            check(service.State==(mode=="cancel"?UpdateState.Cancelled:UpdateState.Failed)&&launches==0&&
                !Directory.EnumerateFiles(dir).Any(),"reject and clean "+mode);
        }
        mode="cancel";
        var interrupted=service.InstallAsync();
        service.Network(false);
        await interrupted.WaitAsync(TimeSpan.FromSeconds(3));
        check(service.State==UpdateState.Cancelled&&launches==0,"offline cancels an active transfer");
        check(service.Interrupted&&service.LastWasInstall,"lost network is not a user's cancel");
        service.Network(true);
        var replaced=Path.Combine(temp,"replaced.exe");
        File.WriteAllBytes(replaced,new byte[content.Length]);
        try{await UpdateClient.Launch(release,replaced,Launch,default);check(false,"recheck before launch");}
        catch(UpdateError){check(launches==0,"recheck before launch");}
        mode="ok";bool exit=false;service.ExitRequested+=()=>exit=true;
        await service.InstallAsync();
        check(service.LastWasInstall&&!service.Interrupted,"retry knows an installation was tried");
        check(exit&&launches==1&&service.DownloadedBytes==package.Bytes,"successful handoff requests exit only once");
        await Transfers(temp,keys,release,Signed,content,check);
    }
    // Slow downloads finish, silent ones stop; leftovers of a killed program are removed.
    static async Task Transfers(string temp,Dictionary<string,string> keys,UpdateRelease release,Func<UpdateRelease,byte[]> sign,byte[] content,Action<bool,string> check){
        var dir=Path.Combine(temp,"transfers");int hang=0;var launched=0;var stall=TimeSpan.FromSeconds(1);bool headers=false;
        async Task<HttpResponseMessage> Server(HttpRequestMessage req,CancellationToken ct){
            if(req.RequestUri==UpdateManifest.Sources[0])return new(HttpStatusCode.OK){Content=new ByteArrayContent(sign(release))};
            if(headers)await Task.Delay(Timeout.Infinite,ct);
            return new(HttpStatusCode.OK){Content=new StreamContent(new SlowStream(content,hang))};
        }
        using(var client=new UpdateClient(new FakeHandler(Server),keys))check(client.Stall==TimeSpan.FromSeconds(30)&&UpdateService.DownloadLimit==TimeSpan.FromMinutes(60),"30 seconds of silence, 60 minutes in total");
        await using var service=new UpdateService(new Preferences(),()=>{},(_,_,_)=>{launched++;return Task.CompletedTask;},new UpdateClient(new FakeHandler(Server),keys,stall),dir);
        await service.CheckAsync();
        foreach(var silentHeaders in new[]{false,true}){
            hang=5;headers=silentHeaders;await service.InstallAsync().WaitAsync(TimeSpan.FromSeconds(10));
            check(service.State==UpdateState.Failed&&service.Message.Contains("没有收到数据")&&launched==0&&!Directory.EnumerateFiles(dir).Any(),"silent download stops and cleans up, headers "+silentHeaders);
        }
        headers=false;
        var own=new[]{".exe",".part"}.Select(x=>Path.Combine(dir,Guid.NewGuid().ToString("N")+x)).ToArray();
        var other=new[]{"notes.part","setup.exe",Guid.NewGuid().ToString("D")+".part",Guid.NewGuid().ToString("N")+".txt",Guid.NewGuid().ToString("N")+".part.bak"}.Select(x=>Path.Combine(dir,x)).ToArray();
        foreach(var path in own.Concat(other))File.WriteAllText(path,"simulated");
        service.Clean();
        check(!own.Any(File.Exists),"leftover packages and partial downloads removed");
        check(other.All(File.Exists),"files with other names stay");
        hang=0;var watch=System.Diagnostics.Stopwatch.StartNew();
        var install=service.InstallAsync();
        await Task.Delay(300);service.Clean();
        await install.WaitAsync(TimeSpan.FromSeconds(30));
        check(service.State==UpdateState.Installing&&launched==1&&watch.Elapsed>stall,"slow but steady download outlives the silence limit "+service.Message);
        try{service.Simulate(UpdateState.Available);check(false,"service with keys refuses simulated states");}
        catch(InvalidOperationException){check(true,"service with keys refuses simulated states");}
    }
    // One byte at a time; optionally never answers again after some bytes.
    sealed class SlowStream(byte[] data,int hangAfter):MemoryStream {
        int at;
        public override async ValueTask<int> ReadAsync(Memory<byte> buffer,CancellationToken token=default){
            if(hangAfter>0&&at==hangAfter)await Task.Delay(Timeout.Infinite,token);
            if(at==data.Length)return 0;
            await Task.Delay(120,token);buffer.Span[0]=data[at++];return 1;
        }
        public override bool CanSeek=>false;
    }
    sealed class InterruptedStream:MemoryStream {
        int reads;
        public override ValueTask<int> ReadAsync(Memory<byte> buffer,CancellationToken token=default){
            if(reads++==0)return ValueTask.FromResult(1);
            throw new IOException("interrupted");
        }
        public override bool CanSeek=>false;
    }
}
