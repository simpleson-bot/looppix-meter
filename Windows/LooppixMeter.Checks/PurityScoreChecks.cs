using System.Net;
using System.Text.Json;
using LooppixMeter.Core;

// The scoring rules of 0.9.9, mostly from purity-score-cases.json, and the built-in list of hosting networks.
static class PurityScoreChecks {
    // A documentation address: the answers are made up and nothing is requested.
    const string Ip="203.0.113.24";
    public static void Run(Action<bool,string> check) {
        List(check);
        using var file=JsonDocument.Parse(File.ReadAllText(Path.Combine(AppContext.BaseDirectory,"purity-score-cases.json")));
        var names=new HashSet<string>();
        foreach(var item in file.RootElement.GetProperty("cases").EnumerateArray()) {
            var name=item.Get("name").Str()!;var want=item.GetProperty("expected");
            check(names.Add(name),"score case names are unique "+name);
            var body=$"{{\"status\":\"ok\",\"{Ip}\":{item.GetProperty("entry").GetRawText()}}}";
            var (state,parsed)=PurityParser.ParseProxyCheck(Ip,HttpStatusCode.OK,body,DateTimeOffset.UnixEpoch);
            check(state==PurityState.Ready&&parsed is not null,"score case is read "+name);
            if(parsed is null)continue;
            var silent=(int)item.Get("silentSites").Num()!;
            var r=parsed with{ExitCount=(int)item.Get("exitCount").Num()!,Warp=item.GetProperty("warp").ValueKind switch{JsonValueKind.True=>true,JsonValueKind.False=>false,_=>null},
                Sites=Enumerable.Range(0,6).Select(i=>i<silent?new PuritySite("站"+i,null,null,PuritySiteStatus.Silent):new PuritySite("站"+i,50,"JP",PuritySiteStatus.SameExit,true)).ToArray()};
            var points=want.GetProperty("deductions").EnumerateArray().Select(x=>x.GetInt32()).ToArray();
            check(r.Score==(int?)want.Get("score").Num()&&PurityText.GradeTitle(r.Grade)==(want.Get("grade").Str()??"无法判断"),$"score {name}: {r.Score}");
            check(r.Datacenter==want.GetProperty("datacenter").GetBoolean(),"data centre "+name);
            check(r.Deductions.Select(d=>d.Points).SequenceEqual(points)&&r.Cap?.Max==(int?)want.Get("cap").Num(),$"reasons {name}: {string.Join(' ',r.Deductions)} {r.Cap}");
            Adds(check,r,name);
            // What is on screen and what is read out name exactly the reasons that count.
            if(r.Score is null||r.ExitCount==0)continue;
            var (text,spoken)=(PurityText.ResultDetail(r),PurityText.ResultSpoken(r));
            check(points.Distinct().All(p=>text.Split($"（−{p}）").Length-1==points.Count(x=>x==p)&&spoken.Split($"扣 {p} 分").Length-1==points.Count(x=>x==p)),"all deductions in the text "+text);
            check(text.Contains("最高")==(r.Cap is not null)&&spoken.Contains("最高")==(r.Cap is not null)&&(r.Cap is not {} cap||text.Contains($"（最高 {cap.Max}）")&&spoken.Contains($"，最高 {cap.Max} 分")),"only an effective cap in the text "+text);
            check((text=="没有发现问题")==(points.Length==0&&r.Cap is null&&silent==0)&&(silent==0||text.StartsWith($"有 {silent} 个网站没响应")),"clean and incomplete results "+text);
            check(r.Datacenter==PurityText.Line(r).Contains("机房")||r.ExitCount==0,"line names the data centre "+PurityText.Line(r));
        }
        var home=new PurityResult(Ip,DateTimeOffset.UnixEpoch,NetworkType:"Residential",Proxy:false,Vpn:false,Tor:false,Hosting:false,Compromised:false);
        PuritySite[] gap=[new("甲",9,"JP",PuritySiteStatus.SameExit,true),new("乙",null,null,PuritySiteStatus.Silent)];
        foreach(var (r,text,spoken) in new[]{
            (home with{NetworkType="Business"},"没法确认是家庭宽带（最高 88），这不代表线路有问题","没法确认是家庭宽带，最高 88 分，这不代表线路有问题"),
            (home with{Sites=gap},"有 1 个网站没响应，结果可能不完整（最高 89）","有 1 个网站没响应，结果可能不完整，最高 89 分"),
            (home with{Sites=gap,NetworkType="Business"},"有 1 个网站没响应，结果可能不完整。没法确认是家庭宽带（最高 88），这不代表线路有问题","有 1 个网站没响应，结果可能不完整。没法确认是家庭宽带，最高 88 分，这不代表线路有问题"),
            (home with{Sites=gap,Hosting=true},"有 1 个网站没响应，结果可能不完整。机房线路（−24）","有 1 个网站没响应，结果可能不完整。机房线路，扣 24 分"),
            (home with{Tor=true,Hosting=true},"机房线路（−24），识别为 Tor（最高 20）","机房线路，扣 24 分；识别为 Tor，最高 20 分"),
            (home with{Tor=true,Hosting=true,Vpn=true},"VPN（−32），机房（−24），Tor（最高 20）","识别为 VPN，扣 32 分；机房线路，扣 24 分；识别为 Tor，最高 20 分"),
            (home with{Attacked=true},"有最近攻击记录（−8）","有最近攻击记录，扣 8 分")
        })check(PurityText.ResultDetail(r)==text&&PurityText.ResultSpoken(r)==spoken,"reason "+PurityText.ResultDetail(r)+" / "+PurityText.ResultSpoken(r));
        var listed=home with{NetworkType="Business",Asn=215859};
        check(PurityText.Line(listed)==PurityText.Line(listed with{Hosting=true})&&PurityText.Line(listed)=="机房线路"&&PurityText.Line(home with{NetworkType="Business"})=="商业宽带"&&
            PurityText.Line(home with{Asn=24940})=="家庭宽带"&&PurityText.Line(listed with{ExitCount=2})=="多个出口轮换 · 识别为机房线路","line of a listed network");
        check(PurityText.ResultDetail(listed with{Vpn=null,Proxy=null,Hosting=null})=="出口一致，但没查到这些标记：VPN、代理、机房，所以不打分。","a listed network is not called unknown");
        var broken=PurityParser.ParseProxyCheck(Ip,HttpStatusCode.OK,"""{"status":"ok","IP":{"network":{"asn":"\ud800","type":"Residential"},"detections":{"proxy":false,"vpn":false,"tor":false,"hosting":false,"compromised":false},"attack_history":{"\ud800":1}}}""".Replace("IP",Ip),DateTimeOffset.UnixEpoch);
        check(broken is {State:PurityState.Ready,Result:{Score:88,Asn:null}},"broken text in the number does not fail the check");
    }

