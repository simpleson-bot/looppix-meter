using System.Globalization;
using System.Net;
using System.Net.Http;
using System.Net.Sockets;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
namespace LooppixMeter.Core;

public enum PurityState { Idle, Checking, Ready, Offline, QuotaExhausted, RateLimited, NeedsKey, InvalidKey, KeyUnreadable, Denied, Failed }
public enum PurityGrade { VeryClean, Clean, Moderate, Elevated, HighRisk, Unknown }
public enum PurityKeyState { Missing, Ready, Unreadable }

public sealed record PurityResult(
    string Ip,
    string? Country,
    string? Region,
    string? City,
    string? Provider,
    string? NetworkType,
    bool? Proxy,
    bool? Vpn,
    bool? Tor,
    bool? Hosting,
    bool? Compromised,
    bool? Scraper,
    bool? Anonymous,
    double? Risk,
    double? Confidence,
    DateTimeOffset CheckedAt,
    string? CountryCode=null) {
    public string MaskedIp=>IpAddressValidator.MaskIPv4(Ip);
    public PurityGrade Grade=>PurityEvaluator.Grade(this);
}

public static class PurityText {
    public static string Title(PurityState state,PurityGrade? grade=null)=>state switch {
        PurityState.Idle=>"尚未检测",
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
    public static string Detail(PurityState state,PurityGrade? grade=null)=>state switch {
        PurityState.Idle=>"点“检测”后，会把当前出口地址发给 ipify.org 和 proxycheck.io 查询。结果不保存，退出软件就清除。",
        PurityState.Checking=>"正在查询出口地址和风险标记，最多等 20 秒。",
        PurityState.Ready=>GradeDetail(grade??PurityGrade.Unknown),
        PurityState.Offline=>"连上网络后，再点一次“检测”。",
        PurityState.QuotaExhausted=>"该网站的免费次数用完了。请明天再试，或在设置里填入自己的密钥。",
        PurityState.RateLimited=>"该网站提示请求太快。请稍等一会儿再检测。",
        PurityState.NeedsKey=>"该网站拒绝了未登记的 VPN 或代理地址。填入自己的免费密钥后可再试。",
        PurityState.InvalidKey=>"该网站不认已保存的密钥。请到设置里重新填写，或清除后再试。",
        PurityState.KeyUnreadable=>"已保存的密钥读不出来，请到设置里清除后重填。",
        PurityState.Denied=>"该网站没有说明原因。请稍后再试，或换一个网络。",
        _=>"没能完成查询。请检查网络，稍后再试。"
    };
    public static string GradeTitle(PurityGrade grade)=>grade switch {
        PurityGrade.VeryClean=>"很干净",
        PurityGrade.Clean=>"较干净",
        PurityGrade.Moderate=>"一般",
        PurityGrade.Elevated=>"风险偏高",
        PurityGrade.HighRisk=>"高风险",
        _=>"无法判断"
    };
    public static string GradeDetail(PurityGrade grade)=>grade switch {
        PurityGrade.VeryClean=>"没有查到风险标记，网站风险分很低。",
        PurityGrade.Clean=>"没有查到风险标记，网站风险分略高。",
        PurityGrade.Moderate=>"查到 VPN、机房等标记，或网站风险分偏高。",
        PurityGrade.Elevated=>"网站风险分较高。",
        PurityGrade.HighRisk=>"查到代理、Tor、受感染标记，或网站风险分很高。",
        _=>"缺少部分信息，给不出可靠等级。"
    };
    // Unmapped or missing types stay unknown; never guess from the provider name.
    public static string NetworkType(string? raw)=>raw?.Trim().ToLowerInvariant() switch {
        "residential"=>"住宅",
        "business"=>"商业",
        "wireless" or "mobile" or "cellular"=>"移动",
        "hosting" or "data center" or "datacenter"=>"机房",
        _=>"未知"
    };
    public static string Flag(bool? value)=>value switch {true=>"是",false=>"否",_=>"未知"};
    public static string Risk(double? value)=>value is {} n?n.ToString("0.#",CultureInfo.InvariantCulture)+" / 100":"未知";
    public static string ScoreSpoken(int? score)=>score is {} n?$"纯净度 {n}，满分 100，越高越干净":"数值未知";
    public static string Place(PurityResult r) {
        var parts=new[]{r.Country,r.Region,r.City}.Where(x=>x is not null).Distinct().ToArray();
        if(r.Country is not null)parts[0]=ChineseCountry(r.CountryCode,r.Country);
        return parts.Length==0?"未知":string.Join(" · ",parts);
    }
    // Windows already knows country names in Chinese; provinces and cities have no such list and keep the original text.
    public static string ChineseCountry(string? code,string name) {
        try {
            var iso=code is {Length:2}&&code.All(char.IsAsciiLetter)?code.ToUpperInvariant():CountryCodes.Value.GetValueOrDefault(name);
            // Asking for the region alone would answer in its own language, such as "Deutschland".
            var shown=iso is null or "ZZ"?null:new RegionInfo("zh-Hans-"+iso).DisplayName;
            return shown?.Any(c=>c is >='\u4e00' and <='\u9fff')==true?shown:name;
        }catch(ArgumentException){return name;}
    }
    static readonly Lazy<Dictionary<string,string>> CountryCodes=new(()=>{
        var all=new Dictionary<string,string>(StringComparer.OrdinalIgnoreCase);
        foreach(var culture in CultureInfo.GetCultures(CultureTypes.SpecificCultures))try{var region=new RegionInfo(culture.Name);all.TryAdd(region.EnglishName,region.TwoLetterISORegionName);}catch(ArgumentException){}
        return all;
    });
    // Every flag that was found, for the part of the page that is always visible.
    public static string? FoundFlags(PurityResult r) {
        var names=new[]{(r.Vpn,"VPN"),(r.Proxy,"代理"),(r.Tor,"Tor")}.Where(x=>x.Item1==true).Select(x=>x.Item2).Append(OtherFlags(r)).OfType<string>().ToArray();
        return names.Length==0?null:string.Join("、",names);
    }
    // Gives the actual reason: the flags that were found, the website's score, or both when the flags alone would grade higher.
    public static string ResultDetail(PurityResult r) {
        var level=r.Grade switch {PurityGrade.Moderate=>"偏高",PurityGrade.Elevated=>"较高",PurityGrade.HighRisk=>"很高",_=>null};
        if(FoundFlags(r) is {} found) {
            var scoreToo=!PurityEvaluator.HasHighRiskFlag(r)&&r.Grade is (PurityGrade.Elevated or PurityGrade.HighRisk);
            return "查到这些标记："+found+(scoreToo?"；网站风险分也"+level:"");
        }
        if(level is null)return GradeDetail(r.Grade);
        return "网站风险分"+level+"，"+(PurityEvaluator.AllFlagsKnown(r)?"但没有查到风险标记。":"部分标记没有结果。");
    }
    // Flags that can lower the grade but have no row of their own.
    public static string? OtherFlags(PurityResult r) {
        var names=new[]{(r.Hosting,"机房"),(r.Compromised,"受感染"),(r.Scraper,"爬虫"),(r.Anonymous,"匿名")}.Where(x=>x.Item1==true).Select(x=>x.Item2).ToArray();
        return names.Length==0?null:string.Join("、",names);
    }
}

public static class IpAddressValidator {
    static readonly Regex DottedQuad=new(@"^(?:0|[1-9]\d{0,2})\.(?:0|[1-9]\d{0,2})\.(?:0|[1-9]\d{0,2})\.(?:0|[1-9]\d{0,2})$",RegexOptions.Compiled);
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
    public static bool HasHighRiskFlag(PurityResult r)=>r.Proxy==true||r.Tor==true||r.Compromised==true;
    public static bool AllFlagsKnown(PurityResult r)=>r is {Proxy:not null,Vpn:not null,Tor:not null,Hosting:not null,Compromised:not null,Scraper:not null,Anonymous:not null};
    static bool HasMediumFlag(PurityResult r)=>r.Vpn==true||r.Hosting==true||r.Scraper==true||r.Anonymous==true;
    // The whole-number score is the only thing that decides the grade, so the two can never disagree.
    // Clean grades also need every flag to be known; without a score only a flag that was found can give a grade.
    public static PurityGrade Grade(PurityResult r)=>Number(r) switch {
        null=>HasHighRiskFlag(r)?PurityGrade.HighRisk:HasMediumFlag(r)?PurityGrade.Moderate:PurityGrade.Unknown,
        <25=>PurityGrade.HighRisk,
        <50=>PurityGrade.Elevated,
        <75=>PurityGrade.Moderate,
        _ when !AllFlagsKnown(r)=>PurityGrade.Unknown,
        <90=>PurityGrade.Clean,
        _=>PurityGrade.VeryClean
    };
    // The displayed number, higher is cleaner. No risk score or no reliable grade means no number; never fall back to 0 or 100.
    public static int? Score(PurityResult r)=>Grade(r)==PurityGrade.Unknown?null:Number(r);
    // 100 minus the website's risk score, rounded, then capped by what was found: proxy, Tor or compromised allow
    // at most 24; VPN, hosting, scraper or anonymous at most 74.
    static int? Number(PurityResult r)=>r.Risk is not {} risk?null:
        Math.Clamp((int)Math.Round(100-risk,MidpointRounding.AwayFromZero),0,HasHighRiskFlag(r)?24:HasMediumFlag(r)?74:100);
}

public static class PurityParser {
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
            if(entry.ValueKind!=JsonValueKind.Object)return (PurityState.Failed,null);
            var network=entry.Get("network");
            var location=entry.Get("location");
            var detections=entry.Get("detections");
            var provider=NonEmpty(network.Get("provider").Str())??NonEmpty(network.Get("organisation").Str());
            var result=new PurityResult(
                Ip:requestedIp,
                Country:NonEmpty(location.Get("country_name").Str()),
                Region:NonEmpty(location.Get("region_name").Str()),
                City:NonEmpty(location.Get("city_name").Str()),
                Provider:provider,
                NetworkType:NonEmpty(network.Get("type").Str()),
                Proxy:StrictBool(detections.Get("proxy")),
                Vpn:StrictBool(detections.Get("vpn")),
                Tor:StrictBool(detections.Get("tor")),
                Hosting:StrictBool(detections.Get("hosting")),
                Compromised:StrictBool(detections.Get("compromised")),
                Scraper:StrictBool(detections.Get("scraper")),
                Anonymous:StrictBool(detections.Get("anonymous")),
                Risk:BoundedScore(detections.Get("risk")),
                Confidence:BoundedScore(detections.Get("confidence")),
                CheckedAt:checkedAt,
                CountryCode:NonEmpty(location.Get("country_code").Str()));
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
    static string? NonEmpty(string? s)=>string.IsNullOrWhiteSpace(s)?null:s.Trim();
    static bool? StrictBool(JsonElement e)=>e.ValueKind switch {JsonValueKind.True=>true,JsonValueKind.False=>false,_=>null};
    static double? BoundedScore(JsonElement e)=>e.Num() is {} n&&n>=0&&n<=100?n:null;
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
    const string IpifyUrl="https://api.ipify.org?format=json";
    readonly HttpClient http;
    readonly bool ownsClient;

