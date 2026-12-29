using System.Diagnostics;
using System.Globalization;
using System.Net;
using System.Net.Http;
using System.Net.Sockets;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;
using System.Text.RegularExpressions;
namespace LooppixMeter.Core;

public enum PurityState { Idle, Checking, Ready, Offline, QuotaExhausted, RateLimited, NeedsKey, InvalidKey, KeyUnreadable, Denied, Failed }
public enum PurityGrade { APlus, A, B, C, D, F, Unknown }
public enum PurityKeyState { Missing, Ready, Unreadable }
public enum PuritySiteStatus { SameExit, DifferentExit, UnsupportedRegion, Silent }
public enum PurityLineKind { RotatingExits, Residential, Datacenter, Business, Unknown, Other }

// Short is used when several reasons share the line.
public sealed record PurityDeduction(string Reason,int Points,string Short);
// The highest score a result can still reach, whatever the deductions are.
public sealed record PurityCap(string Reason,int Max,string Short);
// SameExit is null without a response. Status alone cannot tell, because an unsupported region hides a different exit.
public sealed record PuritySite(string Name,long? LatencyMs,string? CountryCode,PuritySiteStatus Status,bool? SameExit=null) {
    public string? CountryName=>PurityText.CountryName(CountryCode);
    public string Country=>PurityText.ChineseCountry(CountryCode);
}

// One site while a check is running. It never carries the address, and says nothing about matching exits:
// that can only be judged once every site is done.
public enum PurityStepState { Waiting, Answered, Silent }
public sealed record PurityStep(string Name,PurityStepState State=PurityStepState.Waiting,long? LatencyMs=null,string? CountryCode=null);

public sealed record PurityResult(
    [property:JsonIgnore] string? Ip,
    DateTimeOffset CheckedAt,
    string? CountryCode=null,
    string? Region=null,
    string? City=null,
    string? Provider=null,
    string? NetworkType=null,
    bool? Proxy=null,
    bool? Vpn=null,
    bool? Tor=null,
    bool? Hosting=null,
    bool? Compromised=null,
    bool? Warp=null,
    int ExitCount=1,
    uint? Asn=null,
    bool Attacked=false) {
    public string? Provider {get=>PurityText.External(field,Ip);init;}=Provider;
    public string? Region {get=>PurityText.External(field,Ip);init;}=Region;
    public string? City {get=>PurityText.External(field,Ip);init;}=City;
    public IReadOnlyList<PuritySite> Sites {get;init;}=[];
    public string MaskedIp=>IpAddressValidator.Mask(Ip);
    public override string ToString()=>$"PurityResult ({MaskedIp}, {Grade})";
    public string? CountryName=>PurityText.CountryName(CountryCode);
    public string Country=>PurityText.ChineseCountry(CountryCode);
    public bool? Supported=>PurityEvaluator.Supported(CountryCode);
    public bool? VpnOrProxy=>Vpn|Proxy;
    public bool Datacenter=>PurityEvaluator.Datacenter(this);
    public PurityLineKind LineKind=>PurityEvaluator.LineKind(this);
    public string LineType=>PurityText.LineType(LineKind);
    public int SilentSiteCount=>Sites.Count(s=>s.Status==PuritySiteStatus.Silent||s.SameExit is null);
    public bool AllSitesConsistent=>Sites.Count>0&&ExitCount==1&&SilentSiteCount==0;
    public IReadOnlyList<PurityDeduction> Deductions=>PurityEvaluator.Deductions(this);
    // Only a cap that really lowers the score; null otherwise.
    public PurityCap? Cap=>PurityEvaluator.Cap(this);
    public int? Score=>PurityEvaluator.Score(this);
    public PurityGrade Grade=>PurityEvaluator.Grade(Score);
}

public static class PurityText {
    // Bound the search to the display line. An address may be next to a label, brackets or a port.
    internal static string? External(string? value,string? ip){
        var text=PlaceNames.Clean(value);
        if(text==null||!text.Contains(':')&&!text.Contains('.')||!IPAddress.TryParse(ip,out var exit))return text;
        exit=exit.MapToIPv6();
        for(int i=0;i<text.Length;i++){
            if(!char.IsAsciiHexDigit(text[i])&&text[i]!=':')continue;
            var end=i;
            while(end<text.Length&&(char.IsAsciiHexDigit(text[end])||text[end] is ':' or '.'))end++;
            for(int j=end;j>=i+2;j--){
                var part=text.AsSpan(i,j-i);
                if(!part.ContainsAny(':','.')||!IPAddress.TryParse(part,out var candidate)||!candidate.MapToIPv6().Equals(exit))continue;
                text=text.Remove(i,j-i);
                i--;
                break;
            }
        }
        return PlaceNames.Clean(text);
    }

