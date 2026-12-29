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

    async Task<HttpResponseMessage> Get(Uri url,CancellationToken token,string notFoundKey,Action? waiting=null){
        for(int hops=0;hops<=5;hops++){
            UpdateManifest.CheckUrl(url);
            waiting?.Invoke();
            var response=await http.GetAsync(url,HttpCompletionOption.ResponseHeadersRead,token);
            if(response.StatusCode==HttpStatusCode.OK)return response;
            using(response){
                if(response.StatusCode==HttpStatusCode.NotFound)throw new UpdateError(()=>I18n.T(notFoundKey));
                if((int)response.StatusCode is not (301 or 302 or 303 or 307 or 308)||response.Headers.Location is not {} next) {
                    var statusCode=(int)response.StatusCode;
                    throw new UpdateError(()=>I18n.F("update.err.httpStatus",("code",statusCode)));
                }
                url=new Uri(url,next);
            }
        }
        throw new UpdateError(()=>I18n.T("update.err.tooManyRedirects"));
    }

    internal async Task<UpdateRelease?> Check(CancellationToken token){
        if(!Enabled)return null;
        foreach(var url in UpdateManifest.Sources){
            try{
                using var response=await Get(url,token,"update.err.notFound");
                if(response.Content.Headers.ContentLength>UpdateManifest.MaxBytes)throw new UpdateError(()=>I18n.T("update.err.manifestTooLarge"));
                using var source=await response.Content.ReadAsStreamAsync(token);
                var bytes=new byte[UpdateManifest.MaxBytes+1];
                int n=await source.ReadAtLeastAsync(bytes,bytes.Length,false,token);
                var release=UpdateManifest.Verify(bytes[..n],trusted);
                return release.Build>MeterVersion.Build?release:null;
            }catch(Exception)when(!token.IsCancellationRequested&&url!=UpdateManifest.Sources[^1]){}
        }
        throw new UpdateError(()=>I18n.T("update.err.noSources"));
    }

    internal async Task Download(UpdatePackage package,string path,Action<long> progress,CancellationToken token){
        using var silence=CancellationTokenSource.CreateLinkedTokenSource(token);
        try{await Receive(package,path,progress,silence,token);}
        catch(OperationCanceledException)when(silence.IsCancellationRequested&&!token.IsCancellationRequested){
            throw new UpdateError(()=>I18n.T("update.err.stalled"));
        }
    }

    async Task Receive(UpdatePackage package,string path,Action<long> progress,CancellationTokenSource silence,CancellationToken token){
        using var response=await Get(package.Url,silence.Token,"update.err.packageNotFound",()=>silence.CancelAfter(Stall));
        if(response.Content.Headers.ContentLength is long length&&length!=package.Bytes)throw new UpdateError(()=>I18n.T("update.err.sizeMismatch"));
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
            if(total>package.Bytes)throw new UpdateError(()=>I18n.T("update.err.sizeOverflow"));
            hash.AppendData(buffer,0,n);
            await target.WriteAsync(buffer.AsMemory(0,n),token);
            progress(total);
        }
        await target.FlushAsync(token);
        Verify(package,total,hash.GetHashAndReset());
    }

    static void Verify(UpdatePackage package,long size,byte[] hash){
        if(size!=package.Bytes)throw new UpdateError(()=>I18n.T("update.err.incomplete"));
        if(!Convert.ToHexString(hash).Equals(package.Sha256,StringComparison.OrdinalIgnoreCase))
            throw new UpdateError(()=>I18n.T("update.err.checksum"));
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