    // The visible reasons always explain the number: a cap in effect is the score, otherwise the deductions add up to it.
    public static void Adds(Action<bool,string> check,PurityResult r,string name) {
        if(r.Score is not {} score||r.ExitCount==0){check(r.Deductions.Count==0&&r.Cap is null,"no reasons without a score "+name);return;}
        var rest=96-r.Deductions.Sum(d=>d.Points);
        check(r.Cap is {} cap?score==cap.Max&&rest>cap.Max:score==Math.Max(rest,10),$"reasons add up {name}: {score}");
    }

    static void List(Action<bool,string> check) {
        foreach(var asn in new uint[]{24940,213230,215859,16276,20473,63949,60781,14061,51167,25820})check(HostingNetworks.Contains(asn),"hosting network AS"+asn);
        foreach(var asn in new uint[]{7922,21928,4713,17676,4760,3462,2856,3320,9506,3257,0,uint.MaxValue})check(!HostingNetworks.Contains(asn),"no hosting network AS"+asn);
        check(!HostingNetworks.Contains(null),"unknown network is not listed");
        using var stream=typeof(HostingNetworks).Assembly.GetManifestResourceStream(HostingNetworks.ResourceName)!;
        var data=new byte[stream.Length];stream.ReadExactly(data);
        var list=HostingNetworks.Read(data);
        check(list.Length==HostingNetworks.Count&&list.Length is >5000 and <50000&&data.Length<65536&&list.Zip(list.Skip(1)).All(p=>p.First<p.Second),"built-in list "+list.Length);
        // Any damage gives an empty list, never an exception and never half a list.
        foreach(var at in new[]{0,8,11,12,43,44,data.Length/2,data.Length-1}) {
            var bad=(byte[])data.Clone();bad[at]^=1;
            check(HostingNetworks.Read(bad).Length==0,"damaged list byte "+at);
        }
        foreach(var length in new[]{0,1,43,44,data.Length-1})check(HostingNetworks.Read(data.AsSpan(0,length)).Length==0,"short list "+length);
        check(HostingNetworks.Read([..data,0]).Length==0,"long list");
        byte[] Pack(uint count,params byte[] body)=>[.."LPXASN01"u8,..BitConverter.GetBytes(count),..System.Security.Cryptography.SHA256.HashData(body),..body];
        check(HostingNetworks.Read(Pack(2,5,0x80,1)).SequenceEqual(new uint[]{5,133}),"list layout");
        foreach(var (bad,name) in new[]{(Pack(1,5,6),"left over"),(Pack(3,5,6),"count"),(Pack(uint.MaxValue,5),"huge count"),(Pack(2,5,0),"repeated"),(Pack(1,0),"zero"),(Pack(1,0x80),"cut number"),
            (Pack(1,0xff,0xff,0xff,0xff,0x7f),"too large"),(Pack(6,0x80,0x80,0x80,0x80,0x80,1),"too long")})check(HostingNetworks.Read(bad).Length==0,"list with "+name);
        check(HostingNetworks.Read(Pack(1,0xff,0xff,0xff,0xff,0x0f)).SequenceEqual(new[]{uint.MaxValue}),"largest number");
    }
}
