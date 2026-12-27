using System.Buffers.Binary;
using System.Globalization;
using System.Security.Cryptography;
namespace LooppixMeter.Core;

// Built-in list of networks (AS numbers) whose main business is hosting, from ipverse/as-metadata (CC0 1.0).
// Made by Windows/Scripts/update-hosting-asns.py, used offline only. A damaged or missing list counts as empty:
// the check then relies on proxycheck alone.
public static class HostingNetworks {
    public const string ResourceName="hosting-asns.bin";
    static readonly Lazy<uint[]> List=new(()=>{
        try {
            using var stream=typeof(HostingNetworks).Assembly.GetManifestResourceStream(ResourceName);
            if(stream is null)return [];
            var data=new byte[stream.Length];
            stream.ReadExactly(data);
            return Read(data);
        }catch{return [];}
    });
    public static int Count=>List.Value.Length;
    public static bool Contains(uint? asn)=>asn is {} n&&Array.BinarySearch(List.Value,n)>=0;

    // "LPXASN01", count, SHA-256 of the rest, then ascending differences as LEB128. Anything unexpected gives an empty list.
    public static uint[] Read(ReadOnlySpan<byte> data) {
        const int header=44;
        if(data.Length<header||!data[..8].SequenceEqual("LPXASN01"u8)||!SHA256.HashData(data[header..]).AsSpan().SequenceEqual(data[12..header]))return [];
        var body=data[header..];
        var count=BinaryPrimitives.ReadUInt32LittleEndian(data[8..]);
        if(count>body.Length)return [];
        var list=new uint[count];
        ulong last=0;
        var at=0;
        for(var i=0;i<list.Length;i++) {
            ulong step=0;
            for(var shift=0;;shift+=7) {
                if(at>=body.Length||shift>28)return [];
                var b=body[at++];
                step|=(ulong)(b&0x7f)<<shift;
                if(b<0x80)break;
            }
            last+=step;
            if(step==0||last>uint.MaxValue)return [];
            list[i]=(uint)last;
        }
        return at==body.Length?list:[];
    }

    // proxycheck writes "AS24940". Any other form counts as unknown.
    public static uint? ParseAsn(string? text) {
        var value=text?.Trim()??"";
        return value.StartsWith("AS",StringComparison.OrdinalIgnoreCase)&&uint.TryParse(value.AsSpan(2),NumberStyles.None,CultureInfo.InvariantCulture,out var n)&&n>0?n:null;
    }
}