    public static string Title(PurityState state,PurityGrade? grade=null)=>state switch {
        PurityState.Idle=>"还没检测",
        PurityState.Checking=>"正在检测",
        PurityState.Ready=>GradeTitle(grade??PurityGrade.Unknown),
        PurityState.Offline=>"当前没有网络",
        PurityState.QuotaExhausted=>"检测次数已用完",
        PurityState.RateLimited=>"检测太频繁",
        PurityState.NeedsKey=>"需要密钥",
        PurityState.InvalidKey=>"密钥无效",
        PurityState.KeyUnreadable=>"密钥读不出来",
        PurityState.Denied=>"请求被拒绝",
        _=>"检测失败"
    };
    public static string Detail(PurityState state)=>state switch {
        PurityState.Idle=>"点“检测”后，会访问 6 个 AI 相关网站，看它们看到的出口是否一致，再把出口地址发给 proxycheck.io 查询。结果不保存，退出就清除。",
        PurityState.Checking=>"正在访问 6 个网站并查询线路标记，最多等 20 秒。",
        PurityState.Ready=>"检测结果仅供参考。",
        PurityState.Offline=>"连上网络后，再点一次“检测”。",
        PurityState.QuotaExhausted=>"proxycheck.io 的免费次数用完了。请明天再试，或在设置里填入自己的密钥。",
        PurityState.RateLimited=>"proxycheck.io 提示请求太快。请稍等一会儿再检测。",
        PurityState.NeedsKey=>"proxycheck.io 拒绝了未登记的 VPN 或代理地址。填入自己的免费密钥后可再试。",
        PurityState.InvalidKey=>"proxycheck.io 不认已保存的密钥。请到设置里重新填写，或清除后再试。",
        PurityState.KeyUnreadable=>"已保存的密钥读不出来，请到设置里清除后重填。",
        PurityState.Denied=>"proxycheck.io 没有说明原因。请稍后再试，或换一个网络。",
        _=>"没能完成查询。请检查网络，稍后再试。"
    };
    public static string GradeTitle(PurityGrade grade)=>grade switch {
        PurityGrade.APlus=>"A+",
        PurityGrade.Unknown=>"无法判断",
        _=>grade.ToString()
    };
    // proxycheck v3, Network Types: https://proxycheck.io/api/
    public static string LineType(PurityLineKind kind)=>kind switch {
        PurityLineKind.RotatingExits=>"多个出口轮换",
        PurityLineKind.Residential=>"家庭宽带",
        PurityLineKind.Datacenter=>"机房线路",
        PurityLineKind.Business=>"商业宽带",
        PurityLineKind.Unknown=>NotFound,
        _=>"其他线路"
    };
    public static string LineType(PurityResult r)=>LineType(r.LineKind);
    public static string SiteStatus(PuritySiteStatus status)=>status switch {
        PuritySiteStatus.SameExit=>"一致",
        PuritySiteStatus.DifferentExit=>"出口不同",
        PuritySiteStatus.UnsupportedRegion=>"不支持地区",
        _=>"无响应"
    };
    public static string Flag(bool? value)=>value switch {true=>"是",false=>"否",_=>"未知"};
    public static string ScoreSpoken(int? score)=>score is {} n?$"纯净度 {n}，满分 {PurityEvaluator.FullScore}，越高越干净":"数值未知";
    public static string? CountryName(string? code) {
        if(PurityParser.CountryCode(code) is not {} valid)return null;
        switch(valid) {
            // Windows spells these out in full, which does not fit the rows.
            case "CN":return "中国大陆";
            case "HK":return "中国香港";
            case "MO":return "中国澳门";
            case "TW":return "中国台湾";
        }
        try {
            var name=new RegionInfo("zh-Hans-"+valid).NativeName;
            return name.Any(c=>c is >='\u4e00' and <='\u9fff')?name:valid;
        }catch(ArgumentException){return null;}
    }
    public static string ChineseCountry(string? code)=>CountryName(code)??"未知";
    static int Silent(PurityResult r)=>r.SilentSiteCount;
    // A score based on fewer sites must say so before anything else, with the cap when that is what limits the score.
    static string Detail(PurityResult r,string reasons,string between,Func<PurityCap,string> cap) {
        var gap=Silent(r) is >0 and var n?$"有 {n} 个网站没响应，结果可能不完整":"";
        if(r.Cap is {} limit) {
            if(limit.Max==PurityEvaluator.SilentMax)gap+=cap(limit with{Reason="",Short=""});
            else reasons+=(reasons==""?"":between)+cap(limit)+(limit.Max==PurityEvaluator.UnconfirmedMax?"，这不代表线路有问题":"");
        }
        return gap==""?reasons==""?"没有发现问题":reasons:reasons==""?gap:gap+"。"+reasons;
    }
    public static string ResultDetail(PurityResult r)=>r.ExitCount==0?"出口无响应，请检查网络或节点":
        r.Score is null?MissingDetail(r):
        Detail(r,string.Join("，",r.Deductions.Select(d=>$"{(Brief(r)?d.Short:d.Reason)}（−{d.Points}）")),"，",c=>$"{(Brief(r)?c.Short:c.Reason)}（最高 {c.Max}）");
    static bool Brief(PurityResult r)=>r.Deductions.Count+(r.Cap is null?0:1)>2;
    // The same line for screen readers, without brackets and minus signs.
    public static string ResultSpoken(PurityResult r)=>r.ExitCount==0||r.Score is null?ResultDetail(r):
        Detail(r,string.Join("；",r.Deductions.Select(d=>$"{d.Reason}，扣 {d.Points} 分")),"；",c=>$"{c.Reason}，最高 {c.Max} 分");
    static string MissingDetail(PurityResult r) {
        var silent=Silent(r);
        var start=r.ExitCount>1?$"有 {r.ExitCount} 个不同出口，":"";
        if(silent>0)start+=$"有 {silent} 个网站没响应，";
        start+=start==""?"出口一致，但":"也";
        if(r.VpnOrProxy is null&&r.Hosting is null&&!r.Datacenter)return start+"没查到是不是 VPN 或机房，所以不打分。";
        var missing=new[]{(r.Vpn,"VPN"),(r.Proxy,"代理"),(r.Hosting,"机房"),(r.Tor,"Tor"),(r.Compromised,"滥用记录")}.Where(x=>x.Item1 is null).Select(x=>x.Item2);
        return start+$"没查到这些标记：{string.Join("、",missing)}，所以不打分。";
    }
    // proxycheck is asked only when at least one site answered.
    public static string CheckingTitle(IReadOnlyList<PurityStep>? steps)=>steps is not null&&steps.All(s=>s.State!=PurityStepState.Waiting)&&steps.Any(s=>s.State==PurityStepState.Answered)
        ?"正在查询线路标记":Title(PurityState.Checking);
    public static string StepValue(PurityStep s)=>s.State switch {
        PurityStepState.Waiting=>"等待中",PurityStepState.Silent=>"无响应",_=>CountryName(s.CountryCode)??NotFound
    };
    public static string StepSpoken(PurityStep s)=>s.State==PurityStepState.Answered
        ?$"{s.Name}，延迟 {s.LatencyMs} 毫秒，地区{StepValue(s)}。":$"{s.Name}，{StepValue(s)}。";
    public const string NotFound="没查到";
    // A residential line may still carry the data-centre mark that costs points.
    public static string Line(PurityResult r)=>r.Datacenter&&r.LineKind!=PurityLineKind.Datacenter?LineType(r.LineKind)+" · 识别为机房线路":LineType(r.LineKind);
    // City, else state or province, for reference only. Null when unknown or when it only repeats the country.
    public static string? Place(string? countryCode,string? city,string? region) {
        if(CountryName(countryCode) is not {} country)return null;
        var name=PlaceNames.City(countryCode,city)??PlaceNames.Region(countryCode,region);
        return name is null||name==country?null:name;
    }
    public static string? Place(PurityResult r)=>Place(r.CountryCode,r.City,r.Region);
    public static string Region(PurityResult r)=>Region(r,Place(r));
    // The panel passes a shortened place when the full one does not fit.
    public static string Region(PurityResult r,string? place)=>r.CountryName is not {} country?NotFound:
        country+(place is null?"":" · "+place)+(r.Supported==false?" · 不支持":" · 支持");
    public static string VpnProxy(PurityResult r)=>(r.Vpn,r.Proxy) switch {
        (true,true)=>"识别为 VPN 和代理",(true,_)=>"识别为 VPN",(_,true)=>"识别为代理",(false,false)=>"未发现",_=>NotFound
    };
    public static string TorAbuse(PurityResult r)=>(r.Tor,r.Compromised) switch {
        (false,false)=>"未发现",(null,null)=>NotFound,
        (true,true)=>"识别为 Tor，有滥用记录",(true,false)=>"识别为 Tor",(false,true)=>"有滥用记录",
        (true,null)=>"识别为 Tor，滥用记录没查到",(null,true)=>"有滥用记录，Tor 没查到",
        (false,null)=>"滥用记录没查到",(null,false)=>"Tor 没查到"
    };
    public static string WarpState(PurityResult r)=>r.Warp switch {true=>"已开启",false=>"未开启",_=>NotFound};
    // Counts exits, not the status words, so an unsupported region never hides a second exit.
    public static string SiteSummary(PurityResult r) {
        var same=r.Sites.Count(s=>s.SameExit==true);
        var silent=Silent(r);
        if(silent==r.Sites.Count)return "无响应";
        if(r.AllSitesConsistent)return "出口一致";
        var part=same>1?$"{same} 个一致":r.ExitCount>1?$"{r.ExitCount} 个不同出口":"1 个有响应";
        return silent==0?part:$"{part}，{silent} 个无响应";
    }
    public static string SiteValue(PuritySite s)=>s.Status!=PuritySiteStatus.SameExit?SiteStatus(s.Status):s.CountryName??NotFound;
    public static string SiteSpoken(PuritySite s) {
        if(s.Status==PuritySiteStatus.Silent||s.SameExit is null)return s.Name+"，无响应。";
        var place=s.CountryName is not {} country?"地区没查到":"地区"+country+(s.Status==PuritySiteStatus.UnsupportedRegion?"，不支持":"");
        return $"{s.Name}，延迟 {s.LatencyMs} 毫秒，{place}，{(s.SameExit==true?"出口一致":"出口不同")}。";
    }
}

