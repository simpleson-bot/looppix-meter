using System.Net;
using System.Security.Cryptography;

namespace LooppixMeter.Core;

internal sealed class UpdateClient(HttpMessageHandler? handler=null,IReadOnlyDictionary<string,string>? keys=null,TimeSpan? stall=null):IDisposable {
    // Slow is fine, silent is not: the wait starts again with every piece of data.
    internal readonly TimeSpan Stall=stall??TimeSpan.FromSeconds(30);
    readonly HttpClient http=new(handler??new SocketsHttpHandler{
        AllowAutoRedirect=false,UseCookies=false,Credentials=null,ActivityHeadersPropagator=null
    }){Timeout=Timeout.InfiniteTimeSpan};
    readonly IReadOnlyDictionary<string,string> trusted=keys??UpdateManifest.Keys;
    internal bool Enabled=>trusted.Values.Any(x=>!string.IsNullOrWhiteSpace(x));

    async Task<HttpResponseMessage> Get(Uri url,CancellationToken token,string notFound,Action? waiting=null){
        for(int hops=0;hops<=5;hops++){
            UpdateManifest.CheckUrl(url);
            waiting?.Invoke();
            var response=await http.GetAsync(url,HttpCompletionOption.ResponseHeadersRead,token);
            if(response.StatusCode==HttpStatusCode.OK)return response;
            using(response){
                if(response.StatusCode==HttpStatusCode.NotFound)throw new UpdateError(notFound);
                if((int)response.StatusCode is not (301 or 302 or 303 or 307 or 308)||response.Headers.Location is not {} next)
                    throw new UpdateError($"更新服务器返回异常（{(int)response.StatusCode}）。");
                url=new Uri(url,next);
            }
        }
        throw new UpdateError("更新链接跳转次数过多。");
    }

    internal async Task<UpdateRelease?> Check(CancellationToken token){
        if(!Enabled)return null;
        foreach(var url in UpdateManifest.Sources){
            try{
                using var response=await Get(url,token,"暂时找不到更新信息，请稍后再试。");
                if(response.Content.Headers.ContentLength>UpdateManifest.MaxBytes)throw new UpdateError("更新清单过大。");
                using var source=await response.Content.ReadAsStreamAsync(token);
                var bytes=new byte[UpdateManifest.MaxBytes+1];
                int n=await source.ReadAtLeastAsync(bytes,bytes.Length,false,token);
                var release=UpdateManifest.Verify(bytes[..n],trusted);
                return release.Build>MeterVersion.Build?release:null;
            }catch(Exception)when(!token.IsCancellationRequested&&url!=UpdateManifest.Sources[^1]){}
        }
        throw new UpdateError("未配置更新地址。");
    }

    internal async Task Download(UpdatePackage package,string path,Action<long> progress,CancellationToken token){
        using var silence=CancellationTokenSource.CreateLinkedTokenSource(token);
        try{await Receive(package,path,progress,silence,token);}
        catch(OperationCanceledException)when(silence.IsCancellationRequested&&!token.IsCancellationRequested){
            throw new UpdateError("长时间没有收到数据，下载已停止。请检查网络后重试。");
        }
    }

    async Task Receive(UpdatePackage package,string path,Action<long> progress,CancellationTokenSource silence,CancellationToken token){
        using var response=await Get(package.Url,silence.Token,"找不到安装包，请重新检查更新。",()=>silence.CancelAfter(Stall));
        if(response.Content.Headers.ContentLength is long length&&length!=package.Bytes)throw new UpdateError("安装包大小不符。");
        using var source=await response.Content.ReadAsStreamAsync(silence.Token);
        using var hash=IncrementalHash.CreateHash(HashAlgorithmName.SHA256);
        using var target=new FileStream(path,FileMode.CreateNew,FileAccess.Write,FileShare.None,65536,FileOptions.Asynchronous);
        var buffer=new byte[65536];
        long total=0;
        while(true){
            silence.CancelAfter(Stall);
            int n=await source.ReadAsync(buffer,silence.Token);
            // Writing to a slow disk is not waiting for the network.
            silence.CancelAfter(Timeout.InfiniteTimeSpan);
            if(n==0)break;
            total+=n;
            if(total>package.Bytes)throw new UpdateError("安装包超过预期大小。");
            hash.AppendData(buffer,0,n);
            await target.WriteAsync(buffer.AsMemory(0,n),token);
            progress(total);
        }
        await target.FlushAsync(token);
        Verify(package,total,hash.GetHashAndReset());
    }

    static void Verify(UpdatePackage package,long size,byte[] hash){
        if(size!=package.Bytes)throw new UpdateError("安装包下载不完整。");
        if(!Convert.ToHexString(hash).Equals(package.Sha256,StringComparison.OrdinalIgnoreCase))
            throw new UpdateError("安装包校验失败，请重新下载。");
    }

    // Deny writers and delete/rename through CreateProcess and NSIS extraction.
    internal static async Task Launch(UpdateRelease release,string path,Func<string,int,CancellationToken,Task> start,CancellationToken token){
        using var locked=new FileStream(path,FileMode.Open,FileAccess.Read,FileShare.Read,65536,FileOptions.Asynchronous);
        Verify(release.Package,locked.Length,await SHA256.HashDataAsync(locked,token));
        token.ThrowIfCancellationRequested();
        await start(path,release.Build,token);
    }
    public void Dispose()=>http.Dispose();
}