    public PurityClient(HttpMessageHandler? handler=null) {
        var effectiveHandler=handler??CreateDefaultHandler();
        http=new HttpClient(effectiveHandler,disposeHandler:handler is null){Timeout=Timeout.InfiniteTimeSpan};
        ownsClient=true;
    }

    public static HttpMessageHandler CreateDefaultHandler()=>new SocketsHttpHandler {
        AllowAutoRedirect=false,
        // Never reuse a connection: after a VPN switch an old one would still leave through the previous route.
        PooledConnectionLifetime=TimeSpan.Zero,
        UseProxy=true,
        AutomaticDecompression=DecompressionMethods.None
    };

    public async Task<(PurityState State,PurityResult? Result)> CheckAsync(string? apiKey,CancellationToken cancellation=default,TimeSpan? timeout=null,DateTimeOffset? now=null) {
        using var deadline=CancellationTokenSource.CreateLinkedTokenSource(cancellation);
        deadline.CancelAfter(timeout??TimeSpan.FromSeconds(20));
        var token=deadline.Token;
        try {
            token.ThrowIfCancellationRequested();
            var step1=await GetBoundedAsync(IpifyUrl,token);
            if(!step1.Ok||step1.StatusCode!=HttpStatusCode.OK)return (PurityState.Failed,null);
            string? rawIp;
            try {
                using var ipDoc=JsonDocument.Parse(step1.Body);
                rawIp=ipDoc.RootElement.Get("ip").Str();
            }catch(JsonException){return (PurityState.Failed,null);}
            if(!IpAddressValidator.TryParsePublicIPv4(rawIp,out var publicIp))return (PurityState.Failed,null);

            token.ThrowIfCancellationRequested();
            var url=$"https://proxycheck.io/v3/{publicIp}?ver=24-June-2026&tag=0";
            if(!string.IsNullOrWhiteSpace(apiKey))url+="&key="+Uri.EscapeDataString(apiKey.Trim());
            var step2=await GetBoundedAsync(url,token);
            if(!step2.Ok)return (PurityState.Failed,null);
            return PurityParser.ParseProxyCheck(publicIp,step2.StatusCode,step2.Body,now??DateTimeOffset.Now,!string.IsNullOrWhiteSpace(apiKey));
        }catch(OperationCanceledException) when(cancellation.IsCancellationRequested) {
            throw;
        }catch {
            // Never propagate exception messages because they may include the request URL and API key.
            return (PurityState.Failed,null);
        }
    }