public static class IpAddressValidator {
    static readonly Regex DottedQuad=new(@"^(?:0|[1-9]\d{0,2})\.(?:0|[1-9]\d{0,2})\.(?:0|[1-9]\d{0,2})\.(?:0|[1-9]\d{0,2})$",RegexOptions.Compiled);
    public static bool TryParsePublic(string? raw,out string normalized) {
        normalized="";
        var ip=raw?.Trim();
        if(ip is null||!ip.Contains(':'))return TryParsePublicIPv4(ip,out normalized);
        if(ip.Any(c=>c is not (':' or '.')&&!char.IsAsciiHexDigit(c))||!IPAddress.TryParse(ip,out var address)||address.AddressFamily!=AddressFamily.InterNetworkV6)return false;
        // Global unicast only. Exclude IETF special assignments, documentation, 6bone and 6to4.
        var b=address.GetAddressBytes();
        if((b[0]&0xe0)!=0x20||b is [0x20,0x01,0 or 1,..] or [0x20,0x01,0x0d,0xb8,..] or [0x20,0x02,..] or [0x3f,0xfe,..] or [0x3f,0xff,<0x10,..])return false;
        normalized=address.ToString();
        return true;
    }
    public static string Mask(string? ip) {
        if(ip is null)return "未知";
        if(!ip.Contains(':'))return MaskIPv4(ip);
        if(!IPAddress.TryParse(ip,out var address))return "*:*:*";
        var b=address.GetAddressBytes();
        return $"{b[0]*256+b[1]:x}:{b[2]*256+b[3]:x}:*";
    }
    public static bool TryParsePublicIPv4(string? raw,out string normalized) {
        normalized="";
        if(string.IsNullOrWhiteSpace(raw))return false;
        var trimmed=raw.Trim();
        if(!DottedQuad.IsMatch(trimmed))return false;
        if(!IPAddress.TryParse(trimmed,out var address)||address.AddressFamily!=AddressFamily.InterNetwork)return false;
        var canonical=address.ToString();
        if(!string.Equals(canonical,trimmed,StringComparison.Ordinal))return false;
        var b=address.GetAddressBytes();
        if(b.Length!=4)return false;
        if(IsNonPublicIPv4(b[0],b[1],b[2],b[3]))return false;
        normalized=canonical;
        return true;
    }
    static bool IsNonPublicIPv4(byte a,byte b,byte c,byte d) {
        if(a==0)return true;                                    // 0.0.0.0/8 current network
        if(a==10)return true;                                   // 10.0.0.0/8 private
        if(a==100&&b>=64&&b<=127)return true;                   // 100.64.0.0/10 CGNAT
        if(a==127)return true;                                  // 127.0.0.0/8 loopback
        if(a==169&&b==254)return true;                          // 169.254.0.0/16 link-local
        if(a==172&&b>=16&&b<=31)return true;                    // 172.16.0.0/12 private
        if(a==192&&b==0&&c==0)return true;                      // 192.0.0.0/24 IETF protocol
        if(a==192&&b==0&&c==2)return true;                      // 192.0.2.0/24 TEST-NET-1
        if(a==192&&b==88&&c==99)return true;                    // 192.88.99.0/24 6to4 relay
        if(a==192&&b==168)return true;                          // 192.168.0.0/16 private
        if(a==198&&(b==18||b==19))return true;                  // 198.18.0.0/15 benchmarking
        if(a==198&&b==51&&c==100)return true;                   // 198.51.100.0/24 TEST-NET-2
        if(a==203&&b==0&&c==113)return true;                    // 203.0.113.0/24 TEST-NET-3
        if(a>=224)return true;                                  // 224.0.0.0/4 multicast + 240.0.0.0/4 reserved + 255.255.255.255
        return false;
    }
    public static string MaskIPv4(string? ip) {
        if(string.IsNullOrWhiteSpace(ip))return "*.*.*.*";
        var trimmed=ip.Trim();
        if(!DottedQuad.IsMatch(trimmed)||!IPAddress.TryParse(trimmed,out var address)||address.AddressFamily!=AddressFamily.InterNetwork)return "*.*.*.*";
        var b=address.GetAddressBytes();
        return $"{b[0]}.{b[1]}.*.*";
    }
}

