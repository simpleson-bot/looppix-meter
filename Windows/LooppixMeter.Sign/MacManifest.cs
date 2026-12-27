using System.Globalization;
using System.Security.Cryptography;
using System.Text.Encodings.Web;
using System.Text.Json;
using System.Text.RegularExpressions;
using LooppixMeter.Core;

// Linked only into the signing tool and its checks. Keep the original URL text until validated.
internal sealed record MacRelease(int SchemaVersion,string Platform,string Channel,string Version,int Build,
    string PublishedAt,string Notes,string ReleasePageUrl);

internal static class MacManifest {
    internal const string Page="https://github.com/simpleson-bot/looppix-meter/releases/tag/";
    static readonly JsonSerializerOptions Pretty=new(UpdateManifest.Json){
        WriteIndented=true,Encoder=JavaScriptEncoder.UnsafeRelaxedJsonEscaping
    };

    internal static int BuildNumber(string text)=>
        int.TryParse(text,NumberStyles.None,CultureInfo.InvariantCulture,out var number)&&number>0&&
        text.All(char.IsAsciiDigit)?number:throw new UpdateError("Mac 构建号必须是正整数。");

    internal static byte[] Draft(string tag,string notes,string version,int build){
        var release=new MacRelease(1,"mac","beta",version,build,
            DateTimeOffset.UtcNow.ToString("O",CultureInfo.InvariantCulture),notes,Page+tag);
        var payload=JsonSerializer.SerializeToUtf8Bytes(release,Pretty);
        Read(payload);
        return payload;
    }

    static MacRelease Read(byte[] payload){
        if(payload.Length>UpdateManifest.MaxBytes)throw new UpdateError("更新清单过大。");
        var r=JsonSerializer.Deserialize<MacRelease>(payload,UpdateManifest.Json);
        if(r is null||r.SchemaVersion!=1||r.Platform!="mac"||r.Channel!="beta"||r.Build<=0||
           !Regex.IsMatch(r.Version,@"\A[0-9]+\.[0-9]+\.[0-9]+\z")||!Version.TryParse(r.Version,out _)||
           !Regex.IsMatch(r.PublishedAt,@"\A[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(\.[0-9]{1,7})?(Z|[+-][0-9]{2}:[0-9]{2})\z")||
           !DateTimeOffset.TryParse(r.PublishedAt,CultureInfo.InvariantCulture,DateTimeStyles.None,out var date)||date==default||
           string.IsNullOrWhiteSpace(r.Notes)||r.Notes.Any(c=>char.IsControl(c)&&c is not ('\r' or '\n' or '\t')))
            throw new UpdateError("Mac 更新清单的格式或渠道不正确。");
        if(!r.ReleasePageUrl.StartsWith(Page,StringComparison.Ordinal)||
           !Regex.IsMatch(r.ReleasePageUrl[Page.Length..],@"\A[A-Za-z0-9._~-]+\z")||
           r.ReleasePageUrl[Page.Length..]=="."||r.ReleasePageUrl.Contains("..",StringComparison.Ordinal))
            throw new UpdateError("Mac 更新链接必须指向本仓库的单个发布标签。");
        return r;
    }

    internal static byte[] Sign(byte[] payload,string id,ECDsa signer,IReadOnlyDictionary<string,string> keys,
                                string expectedVersion,int expectedBuild){
        var draft=Read(payload);
        if(draft.Version!=expectedVersion||draft.Build!=expectedBuild)
            throw new UpdateError("Mac 草稿与指定的版本号或构建号不一致。");
        var signature=signer.SignData(payload,HashAlgorithmName.SHA256,DSASignatureFormat.IeeeP1363FixedFieldConcatenation);
        var bytes=JsonSerializer.SerializeToUtf8Bytes(new Envelope(id,payload,signature),UpdateManifest.Json);
        if(Verify(bytes,keys)!=draft)throw new UpdateError("签名后复核 Mac 清单失败。");
        return bytes;
    }

    internal static MacRelease Verify(byte[] bytes,IReadOnlyDictionary<string,string> keys){
        if(bytes.Length>UpdateManifest.MaxBytes)throw new UpdateError("更新清单过大。");
        var envelope=JsonSerializer.Deserialize<Envelope>(bytes,UpdateManifest.Json);
        if(envelope is null||!keys.TryGetValue(envelope.KeyId,out var encoded)||string.IsNullOrWhiteSpace(encoded))
            throw new UpdateError("无法识别更新签名的密钥。");
        using var key=ECDsa.Create();
        var spki=Convert.FromBase64String(encoded);
        key.ImportSubjectPublicKeyInfo(spki,out int read);
        if(read!=spki.Length||key.ExportParameters(false).Curve.Oid.Value!=ECCurve.NamedCurves.nistP256.Oid.Value||
           envelope.Signature.Length!=64||
           !key.VerifyData(envelope.Payload,envelope.Signature,HashAlgorithmName.SHA256,DSASignatureFormat.IeeeP1363FixedFieldConcatenation))
            throw new UpdateError("更新清单签名不正确。");
        return Read(envelope.Payload);
    }
}