    async Task<(bool Ok,HttpStatusCode StatusCode,string Body)> GetBoundedAsync(string url,CancellationToken ct) {
        using var request=new HttpRequestMessage(HttpMethod.Get,url);
        request.Headers.UserAgent.Clear();
        request.Headers.UserAgent.ParseAdd(UserAgent);
        using var response=await http.SendAsync(request,HttpCompletionOption.ResponseHeadersRead,ct);
        var code=(int)response.StatusCode;
        if(code is >=300 and <400)return (false,response.StatusCode,"");
        if(response.Content.Headers.ContentLength is >MaxResponseBytes)return (false,response.StatusCode,"");
        await using var stream=await response.Content.ReadAsStreamAsync(ct);
        var buffer=new byte[8192];
        using var ms=new MemoryStream();
        while(true) {
            int n=await stream.ReadAsync(buffer,ct);
            if(n==0)break;
            if(ms.Length+n>MaxResponseBytes)return (false,response.StatusCode,"");
            ms.Write(buffer,0,n);
        }
        return (true,response.StatusCode,Encoding.UTF8.GetString(ms.ToArray()));
    }

    public void Dispose(){if(ownsClient)http.Dispose();}
}

public sealed class PurityService:IDisposable {
    static readonly TimeSpan MinimumInterval=TimeSpan.FromSeconds(15);
    readonly PurityClient? client;
    readonly Func<string?,CancellationToken,DateTimeOffset,Task<(PurityState State,PurityResult? Result)>>? checker;
    readonly IPurityKeyStore? keyStore;
    readonly Func<DateTimeOffset> clock;
    readonly object gate=new();
    CancellationTokenSource? job;
    DateTimeOffset? lastAttempt;
    bool online=true,disposed,outdated;
    PurityState state=PurityState.Idle;
    (PurityState State,bool Outdated) beforeCheck;