public static class PurityEvaluator {
    public static bool? Supported(string? code)=>code?.ToUpperInvariant() switch {
        null=>null,
        "CN" or "HK" or "MO" or "RU" or "BY" or "KP" or "IR" or "SY" or "CU" or "VE" or "AF" or "CF" or "SD" or "SS"=>false,
        _=>true
    };
    public static PurityGrade Grade(int? score)=>score switch {
        null=>PurityGrade.Unknown,
        >=90=>PurityGrade.APlus,
        >=80=>PurityGrade.A,
        >=68=>PurityGrade.B,
        >=52=>PurityGrade.C,
        >=35=>PurityGrade.D,
        _=>PurityGrade.F
    };
    // The place comes from proxycheck alone, so it stays only if the sites reached through the main exit name the same
    // country. A missing country on either side, or two main-exit sites that disagree, drops it.
    public static PurityResult CheckPlace(PurityResult r,string? lookupCountry) {
        var seen=r.Sites.Where(s=>s.SameExit==true&&s.CountryCode is not null).Select(s=>s.CountryCode).Distinct().ToArray();
        return lookupCountry is not null&&seen.Length==1&&seen[0]==lookupCountry?r:r with {Region=null,City=null};
    }
    static bool CanScore(PurityResult r)=>r is {ExitCount:>0,Proxy:not null,Vpn:not null,Tor:not null,Hosting:not null,Compromised:not null};
    public static int Limit(int score)=>Math.Clamp(score,10,99);
    public static int? Score(PurityResult r)=>r.ExitCount==0?20:CanScore(r)?Limit(Math.Min(Raw(r),Cap(r)?.Max??FullScore)):null;
    public const int FullScore=96;
    public const int TorMax=20,UnconfirmedMax=88,SilentMax=89;
    static int Raw(PurityResult r)=>FullScore-r.Deductions.Sum(d=>d.Points);
    static bool HomeType(PurityResult r)=>r.NetworkType?.Trim().ToLowerInvariant() is "residential" or "wireless";
    // proxycheck's own marks come first. The built-in list only fills in where it names no home or mobile network.
    public static bool Datacenter(PurityResult r)=>r.Hosting==true||!HomeType(r)&&
        (string.Equals(r.NetworkType?.Trim(),"hosting",StringComparison.OrdinalIgnoreCase)||HostingNetworks.Contains(r.Asn));
    public static PurityLineKind LineKind(PurityResult r)=>r.ExitCount>1?PurityLineKind.RotatingExits:r.NetworkType?.Trim().ToLowerInvariant() switch {
        "residential" or "wireless"=>PurityLineKind.Residential,
        _ when Datacenter(r)=>PurityLineKind.Datacenter,
        "business" when r.Hosting==false=>PurityLineKind.Business,
        null or ""=>PurityLineKind.Unknown,
        "business" when r.Hosting is null=>PurityLineKind.Unknown,
        _=>PurityLineKind.Other
    };
    // The lowest cap that applies, and only if the deductions leave more than that.
    public static PurityCap? Cap(PurityResult r) {
        if(!CanScore(r))return null;
        var silent=r.Sites.Count(s=>s.SameExit is null);
        var cap=r.Tor==true?new PurityCap("识别为 Tor",TorMax,"Tor"):
            !r.Datacenter&&!HomeType(r)?new("没法确认是家庭宽带",UnconfirmedMax,"没确认是家宽"):
            silent>0?new($"有 {silent} 个网站没响应",SilentMax,$"{silent} 个没响应"):null;
        return cap is not null&&Raw(r)>cap.Max?cap:null;
    }
    public static IReadOnlyList<PurityDeduction> Deductions(PurityResult r) {
        if(!CanScore(r))return [];
        var list=new List<PurityDeduction>();
        if(r.Supported==false)list.Add(new("地区不支持",50,"地区不支持"));
        if(r.VpnOrProxy==true)list.Add(new(PurityText.VpnProxy(r),32,r is {Vpn:true,Proxy:true}?"VPN 和代理":r.Vpn==true?"VPN":"代理"));
        if(r.ExitCount>=3)list.Add(new($"有 {r.ExitCount} 个不同出口",30,$"{r.ExitCount} 个出口"));
        if(r.Compromised==true)list.Add(new("有滥用记录",24,"滥用记录"));
        if(r.Datacenter)list.Add(new("机房线路",24,"机房"));
        if(r.ExitCount==2)list.Add(new("有 2 个不同出口",22,"2 个出口"));
        if(r.Warp==true)list.Add(new("WARP 已开启",8,"WARP"));
        if(r.Attacked)list.Add(new("有最近攻击记录",8,"攻击记录"));
        return list;
    }
}

