using System.Runtime.CompilerServices;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text.Json;
using System.Text.Json.Serialization;

[assembly:InternalsVisibleTo("LooppixMeter.Checks")]
[assembly:InternalsVisibleTo("LooppixMeter.Sign")]
[assembly:InternalsVisibleTo("LooppixMeter")]
[assembly:InternalsVisibleTo("LooppixMeter.VisualChecks")]
namespace LooppixMeter.Core;

public static class MeterVersion {
    static readonly Version Number=typeof(MeterVersion).Assembly.GetName().Version!;
    public static string Name=>Number.ToString(3);
    public static int Build=>Number.Revision;
}

public sealed record UpdatePackage(Uri Url,long Bytes,string Sha256);
public sealed record UpdateRelease(int SchemaVersion,string Channel,string Version,int Build,
    DateTimeOffset PublishedAt,string Notes,Uri ReleasePageUrl,UpdatePackage X64,UpdatePackage Arm64) {
    [JsonIgnore] public UpdatePackage Package=>RuntimeInformation.OSArchitecture switch {
        Architecture.X64=>X64, Architecture.Arm64=>Arm64,
        _=>throw new UpdateError("更新只支持 x64 和 ARM64 Windows。")
    };
}

public sealed class UpdateError(string message):Exception(message);
internal sealed record Envelope(string KeyId,byte[] Payload,byte[] Signature);

internal static class UpdateManifest {
    // Only Base64 SubjectPublicKeyInfo, never a private key. Empty slots are disabled.
    internal static readonly Dictionary<string,string> Keys=new() {
        ["primary"]="MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAENUoN+KjXHuaeegV/VFoV+eLOGJJJvDxbOdzEofqwSD4YWd35gs069R36kGtsKhOH29/157XAfMdMPOzr8HhhJA==",
        ["backup"]="MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEYsuQ+rvdtIlxM+xj1agKeSCgswyXTotSnWZ4L78ULEPbQ9lSRlPKZonj1zkKCOa8IeU7P0G16FiNIzmeeYXfWg=="
    };
    internal static readonly Uri[] Sources=[
        new("https://github.com/simpleson-bot/looppix-meter/releases/download/update-channel/update-v1.json")
    ];
    internal const int MaxBytes=64*1024;
    internal static readonly JsonSerializerOptions Json=new(JsonSerializerDefaults.General){
        PropertyNamingPolicy=JsonNamingPolicy.CamelCase,AllowDuplicateProperties=false,
        UnmappedMemberHandling=JsonUnmappedMemberHandling.Disallow,RespectRequiredConstructorParameters=true,
        RespectNullableAnnotations=true,MaxDepth=6
    };
    internal static void CheckUrl(Uri url){
        if(!url.IsAbsoluteUri||url.Scheme!="https"||!url.IsDefaultPort||url.UserInfo!=""||
           url.IdnHost is not ("github.com" or "release-assets.githubusercontent.com"))
            throw new UpdateError("更新链接不在允许的 HTTPS 地址中。");
    }
    internal static byte[] Sign(byte[] payload,string id,ECDsa signer,IReadOnlyDictionary<string,string> keys){
        var signature=signer.SignData(payload,HashAlgorithmName.SHA256,DSASignatureFormat.IeeeP1363FixedFieldConcatenation);
        var bytes=JsonSerializer.SerializeToUtf8Bytes(new Envelope(id,payload,signature),Json);
        var release=Verify(bytes,keys);
        if(release.Build!=MeterVersion.Build||release.Version!=MeterVersion.Name)
            throw new UpdateError("清单版本与本次构建不一致。");
        return bytes;
    }
    internal static UpdateRelease Verify(byte[] data,IReadOnlyDictionary<string,string> keys){
        if(data.Length>MaxBytes)throw new UpdateError("更新清单过大。");
        var envelope=JsonSerializer.Deserialize<Envelope>(data,Json);
        if(envelope is null||!keys.TryGetValue(envelope.KeyId,out var encoded)||string.IsNullOrWhiteSpace(encoded))
            throw new UpdateError("无法识别更新签名的密钥。");
        using var key=ECDsa.Create();
        var spki=Convert.FromBase64String(encoded);
        key.ImportSubjectPublicKeyInfo(spki,out int read);
        if(read!=spki.Length||key.ExportParameters(false).Curve.Oid.Value!=ECCurve.NamedCurves.nistP256.Oid.Value||
           !key.VerifyData(envelope.Payload,envelope.Signature,HashAlgorithmName.SHA256,DSASignatureFormat.IeeeP1363FixedFieldConcatenation))
            throw new UpdateError("更新清单签名不正确。");
        var release=JsonSerializer.Deserialize<UpdateRelease>(envelope.Payload,Json);
        if(release is null||release.SchemaVersion!=1||release.Channel!="beta"||release.Build<=0||
           !Version.TryParse(release.Version,out var v)||v.Build<0||v.Revision!=-1||
           release.PublishedAt==default||string.IsNullOrWhiteSpace(release.Notes)||
           release.Notes.Any(c=>char.IsControl(c)&&c is not ('\r' or '\n' or '\t')))
            throw new UpdateError("更新清单的格式或渠道不正确。");
        CheckUrl(release.ReleasePageUrl);
        foreach(var package in new[]{release.X64,release.Arm64}){
            CheckUrl(package.Url);
            if(package.Bytes is <=0 or >int.MaxValue||package.Sha256.Length!=64||!package.Sha256.All(Uri.IsHexDigit))
                throw new UpdateError("安装包信息不完整。");
        }
        return release;
    }
}
