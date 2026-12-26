using System.Diagnostics;
using System.Text;
using System.Text.Json;
namespace LooppixMeter.Core;
public sealed class ReaderException(MeterState state) : Exception(state.ToString()) { public MeterState State {get;}=state; }
public sealed class RpcClient {
    public async Task<Snapshot> FetchAsync(string path,CancellationToken cancellation=default,TimeSpan? timeout=null,IReadOnlyList<string>? prefixArguments=null) {
        using var deadline=CancellationTokenSource.CreateLinkedTokenSource(cancellation);deadline.CancelAfter(timeout??TimeSpan.FromSeconds(20));var token=deadline.Token;
        var start=new ProcessStartInfo(path){UseShellExecute=false,RedirectStandardInput=true,RedirectStandardOutput=true,RedirectStandardError=true,CreateNoWindow=true};
        foreach(var arg in prefixArguments??[])start.ArgumentList.Add(arg);
        start.ArgumentList.Add("app-server");start.ArgumentList.Add("--listen");start.ArgumentList.Add("stdio://");
        start.Environment["PATH"]=Path.GetDirectoryName(path)+Path.PathSeparator+Environment.GetEnvironmentVariable("PATH");
        using var process=new Process{StartInfo=start};
        try {
            token.ThrowIfCancellationRequested();
            if(!process.Start())throw new ReaderException(MeterState.Unavailable);
            process.ErrorDataReceived+=(_,_)=>{};process.BeginErrorReadLine();
            using var cancel=token.Register(()=>Kill(process));
            using var job=WindowsJob.Attach(process);
            var lines=new BoundedLines(process.StandardOutput.BaseStream);
            async Task Send(object obj){var s=JsonSerializer.Serialize(obj);await process.StandardInput.WriteLineAsync(s.AsMemory(),token);await process.StandardInput.FlushAsync(token);}
            async Task<JsonElement> Response(int id) {
                while(true) {
                    var line=await lines.ReadAsync(token);if(line is null)throw new ReaderException(MeterState.Unavailable);
                    JsonDocument doc;try{doc=JsonDocument.Parse(line);}catch(JsonException){continue;}
                    using(doc){var m=doc.RootElement;if(m.Get("id").Num()!=id)continue;
                        if(m.Get("error") is {ValueKind:JsonValueKind.Object} e){var message=e.Get("message").Str()?.ToLowerInvariant()??"";throw new ReaderException(new[]{"auth","login","unauthorized","sign in","not logged"}.Any(message.Contains)?MeterState.Login:MeterState.Unavailable);}
                        var result=m.Get("result");if(result.ValueKind!=JsonValueKind.Object)throw new ReaderException(MeterState.Unavailable);return result.Clone();
                    }
                }
            }
            await Send(new{id=1,method="initialize",@params=new{clientInfo=new{name="looppix_meter",title="Looppix Meter",version=MeterVersion.Name}}});await Response(1);
            await Send(new{method="initialized",@params=new{}});await Send(new{id=2,method="account/rateLimits/read"});return QuotaParser.Parse(await Response(2));
        }
        // Cancelling stops the process, which can look like a broken reply before the cancellation itself is seen.
        catch(Exception e) when(e is not OperationCanceledException&&cancellation.IsCancellationRequested){throw new OperationCanceledException(cancellation);}
        catch(OperationCanceledException) when(!cancellation.IsCancellationRequested){throw new ReaderException(MeterState.Unavailable);}
        catch(Exception e) when(e is not ReaderException && e is not OperationCanceledException){throw new ReaderException(File.Exists(path)?MeterState.Unavailable:MeterState.Missing);}
        finally {Kill(process);try{if(process.Id>0)await process.WaitForExitAsync().WaitAsync(TimeSpan.FromSeconds(2));}catch{} }
    }
    static void Kill(Process p){try{if(!p.HasExited)p.Kill(entireProcessTree:true);}catch{}}
    sealed class BoundedLines(Stream stream) {
        readonly byte[] buffer=new byte[8192];int offset,count;
        public async Task<string?> ReadAsync(CancellationToken ct){using var line=new MemoryStream();while(true){if(offset>=count){count=await stream.ReadAsync(buffer,ct);offset=0;if(count==0)return line.Length>0?Encoding.UTF8.GetString(line.ToArray()):null;}var end=Array.IndexOf(buffer,(byte)10,offset,count-offset);var length=(end<0?count:end)-offset;if(line.Length+length>4_000_000)throw new ReaderException(MeterState.Unavailable);line.Write(buffer,offset,length);offset+=length;if(end>=0){offset++;return Encoding.UTF8.GetString(line.ToArray());}}}
    }
}