public static class PurityParser {
    internal static string? CountryCode(string? value) {
        var code=value?.Trim().ToUpperInvariant();
        return code is {Length:2} and not ("XX" or "ZZ")&&code.All(char.IsAsciiLetter)?code:null;
    }
    public static (PurityState State,PurityResult? Result) ParseProxyCheck(string requestedIp,HttpStatusCode statusCode,string body,DateTimeOffset checkedAt,bool hasKey=false) {
        JsonDocument doc;
        try{doc=JsonDocument.Parse(body);}
        catch(JsonException) {
            return (ClassifyHttpStatus(statusCode,hasKey),null);
        }
        using(doc) {
            var root=doc.RootElement;
            if(root.ValueKind!=JsonValueKind.Object)return (ClassifyHttpStatus(statusCode,hasKey),null);
            var status=root.Get("status").Str()?.ToLowerInvariant();
            var message=root.Get("message").Str();
            if(status=="denied"||statusCode is HttpStatusCode.Unauthorized or HttpStatusCode.Forbidden or HttpStatusCode.TooManyRequests)
                return (ClassifyDenied(statusCode,message,hasKey),null);
            if(status=="error"||statusCode==HttpStatusCode.BadRequest)
                return (PurityState.Failed,null);
            if(statusCode!=HttpStatusCode.OK||(status!="ok"&&status!="warning"))
                return (PurityState.Failed,null);
            var entry=root.Get(requestedIp);
            if(entry.ValueKind==JsonValueKind.Undefined&&requestedIp.Contains(':')&&IPAddress.TryParse(requestedIp,out var requested)) {
                // The response may expand zero groups or change hex casing.
                foreach(var item in root.EnumerateObject())
                    if(IpAddressValidator.TryParsePublic(item.Name,out var canonical)&&canonical==requested.ToString()){entry=item.Value;break;}
            }
            if(entry.ValueKind!=JsonValueKind.Object)return (PurityState.Failed,null);
            var network=entry.Get("network");
            var location=entry.Get("location");
            var detections=entry.Get("detections");
            var provider=NonEmpty(network.Get("provider").Str())??NonEmpty(network.Get("organisation").Str());
            var result=new PurityResult(
                Ip:requestedIp,
                CountryCode:CountryCode(location.Get("country_code").Str()),
                Region:PlaceNames.Clean(location.Get("region_name")),
                City:PlaceNames.Clean(location.Get("city_name")),
                Provider:provider,
                NetworkType:NonEmpty(network.Get("type").Str()),
                Proxy:StrictBool(detections.Get("proxy")),
                Vpn:StrictBool(detections.Get("vpn")),
                Tor:StrictBool(detections.Get("tor")),
                Hosting:StrictBool(detections.Get("hosting")),
                Compromised:StrictBool(detections.Get("compromised")),
                Asn:ParseAsn(network.Get("asn")),
                Attacked:HasAttacks(entry.Get("attack_history")),
                CheckedAt:checkedAt);
            return (PurityState.Ready,result);
        }
    }
    static PurityState ClassifyHttpStatus(HttpStatusCode code,bool hasKey)=>
        code is HttpStatusCode.TooManyRequests or HttpStatusCode.Unauthorized or HttpStatusCode.Forbidden?ClassifyDenied(code,null,hasKey):PurityState.Failed;
    // Wording from https://proxycheck.io/api/ : "... blocked due to using a proxy server ... signup for an account to
    // re-enable access by proxy", "1,000 Free queries exhausted", "You're sending more than 200 requests per second".
    static PurityState ClassifyDenied(HttpStatusCode code,string? message,bool hasKey) {
        var lower=message?.ToLowerInvariant()??"";
        bool Says(params string[] words)=>words.Any(lower.Contains);
        if(Says("re-enable access by proxy","using a proxy server"))return PurityState.NeedsKey;
        if(Says("per second","too many requests","too fast"))return PurityState.RateLimited;
        if(Says("exhausted","daily limit","query limit"))return PurityState.QuotaExhausted;
        if(hasKey&&(code==HttpStatusCode.Unauthorized||Says("invalid api","invalid key","disabled key")))return PurityState.InvalidKey;
        return PurityState.Denied;
    }
    // An object such as {"login_attempt":2}. Null, missing or anything malformed counts as no record.
    static bool HasAttacks(JsonElement e)=>e.ValueKind==JsonValueKind.Object&&
        e.EnumerateObject().Any(p=>p.Value.ValueKind==JsonValueKind.Number&&p.Value.TryGetInt64(out var times)&&times>0);
    static uint? ParseAsn(JsonElement e) {
        try{return HostingNetworks.ParseAsn(e.Str());}
        catch(InvalidOperationException){return null;} // half of a surrogate pair
    }
    static string? NonEmpty(string? s)=>string.IsNullOrWhiteSpace(s)?null:s.Trim();
    static bool? StrictBool(JsonElement e)=>e.ValueKind switch {JsonValueKind.True=>true,JsonValueKind.False=>false,_=>null};
}

public interface IPurityKeyStore {
    bool HasKey {get;}
    PurityKeyState KeyState {get;}
    // Also true when only a leftover file remains.
    bool CanClear {get;}
    string? Load();
    (PurityKeyState State,string? Key) Read();
    void Save(string? key);
    void Clear();
}

public sealed class DpapiPurityKeyStore:IPurityKeyStore {
    static readonly byte[] Entropy="LooppixMeter.ProxyCheck.v1"u8.ToArray();
    readonly string filePath;
    public DpapiPurityKeyStore(string? filePath=null) {
        this.filePath=filePath??Path.Combine(Preferences.DataDirectory,"proxycheck.key.dat");
    }
    public bool HasKey=>Read().State==PurityKeyState.Ready;
    public PurityKeyState KeyState=>Read().State;
    public string? Load()=>Read().Key;
    public (PurityKeyState State,string? Key) Read() {
        try {
            var encrypted=File.ReadAllBytes(filePath);
            if(encrypted.Length==0||!OperatingSystem.IsWindows())return (PurityKeyState.Unreadable,null);
            var plain=ProtectedData.Unprotect(encrypted,Entropy,DataProtectionScope.CurrentUser);
            var key=Encoding.UTF8.GetString(plain).Trim();
            Array.Clear(plain);
            return string.IsNullOrEmpty(key)?(PurityKeyState.Unreadable,null):(PurityKeyState.Ready,key);
        }catch(Exception e){return (NotFound(e)?PurityKeyState.Missing:PurityKeyState.Unreadable,null);}
    }
    public bool CanClear {
        get {
            if(KeyState!=PurityKeyState.Missing)return true;
            try{using var leftover=File.OpenRead(filePath+".tmp");return true;}
            catch(Exception e){return !NotFound(e);}
        }
    }
    // Only a definite "not found" means there is no file; every other error means it is there but out of reach.
    static bool NotFound(Exception e)=>e is FileNotFoundException or DirectoryNotFoundException;
    public void Save(string? key) {
        if(string.IsNullOrWhiteSpace(key)){Clear();return;}
        if(!OperatingSystem.IsWindows())throw new PlatformNotSupportedException("DPAPI is only supported on Windows.");
        var plain=Encoding.UTF8.GetBytes(key.Trim());
        try {
            var encrypted=ProtectedData.Protect(plain,Entropy,DataProtectionScope.CurrentUser);
            var dir=Path.GetDirectoryName(filePath);
            if(!string.IsNullOrEmpty(dir))Directory.CreateDirectory(dir);
            var temp=filePath+".tmp";
            try {
                File.WriteAllBytes(temp,encrypted);
                File.Move(temp,filePath,true);
            }catch {
                try{File.Delete(temp);}catch{}
                throw;
            }
        }finally{Array.Clear(plain);}
    }
    public void Clear() {
        Exception? firstError=null;
        foreach(var path in new[]{filePath,filePath+".tmp"}) {
            try{File.Delete(path);}
            catch(Exception ex) when(NotFound(ex)) {}
            catch(Exception ex){firstError??=ex;}
        }
        if(firstError is not null)throw firstError;
    }
}