    public PurityState State {get{lock(gate)return state;}}
    public PurityResult? Result {get;private set;}
    public bool Busy {get;private set;}
    // True once a newer attempt started, failed or the network dropped: the kept result must be shown as the previous one.
    public bool ResultIsPrevious {get{lock(gate)return Result is not null&&(outdated||state!=PurityState.Ready);}}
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
    public string StatusTitle=>PurityText.Title(State,Result?.Grade);
    public string StatusDetail=>State==PurityState.Ready&&Result is {} r?PurityText.ResultDetail(r):PurityText.Detail(State);
    public event Action? Changed;

    public PurityService(PurityClient client,IPurityKeyStore keyStore,Func<DateTimeOffset>? clock=null)
        :this((key,ct,at)=>client.CheckAsync(key,ct,now:at),keyStore,clock)=>this.client=client;

    // The checker replaces both web requests, so previews and layout checks run the real state flow offline.
    public PurityService(Func<string?,CancellationToken,DateTimeOffset,Task<(PurityState State,PurityResult? Result)>> checker,IPurityKeyStore keyStore,Func<DateTimeOffset>? clock=null) {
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
        lock(gate) {
            if(checker is null||disposed||Busy)return Task.CompletedTask;
            if(!online){state=PurityState.Offline;Changed?.Invoke();return Task.CompletedTask;}
            if(keyStore is not null) {
                var read=keyStore.Read();
                if(read.State==PurityKeyState.Unreadable) {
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
            owner=new();
            job=owner;
            Changed?.Invoke();
        }
        return RunCheckAsync(owner,now,key);
    }

    async Task RunCheckAsync(CancellationTokenSource owner,DateTimeOffset startedAt,string? key) {
        using var lifetime=owner;
        await Task.Yield();
        try {
            owner.Token.ThrowIfCancellationRequested();
            var (nextState,nextResult)=await checker!(key,owner.Token,startedAt);
            lock(gate) {
                if(disposed||!ReferenceEquals(job,owner))return;
                state=nextState;
                if(nextState==PurityState.Ready&&nextResult is not null){Result=nextResult;outdated=false;}
            }
        }catch(OperationCanceledException) {}
        catch {
            lock(gate){if(!disposed&&ReferenceEquals(job,owner))state=PurityState.Failed;}
        }finally {
            lock(gate){if(ReferenceEquals(job,owner)){Busy=false;job=null;}}
            Changed?.Invoke();
        }
    }

    public void Network(bool available) {
        CancellationTokenSource? toCancel=null;
        lock(gate) {
            if(disposed)return;
            online=available;
            if(!available) {
                toCancel=job;job=null;Busy=false;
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
                toCancel=job;job=null;Busy=false;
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
            toCancel=job;job=null;Busy=false;
            if(toCancel is not null)(state,outdated)=beforeCheck;
        }
        try{toCancel?.Cancel();}catch{}
        try {
            change(keyStore);
            lock(gate) {
                toCancel=job;job=null;Busy=false;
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
            toCancel=job;job=null;Busy=false;
        }
        try{toCancel?.Cancel();}catch{}
        client?.Dispose();
    }
}
