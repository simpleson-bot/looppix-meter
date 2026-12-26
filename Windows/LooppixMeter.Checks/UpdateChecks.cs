using LooppixMeter.Core;
using System.Net;
using System.Security.Cryptography;
using System.Text.Json;

static class UpdateChecks {
    internal static async Task Run(string temp,Action<bool,string> check){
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
        await using(var disabled=new UpdateService(prefs,()=>{},Launch,new UpdateClient(new FakeHandler(Server),new Dictionary<string,string>()),dir)){
            disabled.Start(true,false);await disabled.CheckAsync();await disabled.InstallAsync();
            check(calls==0&&disabled.State==UpdateState.Disabled,"no key means no network");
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
        service.Network(true);
        var replaced=Path.Combine(temp,"replaced.exe");
        File.WriteAllBytes(replaced,new byte[content.Length]);
        try{await UpdateClient.Launch(release,replaced,Launch,default);check(false,"recheck before launch");}
        catch(UpdateError){check(launches==0,"recheck before launch");}
        mode="ok";bool exit=false;service.ExitRequested+=()=>exit=true;
        await service.InstallAsync();
        check(exit&&launches==1&&service.DownloadedBytes==package.Bytes,"successful handoff requests exit only once");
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