// Preview/testing store: stays in memory and never touches the real key file.
public sealed class MemoryPurityKeyStore:IPurityKeyStore {
    string? key;
    public PurityKeyState? ForcedState {get;set;}
    public bool FailClear {get;set;}
    public bool HasKey=>Read().State==PurityKeyState.Ready;
    public PurityKeyState KeyState=>Read().State;
    public bool CanClear=>KeyState!=PurityKeyState.Missing;
    public string? Load()=>Read().Key;
    public (PurityKeyState State,string? Key) Read()=>ForcedState is {} forced?(forced,forced==PurityKeyState.Ready?key:null):(key is null?(PurityKeyState.Missing,null):(PurityKeyState.Ready,key));
    public void Save(string? value){ForcedState=null;key=string.IsNullOrWhiteSpace(value)?null:value.Trim();}
    public void Clear(){if(FailClear)throw new IOException("Simulated clear failure");ForcedState=null;key=null;}
}

public sealed class PurityClient:IDisposable {
    public static readonly string UserAgent="LooppixMeter/"+MeterVersion.Name;
    public const int MaxResponseBytes=64*1024;
    public static readonly IReadOnlyList<(string Host,string Name)> Targets=Array.AsReadOnly(new[]{
        ("api.anthropic.com","Claude 接口"),("claude.ai","Claude 网页"),("platform.claude.com","Claude 控制台"),
        ("anthropic.auth0.com","Claude 登录"),("challenges.cloudflare.com","人机验证"),("chatgpt.com","ChatGPT")
    });
    readonly record struct Trace(string Name,string? Ip=null,long? LatencyMs=null,string? CountryCode=null,bool? Warp=null) {
        public PuritySite Site(string? mainIp)=>new(Name,LatencyMs,CountryCode,Ip is null?PuritySiteStatus.Silent:
            PurityEvaluator.Supported(CountryCode)==false?PuritySiteStatus.UnsupportedRegion:Ip==mainIp?PuritySiteStatus.SameExit:PuritySiteStatus.DifferentExit,Ip is null?null:Ip==mainIp);
        public PurityStep Step=>Ip is null?new(Name,PurityStepState.Silent):new(Name,PurityStepState.Answered,LatencyMs,CountryCode);
        public override string ToString()=>Name;
    }
    readonly HttpClient http;

    public PurityClient(HttpMessageHandler? handler=null) {
        var effectiveHandler=handler??CreateDefaultHandler();
        http=new HttpClient(effectiveHandler,disposeHandler:handler is null){Timeout=Timeout.InfiniteTimeSpan};
    }

    public static HttpMessageHandler CreateDefaultHandler()=>new SocketsHttpHandler {
        AllowAutoRedirect=false,
        UseCookies=false,
        // Never reuse a connection: after a VPN switch an old one would still leave through the previous route.
        PooledConnectionLifetime=TimeSpan.Zero,
        UseProxy=true,
        AutomaticDecompression=DecompressionMethods.None
    };

    public async Task<(PurityState State,PurityResult? Result)> CheckAsync(string? apiKey,CancellationToken cancellation=default,TimeSpan? timeout=null,DateTimeOffset? now=null,Action<PurityStep>? progress=null) {
        using var deadline=CancellationTokenSource.CreateLinkedTokenSource(cancellation);
        deadline.CancelAfter(timeout??TimeSpan.FromSeconds(20));
        var token=deadline.Token;
        cancellation.ThrowIfCancellationRequested();
        // WhenAll preserves the configured order, irrespective of which site responded first.
        var traces=await Task.WhenAll(Targets.Select(async t=>{
            var trace=await TraceAsync(t.Host,t.Name,token).ConfigureAwait(false);
            if(!cancellation.IsCancellationRequested)progress?.Invoke(trace.Step);
            return trace;
        })).ConfigureAwait(false);
        cancellation.ThrowIfCancellationRequested();
        var exits=traces.Where(t=>t.Ip is not null).GroupBy(t=>t.Ip).ToArray();
        var ip=exits.MaxBy(group=>group.Count())?.Key;
        var result=new PurityResult(ip,now??DateTimeOffset.Now,
            CountryCode:traces.FirstOrDefault(t=>t.CountryCode is not null).CountryCode,
            Warp:traces.FirstOrDefault(t=>t.Warp.HasValue).Warp,ExitCount:exits.Length) {
            Sites=traces.Select(t=>t.Site(ip)).ToArray()
        };
        if(ip is null)return token.IsCancellationRequested?(PurityState.Failed,null):(PurityState.Ready,result);
        try {
            token.ThrowIfCancellationRequested();
            var url=$"https://proxycheck.io/v3/{ip}?ver=24-June-2026&tag=0";
            if(!string.IsNullOrWhiteSpace(apiKey))url+="&key="+Uri.EscapeDataString(apiKey.Trim());
            var response=await GetBoundedAsync(url,token).WaitAsync(token).ConfigureAwait(false);
            token.ThrowIfCancellationRequested();
            if(!response.Ok)return (PurityState.Failed,result);
            var (state,lookup)=PurityParser.ParseProxyCheck(ip,response.StatusCode,response.Body,result.CheckedAt,!string.IsNullOrWhiteSpace(apiKey));
            if(lookup is null)return (state,result);
            var merged=lookup with {CountryCode=lookup.CountryCode??result.CountryCode,Warp=result.Warp,ExitCount=result.ExitCount,Sites=result.Sites};
            return (state,PurityEvaluator.CheckPlace(merged,lookup.CountryCode));
        }catch {
            // Never propagate a handler exception (including cancellation) containing the URL or key.
            cancellation.ThrowIfCancellationRequested();
            return (PurityState.Failed,result);
        }
    }

    async Task<Trace> TraceAsync(string host,string name,CancellationToken token) {
        using var site=CancellationTokenSource.CreateLinkedTokenSource(token);
        site.CancelAfter(TimeSpan.FromSeconds(5));
        var start=Stopwatch.GetTimestamp();
        try {
            var response=await GetBoundedAsync($"https://{host}/cdn-cgi/trace",site.Token).WaitAsync(site.Token).ConfigureAwait(false);
            var ms=(long)Stopwatch.GetElapsedTime(start).TotalMilliseconds;
            if(!response.Ok||(int)response.StatusCode is <200 or >=300||site.IsCancellationRequested)return new(name);
            string? rawIp=null,code=null;
            bool? warp=null;
            using var reader=new StringReader(response.Body);
            while(reader.ReadLine() is {} line) {
                var split=line.IndexOf('=');
                if(split<=0)continue;
                var value=line[(split+1)..].Trim();
                if(value.Length==0)continue;
                switch(line[..split]) {
                    case "ip":rawIp=value;break;
                    case "loc":code=PurityParser.CountryCode(value);break;
                    case "warp":warp=!value.Equals("off",StringComparison.OrdinalIgnoreCase);break;
                }
            }
            return IpAddressValidator.TryParsePublic(rawIp,out var ip)?new(name,ip,ms,code,warp):new(name);
        }catch {
            // One failed site does not cancel its peers. The caller handles external cancellation.
            return new(name);
        }
    }

    async Task<(bool Ok,HttpStatusCode StatusCode,string Body)> GetBoundedAsync(string url,CancellationToken ct) {
        using var request=new HttpRequestMessage(HttpMethod.Get,url);
        request.Headers.UserAgent.Clear();
        request.Headers.UserAgent.ParseAdd(UserAgent);
        using var response=await http.SendAsync(request,HttpCompletionOption.ResponseHeadersRead,ct).ConfigureAwait(false);
        var code=(int)response.StatusCode;
        if(code is >=300 and <400)return (false,response.StatusCode,"");
        if(response.Content.Headers.ContentLength is >MaxResponseBytes)return (false,response.StatusCode,"");
        await using var stream=await response.Content.ReadAsStreamAsync(ct).ConfigureAwait(false);
        var buffer=new byte[8192];
        using var ms=new MemoryStream();
        while(true) {
            // For chunked bodies read at most one extra byte to distinguish exactly 64 KiB from overflow.
            int remaining=MaxResponseBytes-(int)ms.Length;
            int n=await stream.ReadAsync(buffer.AsMemory(0,Math.Min(buffer.Length,remaining+1)),ct).ConfigureAwait(false);
            if(n==0)break;
            if(n>remaining)return (false,response.StatusCode,"");
            ms.Write(buffer,0,n);
        }
        return (true,response.StatusCode,Encoding.UTF8.GetString(ms.ToArray()));
    }

    public void Dispose(){http.Dispose();}
}

public sealed class PurityService:IDisposable {
    static readonly TimeSpan MinimumInterval=TimeSpan.FromSeconds(15);
    readonly PurityClient? client;
    readonly Func<string?,CancellationToken,DateTimeOffset,Action<PurityStep>,Task<(PurityState State,PurityResult? Result)>>? checker;
    readonly IPurityKeyStore? keyStore;
    readonly Func<DateTimeOffset> clock;
    readonly object gate=new();
    CancellationTokenSource? job;
    DateTimeOffset? lastAttempt;
    bool online=true,disposed,outdated;
    PurityState state=PurityState.Idle;
    (PurityState State,bool Outdated) beforeCheck;
    IReadOnlyList<PurityStep>? progress;

    public PurityState State {get{lock(gate)return state;}}
    public PurityResult? Result {get;private set;}
    public bool Busy {get;private set;}
    // A lookup failure may still carry fresh traces. Only retained results from earlier attempts are previous.
    public bool ResultIsPrevious {get{lock(gate)return Result is not null&&outdated;}}
    public TimeSpan RetryAfter {
        get {
            lock(gate) {
                if(lastAttempt is not {} prev)return TimeSpan.Zero;
                var elapsed=clock()-prev;
                return elapsed<TimeSpan.Zero||elapsed>=MinimumInterval?TimeSpan.Zero:MinimumInterval-elapsed;
            }
        }
    }
    public bool HasKey=>keyStore?.HasKey??false;
    public PurityKeyState KeyState=>keyStore?.KeyState??PurityKeyState.Missing;
    public bool CanClearKey=>keyStore?.CanClear??false;
    public PurityComparison Comparison {get;}=new();
    public string StatusTitle=>!ResultIsPrevious&&Result is {} r?PurityText.GradeTitle(r.Grade):PurityText.Title(State,Result?.Grade);
    public string StatusDetail=>State==PurityState.Ready&&Result is {} r?PurityText.ResultDetail(r):
        Result is not null&&!ResultIsPrevious?$"{PurityText.Title(State)}。{PurityText.Detail(State)}":PurityText.Detail(State);
    public event Action? Changed;
    // Sites of the running check only; gone as soon as it ends in any way. Never part of Result.
    public IReadOnlyList<PurityStep>? Progress {get{lock(gate)return Busy&&state==PurityState.Checking?progress:null;}}
    // Raised from worker threads, apart from Changed, so listeners can update single rows.
    public event Action? Progressed;

    public PurityService(PurityClient client,IPurityKeyStore keyStore,Func<DateTimeOffset>? clock=null)
        :this((key,ct,at,report)=>client.CheckAsync(key,ct,now:at,progress:report),keyStore,clock)=>this.client=client;

    // The checker replaces all web requests, so previews and layout checks run the real state flow offline.
    public PurityService(Func<string?,CancellationToken,DateTimeOffset,Task<(PurityState State,PurityResult? Result)>> checker,IPurityKeyStore keyStore,Func<DateTimeOffset>? clock=null)
        :this((key,ct,at,_)=>checker(key,ct,at),keyStore,clock) {}
    public PurityService(Func<string?,CancellationToken,DateTimeOffset,Action<PurityStep>,Task<(PurityState State,PurityResult? Result)>> checker,IPurityKeyStore keyStore,Func<DateTimeOffset>? clock=null) {
        this.checker=checker;
        this.keyStore=keyStore;
        this.clock=clock??(()=>DateTimeOffset.Now);
    }

    // Preview/testing constructor: never makes network requests.
    public PurityService(PurityResult? demo=null) {
        this.clock=()=>DateTimeOffset.Now;
        Result=demo;
        state=demo is null?PurityState.Idle:PurityState.Ready;
    }

    public Task CheckAsync() {
        CancellationTokenSource owner;
        DateTimeOffset now;
        string? key=null;
        long comparisonEpoch;
        lock(gate) {
            if(checker is null||disposed||Busy)return Task.CompletedTask;
            if(!online){state=PurityState.Offline;Changed?.Invoke();return Task.CompletedTask;}
            if(keyStore is not null) {
                var read=keyStore.Read();
                if(read.State==PurityKeyState.Unreadable) {
                    outdated=true;
                    state=PurityState.KeyUnreadable;
                    Changed?.Invoke();
                    return Task.CompletedTask;
                }
                key=read.Key;
            }
            now=clock();
            if(RetryAfter>TimeSpan.Zero)return Task.CompletedTask;
            Busy=true;
            lastAttempt=now;
            beforeCheck=(state,outdated);
            state=PurityState.Checking;
            outdated=true;
            progress=PurityClient.Targets.Select(t=>new PurityStep(t.Name)).ToArray();
            comparisonEpoch=Comparison.Epoch;
            owner=new();
            job=owner;
            Changed?.Invoke();
        }
        return RunCheckAsync(owner,now,key,comparisonEpoch);
    }

    async Task RunCheckAsync(CancellationTokenSource owner,DateTimeOffset startedAt,string? key,long comparisonEpoch) {
        using var lifetime=owner;
        await Task.Yield();
        PurityResult? completedForComparison=null;
        try {
            owner.Token.ThrowIfCancellationRequested();
            var (nextState,nextResult)=await checker!(key,owner.Token,startedAt,step=>Report(owner,step));
            lock(gate) {
                if(disposed||!ReferenceEquals(job,owner))return;
                state=nextState;
                if(nextResult is not null){Result=nextResult;outdated=false;}
                if(nextState==PurityState.Ready&&nextResult is not null)completedForComparison=nextResult;
            }
        }catch(OperationCanceledException) {}
        catch {
            lock(gate){if(!disposed&&ReferenceEquals(job,owner))state=PurityState.Failed;}
        }finally {
            lock(gate){if(ReferenceEquals(job,owner)){Busy=false;job=null;progress=null;}}
            if(completedForComparison is not null)Comparison.Record(completedForComparison,comparisonEpoch);
            Changed?.Invoke();
        }
    }

    // A cancelled or replaced check no longer owns the job, so whatever it still reports is dropped.
    void Report(CancellationTokenSource owner,PurityStep step) {
        lock(gate) {
            if(disposed||!ReferenceEquals(job,owner)||progress is null)return;
            progress=progress.Select(s=>s.Name==step.Name?step:s).ToArray();
        }
        Progressed?.Invoke();
    }

    public void Network(bool available) {
        CancellationTokenSource? toCancel=null;
        lock(gate) {
            if(disposed)return;
            online=available;
            if(!available) {
                toCancel=job;job=null;Busy=false;progress=null;
                state=PurityState.Offline;
                outdated=true;
            }else if(state==PurityState.Offline) {
                state=Result is not null?PurityState.Ready:PurityState.Idle;
            }
        }
        try{toCancel?.Cancel();}catch{}
        Changed?.Invoke();
        // Never auto-trigger CheckAsync on network recovery.
    }

    public void NetworkChanged() {
        CancellationTokenSource? toCancel=null;
        lock(gate) {
            if(disposed)return;
            if(job is not null) {
                toCancel=job;job=null;Busy=false;progress=null;
                state=!online?PurityState.Offline:Result is not null?PurityState.Ready:PurityState.Idle;
            }
            if(Result is not null)outdated=true;
        }
        try{toCancel?.Cancel();}catch{}
        Changed?.Invoke();
        // Never auto-trigger CheckAsync on network change or wake.
    }

    public void SaveKey(string? key)=>ChangeKey(store=>store.Save(key));
    public void ClearKey()=>ChangeKey(store=>store.Clear());

    // The running check still uses the old key, so it stops first. The old error and the 15 s wait go only once
    // the key really changed; if that fails, both stay as they were before.
    void ChangeKey(Action<IPurityKeyStore> change) {
        if(keyStore is null)return;
        CancellationTokenSource? toCancel;
        lock(gate) {
            toCancel=job;job=null;Busy=false;progress=null;
            if(toCancel is not null)(state,outdated)=beforeCheck;
        }
        try{toCancel?.Cancel();}catch{}
        try {
            change(keyStore);
            lock(gate) {
                toCancel=job;job=null;Busy=false;progress=null;
                lastAttempt=null;
                if(toCancel is not null)outdated=beforeCheck.Outdated;
                state=!online?PurityState.Offline:Result is not null?PurityState.Ready:PurityState.Idle;
            }
            try{toCancel?.Cancel();}catch{}
        }finally{Changed?.Invoke();}
    }

    public void Dispose() {
        CancellationTokenSource? toCancel=null;
        lock(gate) {
            if(disposed)return;
            disposed=true;
            toCancel=job;job=null;Busy=false;progress=null;
        }
        try{toCancel?.Cancel();}catch{}
        client?.Dispose();
    }
}
