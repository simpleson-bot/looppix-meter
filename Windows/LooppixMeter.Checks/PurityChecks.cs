using System.Net;
using System.Text.Json;
using LooppixMeter.Core;

static class PurityChecks {
    const string V4="93.184.216.34",V6="2606:4700:4700::1111";
    static readonly string[] Hosts=["api.anthropic.com","claude.ai","platform.claude.com","anthropic.auth0.com","challenges.cloudflare.com","chatgpt.com"];
    static readonly string[] Names=["Claude 接口","Claude 网页","Claude 控制台","Claude 登录","人机验证","ChatGPT"];
    static string Trace(string ip=V4)=>$"fl=test\r\nip={ip}\r\nloc=JP\r\nwarp=off\r\n";
    static HttpResponseMessage Reply(string body,HttpStatusCode status=HttpStatusCode.OK)=>new(status){Content=new StringContent(body)};
    static string Lookup(string ip=V4,string? code=null,string? missing=null,string type="Residential") {
        var flags=new Dictionary<string,bool>{{"proxy",false},{"vpn",false},{"tor",false},{"hosting",false},{"compromised",false}};
        if(missing is not null)flags.Remove(missing);
        return JsonSerializer.Serialize(new Dictionary<string,object>{{"status","ok"},{ip,new{detections=flags,location=new{country_code=code},network=new{type}}}});
    }
    static TaskCompletionSource Gate()=>new(TaskCreationOptions.RunContinuationsAsynchronously);

    public static async Task Run(Action<bool,string> check) {
        var clean=new PurityResult(V4,DateTimeOffset.Now,NetworkType:"Residential",Proxy:false,Vpn:false,Tor:false,Hosting:false,Compromised:false);
        foreach(var (sample,score) in new[]{
            (clean,96),(clean with{Hosting=true},72),(clean with{Vpn=true},64),(clean with{Proxy=true},64),
            (clean with{Proxy=true,Vpn=true},64),(clean with{Tor=true},20),(clean with{Compromised=true},72),
            (clean with{Warp=true},88),(clean with{Warp=false},96),(clean with{ExitCount=2},74),(clean with{ExitCount=3},66),
            (clean with{ExitCount=6},66),(clean with{Vpn=true,Hosting=true},40),(clean with{CountryCode="HK",Vpn=true},14),(clean with{CountryCode="HK",Vpn=true,Hosting=true},10)
        }){check(sample.Score==score,"purity score "+score);PurityScoreChecks.Adds(check,sample,"purity deductions "+score);}
        foreach(var code in "CN HK MO RU BY KP IR SY CU VE AF CF SD SS".Split(' ')) {
            var r=clean with{CountryCode=code};
            check(r is {Score:46,Supported:false}&&r.Country.Any(c=>c is >='\u4e00' and <='\u9fff'),"unsupported "+code);
        }
        check(clean is {Supported:null,CountryName:null,Country:"未知",Warp:null,Score:96},"missing country and warp have no penalty");
        check(PurityText.CountryName(null) is null&&PurityText.CountryName("") is null&&PurityText.CountryName("ZZ") is null&&PurityText.ChineseCountry("ZZ")=="未知","missing or invalid country code returns null name");
        var invalidCountry=clean with{CountryCode="ZZ",City="Tokyo",Region="Tokyo"};
        check(invalidCountry.CountryName is null&&PurityText.Place(invalidCountry) is null&&PurityText.Region(invalidCountry)=="没查到","invalid country code suppresses place and region");
        var worst=clean with{Vpn=true,Proxy=true,Tor=true,Hosting=true,Compromised=true,Warp=true,CountryCode="CN",ExitCount=4};
        check(worst is {Score:10,Grade:PurityGrade.F}&&worst.Deductions.Select(d=>d.Points).SequenceEqual([50,32,30,24,24,8]),"sorted, no double VPN penalty and floor");
        check(PurityEvaluator.Limit(101)==99&&PurityEvaluator.Limit(99)==99&&PurityEvaluator.Limit(10)==10&&PurityEvaluator.Limit(9)==10,"limits");
        foreach(var (n,label) in new[]{(99,"A+"),(90,"A+"),(89,"A"),(80,"A"),(79,"B"),(68,"B"),(67,"C"),(52,"C"),(51,"D"),(35,"D"),(34,"F"),(10,"F")})
            check(PurityText.GradeTitle(PurityEvaluator.Grade(n))==label,"grade "+n);
        check(PurityText.Flag(true)=="是"&&PurityText.Flag(false)=="否"&&PurityText.Flag(null)=="未知"&&
            (clean with{Vpn=null}).VpnOrProxy is null&&(clean with{Proxy=null,Vpn=true}).VpnOrProxy==true&&clean.VpnOrProxy==false,"three-state flags");
        foreach(var (sample,kind,label) in new[]{
            (clean with{NetworkType=null},PurityLineKind.Unknown,"没查到"),(clean with{NetworkType="Residential",Hosting=true},PurityLineKind.Residential,"家庭宽带"),(clean with{NetworkType="Wireless"},PurityLineKind.Residential,"家庭宽带"),
            (clean with{NetworkType="Business"},PurityLineKind.Business,"商业宽带"),(clean with{NetworkType="Business",Hosting=null},PurityLineKind.Unknown,"没查到"),
            (clean with{NetworkType="Business",Hosting=true},PurityLineKind.Datacenter,"机房线路"),(clean with{NetworkType="Hosting"},PurityLineKind.Datacenter,"机房线路"),
            (clean with{NetworkType=null,Hosting=true},PurityLineKind.Datacenter,"机房线路"),(clean with{NetworkType="Other"},PurityLineKind.Other,"其他线路"),
            (clean with{ExitCount=2,NetworkType="Residential"},PurityLineKind.RotatingExits,"多个出口轮换")
        })check(sample.LineKind==kind&&sample.LineType==label&&PurityText.LineType(kind)==label,"line "+kind+" "+label);
        Texts(check,clean);
        foreach(var bad in new[]{"::","::1","::ffff:8.8.8.8","2001:db8::1","2001:2::1","2002::1","3fff::1","3ffe::1","fc00::1","fd00::1","fe80::1","ff02::1","100::1","64:ff9b::1","[2606:4700::1]",V6+"%2",V6+"/64",V6+"::1"})
            check(!IpAddressValidator.TryParsePublic(bad,out _),"invalid or special IPv6 "+bad);
        check(IpAddressValidator.TryParsePublic("2606:4700:4700:0:0:0:0:1111",out var normalized)&&normalized==V6,"canonical IPv6");
        foreach(var ip in new[]{V4,V6}) {
            var r=clean with{Ip=ip};
            check(!r.ToString().Contains(ip)&&!JsonSerializer.Serialize(r).Contains(ip),"no full IP in result text or JSON");
        }
        var deadline=TotalTimeout(check);
        await RequestFlow(check);
        await Responses(check);
        PlaceTexts(check);
        await Places(check);
        await Failures(check);
        await Cancellation(check);
        await Progress(check);
        await deadline;
    }

    static void Texts(Action<bool,string> check,PurityResult clean) {
        foreach(var (code,name) in new[]{("CN","中国大陆"),("HK","中国香港"),("MO","中国澳门"),("TW","中国台湾"),("hk","中国香港"),("JP","日本"),("US","美国")})
            check(PurityText.ChineseCountry(code)==name,"short region name "+code);
        check(PurityText.ChineseCountry(null)=="未知"&&PurityText.Region(clean)=="没查到"&&PurityText.Region(clean with{CountryCode="HK"})=="中国香港 · 不支持"&&PurityText.Region(clean with{CountryCode="JP"})=="日本 · 支持","region with support");
        foreach(var (sample,text) in new[]{
            (clean,"没有发现问题"),(clean with{Vpn=true,Hosting=true},"识别为 VPN（−32），机房线路（−24）"),
            (clean with{CountryCode="HK",Vpn=true,Hosting=true},"地区不支持（−50），VPN（−32），机房（−24）"),
            (clean with{ExitCount=2},"有 2 个不同出口（−22）"),(clean with{ExitCount=4,Proxy=true},"识别为代理（−32），有 4 个不同出口（−30）"),
            (clean with{ExitCount=0},"出口无响应，请检查网络或节点"),(clean with{Vpn=null,Hosting=null},"出口一致，但没查到是不是 VPN 或机房，所以不打分。"),
            (clean with{Tor=null,Compromised=null,ExitCount=2},"有 2 个不同出口，也没查到这些标记：Tor、滥用记录，所以不打分。"),
            (clean with{Vpn=null,Sites=[new("甲",null,null,PuritySiteStatus.Silent)]},"有 1 个网站没响应，也没查到这些标记：VPN，所以不打分。"),
            (clean with{Vpn=null,Hosting=null,ExitCount=2,Sites=[new("甲",null,null,PuritySiteStatus.Silent)]},"有 2 个不同出口，有 1 个网站没响应，也没查到是不是 VPN 或机房，所以不打分。")
        })check(PurityText.ResultDetail(sample)==text,"reason "+text);
        check(PurityText.ResultSpoken(clean with{Vpn=true,Hosting=true})=="识别为 VPN，扣 32 分；机房线路，扣 24 分","reason read out");
        // Missing answers come first and never replace the reasons. They cap the score at 89 and say so only when that counts.
        PuritySite[] gaps=[new("甲",9,"JP",PuritySiteStatus.SameExit,true),new("乙",null,null,PuritySiteStatus.Silent),new("丙",null,null,PuritySiteStatus.Silent)];
        var partial=clean with{Sites=gaps};var both=partial with{Vpn=true,Hosting=true};
        check(partial is {Score:89,Grade:PurityGrade.A,Deductions.Count:0}&&PurityText.ResultDetail(partial)=="有 2 个网站没响应，结果可能不完整（最高 89）"&&PurityText.ResultSpoken(partial)=="有 2 个网站没响应，结果可能不完整，最高 89 分","partial without deductions");
        check(both is {Score:40,Grade:PurityGrade.D}&&PurityText.ResultDetail(both)=="有 2 个网站没响应，结果可能不完整。识别为 VPN（−32），机房线路（−24）"&&
            PurityText.ResultSpoken(both)=="有 2 个网站没响应，结果可能不完整。识别为 VPN，扣 32 分；机房线路，扣 24 分","partial with deductions");
        PurityStep waiting=new("站"),silent=new("站",PurityStepState.Silent),answered=new("站",PurityStepState.Answered,9,"HK");
        check(PurityText.StepSpoken(waiting)=="站，等待中。"&&PurityText.StepSpoken(silent)=="站，无响应。"&&PurityText.StepSpoken(answered)=="站，延迟 9 毫秒，地区中国香港。"&&
            PurityText.StepValue(answered with{CountryCode=null})=="没查到"&&PurityText.StepValue(answered with{CountryCode="ZZ"})=="没查到","running rows state delay and region only");
        foreach(var (steps,text) in new (PurityStep[]?,string)[]{(null,"正在检测"),([waiting,answered],"正在检测"),([silent,silent],"正在检测"),([silent,answered],"正在查询线路标记")})
            check(PurityText.CheckingTitle(steps)==text,"checking headline "+text);
        foreach(var (vpn,proxy,text) in new (bool?,bool?,string)[]{(false,false,"未发现"),(true,false,"识别为 VPN"),(false,true,"识别为代理"),(true,true,"识别为 VPN 和代理"),(null,false,"没查到"),(null,null,"没查到"),(true,null,"识别为 VPN")})
            check(PurityText.VpnProxy(clean with{Vpn=vpn,Proxy=proxy})==text,"VPN text "+text);
        foreach(var (tor,abuse,text) in new (bool?,bool?,string)[]{(false,false,"未发现"),(true,false,"识别为 Tor"),(false,true,"有滥用记录"),(true,true,"识别为 Tor，有滥用记录"),(null,null,"没查到"),(null,false,"Tor 没查到"),(false,null,"滥用记录没查到"),(true,null,"识别为 Tor，滥用记录没查到"),(null,true,"有滥用记录，Tor 没查到")})
            check(PurityText.TorAbuse(clean with{Tor=tor,Compromised=abuse})==text,"Tor text "+text);
        check(PurityText.WarpState(clean)=="没查到"&&PurityText.WarpState(clean with{Warp=true})=="已开启"&&PurityText.WarpState(clean with{Warp=false})=="未开启","WARP text");
        check(PurityText.Line(clean with{NetworkType="Residential",Hosting=true})=="家庭宽带 · 识别为机房线路"&&PurityText.Line(clean with{NetworkType="Hosting",Hosting=true})=="机房线路","hosting mark next to another line type");
        // S same exit, D different exit, U unsupported on the same exit, X unsupported on another, - silent.
        PuritySite Site(char c)=>c switch {
            'S'=>new("站",10,"JP",PuritySiteStatus.SameExit,true),'D'=>new("站",10,"JP",PuritySiteStatus.DifferentExit,false),'U'=>new("站",10,"HK",PuritySiteStatus.UnsupportedRegion,true),
            'X'=>new("站",10,"HK",PuritySiteStatus.UnsupportedRegion,false),_=>new("站",null,null,PuritySiteStatus.Silent)
        };
        foreach(var (sites,exits,text,consistent) in new[]{("SSSSSS",1,"出口一致",true),("UUUUUU",1,"出口一致",true),("SSSSSD",2,"5 个一致",false),("UUUUUX",2,"5 个一致",false),("SSSUXD",3,"4 个一致",false),
            ("SSSSS-",1,"5 个一致，1 个无响应",false),("SSSD--",2,"3 个一致，2 个无响应",false),("S-----",1,"1 个有响应，5 个无响应",false),("SD----",2,"2 个不同出口，4 个无响应",false),("SDDDDD",6,"6 个不同出口",false),("------",0,"无响应",false)}) {
            var sample=clean with{ExitCount=exits,Sites=sites.Select(Site).ToArray()};
            check(PurityText.SiteSummary(sample)==text&&sample.AllSitesConsistent==consistent,"site summary "+sites);
        }
        check(!clean.AllSitesConsistent&&PurityText.SiteSummary(clean)=="无响应","empty sites are never consistent");
        foreach(var (kind,value,spoken) in new[]{('S',"日本","站，延迟 10 毫秒，地区日本，出口一致。"),('D',"出口不同","站，延迟 10 毫秒，地区日本，出口不同。"),
            ('X',"不支持地区","站，延迟 10 毫秒，地区中国香港，不支持，出口不同。"),('-',"无响应","站，无响应。")})
            check(PurityText.SiteValue(Site(kind))==value&&PurityText.SiteSpoken(Site(kind))==spoken,"site row "+kind);
        var noCountrySite=new PuritySite("站",9,null,PuritySiteStatus.SameExit,true);
        check(PurityText.SiteValue(noCountrySite)=="没查到"&&PurityText.SiteSpoken(noCountrySite)=="站，延迟 9 毫秒，地区没查到，出口一致。","site without a region");
        check(PurityText.SiteStatus(PuritySiteStatus.SameExit)=="一致"&&PurityText.SiteStatus(PuritySiteStatus.DifferentExit)=="出口不同"&&
            PurityText.SiteStatus(PuritySiteStatus.UnsupportedRegion)=="不支持地区"&&PurityText.SiteStatus(PuritySiteStatus.Silent)=="无响应","site status enum labels");
    }

    static async Task TotalTimeout(Action<bool,string> check) {
        using var slow=new PurityClient(new FakeHandler(async (req,ct)=>{
            // Spend part of the shared budget on traces and hang during the lookup.
            if(req.RequestUri!.Host=="proxycheck.io")await Task.Delay(Timeout.Infinite,ct);
            await Task.Delay(3000,ct);
            return Reply(Trace());
        }));
        var timer=System.Diagnostics.Stopwatch.StartNew();
        var (timeout,retained)=await slow.CheckAsync(null).WaitAsync(TimeSpan.FromSeconds(25));
        check(timer.Elapsed.TotalSeconds is >=19.5 and <22.5&&timeout==PurityState.Failed&&retained is {Score:null,Sites.Count:6,CountryCode:"JP"},"shared 20-second timeout retains traces");
    }

    static async Task RequestFlow(Action<bool,string> check) {
        var now=DateTimeOffset.Now;
        int calls=0;
        var arrived=Gate();var release=Gate();
        using var service=new PurityService(new PurityClient(new FakeHandler(async (req,ct)=>{
            int n=Interlocked.Increment(ref calls);
            var uri=req.RequestUri!;
            check(req.Method==HttpMethod.Get&&uri.Scheme=="https"&&req.Headers.UserAgent.ToString()==PurityClient.UserAgent,"GET and fixed user agent");
            if(uri.Host=="proxycheck.io") {
                check(n%7==0&&uri.AbsoluteUri==$"https://proxycheck.io/v3/{V4}?ver=24-June-2026&tag=0","query once after six traces");
                return Reply(Lookup());
            }
            check(Hosts.Contains(uri.Host)&&uri.PathAndQuery=="/cdn-cgi/trace","trace URL");
            if(n==6)arrived.SetResult();
            await release.Task.WaitAsync(ct);
            return Reply(Trace());
        })),new MemoryPurityKeyStore(),()=>now);
        service.Network(false);service.Network(true);service.NetworkChanged();
        check(calls==0&&service.State==PurityState.Idle,"no automatic checks");
        var run=service.CheckAsync();
        await arrived.Task.WaitAsync(TimeSpan.FromSeconds(2));
        await service.CheckAsync();
        check(calls==6&&service.Busy,"six parallel requests, duplicate check blocked");
        release.SetResult();await run;
        check(calls==7&&service.Result is {Score:96,Grade:PurityGrade.APlus,MaskedIp:"93.184.*.*",Country:"日本",Supported:true,Warp:false,
            LineKind:PurityLineKind.Residential,LineType:"家庭宽带"} r&&r.Sites.Select(t=>t.Name).SequenceEqual(Names)&&r.Sites.All(t=>t is {Status:PuritySiteStatus.SameExit,LatencyMs:>=0,Country:"日本"}),"manual check with six same exits");
        now=now.AddSeconds(14);await service.CheckAsync();check(calls==7,"under 15 seconds");
        now=now.AddSeconds(1);await service.CheckAsync();check(calls==14,"15 seconds");
        service.Network(false);now=now.AddMinutes(1);await service.CheckAsync();
        check(calls==14&&service.ResultIsPrevious&&service.State==PurityState.Offline,"offline skips requests");
        service.Network(true);check(calls==14&&service.ResultIsPrevious,"reconnect does not check");
    }

    static async Task Responses(Action<bool,string> check) {
        string[] traces=[$"ip={V6}",Trace(),"ip=2606:4700:4700:0:0:0:0:1111\nloc=HK\nwarp=plus",Trace(),"ip=127.0.0.1","bad"];
        using var mixed=new PurityClient(new FakeHandler(async (req,ct)=>{
            var uri=req.RequestUri!;
            if(uri.Host=="proxycheck.io") {
                check(uri.AbsoluteUri==$"https://proxycheck.io/v3/{V6}?ver=24-June-2026&tag=0&key=fake%2B%26","IPv6 URL and escaped key");
                return Reply(Lookup("2606:4700:4700:0000:0000:0000:0000:1111","us"));
            }
            int i=Array.IndexOf(Hosts,uri.Host);
            if(i==0)await Task.Delay(30,ct);
            return Reply(traces[i],HttpStatusCode.Created);
        }));
        var (_,result)=await mixed.CheckAsync("fake+&");
        check(result is {Ip:V6,MaskedIp:"2606:4700:*",ExitCount:2,Score:74,CountryCode:"US",Country:"美国",Warp:false}&&
            result.Sites.Select(t=>t.Status).SequenceEqual([PuritySiteStatus.SameExit,PuritySiteStatus.DifferentExit,PuritySiteStatus.UnsupportedRegion,PuritySiteStatus.DifferentExit,PuritySiteStatus.Silent,PuritySiteStatus.Silent]),"IPv6/IPv4 tie uses first in list, not fastest, 2xx and lookup country priority");
        check(result!.Sites.Select(t=>t.SameExit).SequenceEqual(new bool?[]{true,false,true,false,null,null})&&PurityText.SiteSummary(result)=="2 个一致，2 个无响应","unsupported region still counts as the same exit");
        foreach(var (warp,enabled) in new (string,bool?)[]{("oFf",false),("on",true),("plus",true),("",null)}) {
            using var client=new PurityClient(new FakeHandler((req,_)=>{
                int i=Array.IndexOf(Hosts,req.RequestUri!.Host);
                return Task.FromResult(Reply(i switch {
                    -1=>Lookup(),0=>"ip=8.8.8.8",1=>$"ip={V6}\nloc=hk\nwarp={warp}",_=>$"ip={V4}\nloc=DE"+(warp==""?"":"\nwarp=on")
                }));
            }));
            var (_,r)=await client.CheckAsync(null);
            check(r is {CountryCode:"HK",Supported:false,Ip:V4,ExitCount:3}&&r.Warp==enabled&&r.Score==(enabled==true?10:16),"majority, first loc and warp "+warp);
        }
        using var unknown=new PurityClient(new FakeHandler((req,_)=>Task.FromResult(Reply(req.RequestUri!.Host=="proxycheck.io"?
            Lookup(code:"ZZ").Replace("\"proxy\":false","\"proxy\":false,\"anonymous\":true,\"scraper\":true,\"risk\":100,\"confidence\":0"):$"ip={V4}\nloc=XX"))));
        check((await unknown.CheckAsync(null)).Result is {Score:96,Country:"未知",Supported:null,Warp:null},"no usable location or WARP, ignored legacy fields");
        int queries=0;
        using var none=new PurityClient(new FakeHandler((req,_)=>{
            int i=Array.IndexOf(Hosts,req.RequestUri!.Host);
            if(i<0)Interlocked.Increment(ref queries);
            if(i==2) {
                var oversized=Reply(Trace().PadRight(65537));
                oversized.Content.Headers.ContentLength=null;
                return Task.FromResult(oversized);
            }
            return Task.FromResult(i switch {
                0=>Reply(Trace(),HttpStatusCode.Redirect),1=>Reply(Trace(),HttpStatusCode.InternalServerError),
                3=>Reply(Trace("fe80::1")),4=>Reply(Trace("192.168.1.1")),
                _=>throw new HttpRequestException()
            });
        }));
        var (state,empty)=await none.CheckAsync(null);
        check(queries==0&&state==PurityState.Ready&&empty is {Score:20,Grade:PurityGrade.F,Ip:null,ExitCount:0,Sites.Count:6}&&
            empty.Sites.All(t=>t.Status==PuritySiteStatus.Silent)&&PurityText.ResultDetail(empty)=="出口无响应，请检查网络或节点","all failed never query proxycheck");
        using var slow=new PurityClient(new FakeHandler(async (req,ct)=>{
            if(req.RequestUri!.Host=="proxycheck.io")return Reply(Lookup());
            if(req.RequestUri.Host==Hosts[0])await Task.Delay(Timeout.Infinite,ct);
            return Reply(Trace().PadRight(65536));
        }));
        var timer=System.Diagnostics.Stopwatch.StartNew();
        var (_,partial)=await slow.CheckAsync(null);
        check(timer.Elapsed.TotalSeconds is >=4.8 and <8&&partial is {Score:89}&&partial.Sites[0].Status==PuritySiteStatus.Silent&&
            partial.Sites.Skip(1).All(s=>s.Status==PuritySiteStatus.SameExit),"five-second site timeout, 64 KiB accepted, partial success");
    }

    static void PlaceTexts(Action<bool,string> check) {
        PurityResult At(string? code,string? region,string? city)=>new(V4,DateTimeOffset.Now,code,region,city,NetworkType:"Residential",Proxy:false,Vpn:false,Tor:false,Hosting:false,Compromised:false);
        foreach(var (r,text) in new[]{
            (At("US","New York","New York"),"美国 · 纽约 · 支持"),(At("US","New York",null),"美国 · 纽约州 · 支持"),(At("US",null,null),"美国 · 支持"),
            (At("us","WASHINGTON","seattle"),"美国 · 西雅图 · 支持"),(At("US","Washington",null),"美国 · 华盛顿州 · 支持"),(At("US","District of Columbia","Washington"),"美国 · 华盛顿 · 支持"),
            (At("SG","Central Singapore","Singapore"),"新加坡 · 支持"),(At("SG","Singapore",null),"新加坡 · 支持"),(At("HK","Hong Kong","Hong Kong"),"中国香港 · 不支持"),
            (At("HK",null,"Hong Kong"),"中国香港 · 不支持"),(At("MO",null,"Macau"),"中国澳门 · 不支持"),(At("LU",null,"Luxembourg"),"卢森堡 · 支持"),(At("TW",null,"Taipei"),"中国台湾 · 台北 · 支持"),
            // The same name in another country, and names missing from the table, stay as they came.
            (At("GB",null,"London"),"英国 · 伦敦 · 支持"),(At("CA","Ontario","London"),"加拿大 · London · 支持"),(At("US",null,"Paris"),"美国 · Paris · 支持"),
            (At("US","Nowhere",null),"美国 · Nowhere · 支持"),(At("BR",null,"São Paulo"),"巴西 · 圣保罗 · 支持"),(At("RU",null,"Moscow"),"俄罗斯 · 莫斯科 · 不支持"),(At(null,"New York","New York"),"没查到")
        }) {
            check(PurityText.Region(r)==text,"region text "+text+" / "+PurityText.Region(r));
            var bare=r with{Region=null,City=null};
            check(r.Score==bare.Score&&r.Grade==bare.Grade&&r.Deductions.SequenceEqual(bare.Deductions)&&PurityText.ResultDetail(r)==PurityText.ResultDetail(bare),"place never changes the score "+text);
        }
        foreach(var (raw,name) in new (string?,string?)[]{
            (null,null),("",null),(" \r\n\t ",null),("-",null),("\0\u001b",null),("  New\r\n\tYork ","New York"),("New\u2028York\u0085","New York"),("New York\u202e\u200b\u2066","New York"),
            ("\u0007Bell\u001b[31m","Bell [31m"),("Sa\u0303o Paulo","São Paulo"),("a"+new string('\u0301',50)+"b","á\u0301b"),("\ud800Rome","Rome"),(new string('x',79),new string('x',79)),
            (new string('x',5000),new string('x',79)+"…"),("東京","東京")
        })check(PlaceNames.Clean(raw)==name,"clean place "+(name??"null")+" / "+PlaceNames.Clean(raw));
        using var stream=typeof(PlaceNames).Assembly.GetManifestResourceStream("place-names.json")!;
        using var doc=JsonDocument.Parse(stream);
        check(doc.RootElement.EnumerateObject().Select(p=>p.Name).SequenceEqual(["cities","regions"]),"place table layout");
        foreach(var kind in doc.RootElement.EnumerateObject())foreach(var country in kind.Value.EnumerateObject()) {
            var names=country.Value.EnumerateObject().ToArray();
            check(country.Name.Length==2&&country.Name.All(char.IsAsciiLetterUpper)&&PurityText.ChineseCountry(country.Name).Any(c=>c>=0x4e00)&&
                names.Length==names.Select(n=>n.Name.ToLowerInvariant()).Distinct().Count()&&
                names.All(n=>PlaceNames.Clean(n.Name)==n.Name&&n.Value.GetString() is {Length:>1} chinese&&chinese.All(c=>c is >='\u4e00' and <='\u9fff')),"place table "+kind.Name+" "+country.Name);
        }
        check(doc.RootElement.GetProperty("regions").GetProperty("US").EnumerateObject().Count()==51,"all US states and DC");
    }

    // The place is kept only if proxycheck and the sites behind the main exit agree on the country.
    static async Task Places(Action<bool,string> check) {
        async Task<PurityResult> Ask(string? lookup,string city,params string[] traces) {
            using var client=new PurityClient(new FakeHandler((req,_)=>{
                int i=Array.IndexOf(Hosts,req.RequestUri!.Host);
                return Task.FromResult(Reply(i<0?Lookup(code:lookup).Replace("\"country_code\"","\"region_name\":\"New York\",\"city_name\":"+city+",\"country_code\""):traces[Math.Min(i,traces.Length-1)]));
            }));
            var (state,r)=await client.CheckAsync(null);
            check(state==PurityState.Ready&&r is not null,"place lookup ready");
            return r!;
        }
        string At(string? loc,string ip=V4)=>$"ip={ip}"+(loc is null?"":"\nloc="+loc);
        const string ny="\"New York\"";
        foreach(var (name,lookup,traces,text) in new (string,string?,string[],string)[]{
            ("match","us",[At("US")],"美国 · 纽约 · 支持"),
            ("mismatch","US",[At("DE")],"美国 · 支持"),
            ("no lookup country",null,[At("US")],"美国 · 支持"),
            ("no trace country","US",[At(null)],"美国 · 支持"),
            ("only other exit matches","US",[At("US","8.8.8.8"),At("DE")],"美国 · 支持"),
            ("only other exit differs","US",[At("DE","8.8.8.8"),At("US")],"美国 · 纽约 · 支持"),
            ("other exit has the only country","US",[At("US","8.8.8.8"),At(null)],"美国 · 支持"),
            ("some main sites without country","US",[At(null),At("US")],"美国 · 纽约 · 支持"),
            ("main sites disagree","US",[At("DE"),At("US")],"美国 · 支持"),
            ("unsupported","RU",[At("RU")],"俄罗斯 · New York · 不支持")
        }) {
            var r=await Ask(lookup,ny,traces);
            check(PurityText.Region(r)==text&&(r.City is null)==(r.Region is null)&&(r.City is null)==(PurityText.Place(r) is null),"place "+name+": "+PurityText.Region(r));
        }
        check(PurityText.Region(await Ask("US","null",At("US")))=="美国 · 纽约州 · 支持","state without a city");
        check(PurityText.Region(await Ask("US","42",At("US")))=="美国 · 纽约州 · 支持","city that is no text");
        check(PurityText.Region(await Ask("US","\"\\ud800\"",At("US")))=="美国 · 纽约州 · 支持","broken text does not fail the check");
        check(PurityText.Region(await Ask("US","\"new\\n\\u0000york\\u202e\"",At("US")))=="美国 · 纽约 · 支持","control characters removed on arrival");
        check((await Ask("US","\""+new string('x',9000)+"\"",At("US"))).City is {Length:PlaceNames.MaxLength},"length limited on arrival");
    }

    static async Task Failures(Action<bool,string> check) {
        const string key="fake-private-query";
        foreach(var flag in new[]{"proxy","vpn","hosting","tor","compromised"}) {
            using var client=new PurityClient(new FakeHandler((req,_)=>Task.FromResult(Reply(req.RequestUri!.Host=="proxycheck.io"?
                Lookup(missing:flag).Replace("false","true"):Trace()))));
            var (state,r)=await client.CheckAsync(null);
            check(state==PurityState.Ready&&r is {Score:null,Grade:PurityGrade.Unknown,Sites.Count:6,CountryCode:"JP",Warp:false,Deductions.Count:0},"missing "+flag+" prevents grade even with other positives");
        }
        foreach(var (status,message,expected) in new[]{
            (403,"using a proxy server",PurityState.NeedsKey),(429,"Free queries exhausted",PurityState.QuotaExhausted),
            (429,"per second",PurityState.RateLimited),(401,"invalid API key",PurityState.InvalidKey),(403,"denied",PurityState.Denied),
            (500,"exception",PurityState.Failed),(200,"wrong-ip",PurityState.Failed),(302,"redirect",PurityState.Failed),
            (200,"oversize",PurityState.Failed),(400,"bad",PurityState.Failed),(200,"broken",PurityState.Failed)
        }) {
            var store=new MemoryPurityKeyStore();store.Save(key);
            using var service=new PurityService(new PurityClient(new FakeHandler((req,_)=>{
                if(req.RequestUri!.Host!="proxycheck.io")return Task.FromResult(Reply(Trace().Replace("off","plus")));
                var body=message switch {
                    "exception"=>throw new HttpRequestException(req.RequestUri.AbsoluteUri),
                    "wrong-ip"=>Lookup("1.1.1.1"),"redirect"=>Lookup(),"oversize"=>Lookup().PadRight(65537),
                    "broken"=>"bad JSON", "bad"=>"""{"status":"error"}""",
                    _=>JsonSerializer.Serialize(new{status="denied",message=message+" "+req.RequestUri.AbsoluteUri})
                };
                return Task.FromResult(Reply(body,(HttpStatusCode)status));
            })),store);
            await service.CheckAsync();
            check(service.State==expected&&!service.ResultIsPrevious&&service.Result is {Score:null,Grade:PurityGrade.Unknown,Sites.Count:6,CountryCode:"JP",Warp:true,LineType:"没查到"}&&
                service.StatusTitle=="无法判断"&&service.StatusDetail.Contains(PurityText.Title(expected)),"current partial result "+message);
            check(!(service.StatusTitle+service.StatusDetail).Contains(key)&&!service.StatusDetail.Contains("https://"),"no request data in errors "+message);
        }
        using var shortDeadline=new PurityClient(new FakeHandler(async (req,ct)=>{
            await Task.Delay(Timeout.Infinite,ct);
            return Reply(Trace());
        }));
        var (timeout,retained)=await shortDeadline.CheckAsync(key,timeout:TimeSpan.FromMilliseconds(150));
        check(timeout==PurityState.Failed&&retained is null,"interrupted trace round cannot invent a score");
    }

    static async Task Cancellation(Action<bool,string> check) {
        foreach(var change in new[]{"save","clear","offline","wake"}) {
            var entered=Gate();var release=Gate();int lookups=0;
            using var service=new PurityService(new PurityClient(new FakeHandler(async (req,ct)=>{
                if(req.RequestUri!.Host=="proxycheck.io")Interlocked.Increment(ref lookups);
                entered.TrySetResult();await release.Task;
                return Reply(Trace());
            })),new MemoryPurityKeyStore());
            service.SaveKey("old-fake");
            var pending=service.CheckAsync();await entered.Task.WaitAsync(TimeSpan.FromSeconds(2));
            switch(change) {
                case "save":service.SaveKey("new-fake");break;
                case "clear":service.ClearKey();break;
                case "offline":service.Network(false);break;
                default:service.NetworkChanged();break;
            }
            release.TrySetResult();await pending;
            check(!service.Busy&&service.Result is null&&lookups==0&&service.State!=PurityState.Checking,"stop before lookup "+change);
            if(change=="save"||change=="clear")check(service.RetryAfter==TimeSpan.Zero&&service.HasKey==(change=="save"),"key change clears wait "+change);
        }
        var at=DateTimeOffset.Now;var started=Gate();var finish=Gate();int calls=0;
        using var svc=new PurityService(async (_,ct,time)=>{
            if(++calls==1){started.SetResult();await finish.Task;return (PurityState.Failed,new PurityResult(V4,time));}
            return (PurityState.Ready,new PurityResult(V6,time,NetworkType:"Residential",Proxy:false,Vpn:false,Tor:false,Hosting:false,Compromised:false));
        },new MemoryPurityKeyStore(),()=>at);
        var old=svc.CheckAsync();await started.Task.WaitAsync(TimeSpan.FromSeconds(2));
        svc.NetworkChanged();at=at.AddMinutes(1);await svc.CheckAsync();finish.SetResult();await old;
        check(calls==2&&svc.State==PurityState.Ready&&!svc.ResultIsPrevious&&svc.Result is {Ip:V6,Score:96},"late failure cannot overwrite newer success");
        using var cancel=new CancellationTokenSource();
        using var client=new PurityClient(new FakeHandler((req,_)=>{
            if(req.RequestUri!.Host!="proxycheck.io")return Task.FromResult(Reply(Trace()));
            cancel.Cancel();throw new OperationCanceledException(req.RequestUri.AbsoluteUri);
        }));
        try{await client.CheckAsync("fake-cancel",cancel.Token);check(false,"caller cancellation must propagate");}
        catch(OperationCanceledException e){check(!e.ToString().Contains("fake-cancel")&&!e.ToString().Contains("https://"),"cancelled URL redacted");}
    }

    static async Task Progress(Action<bool,string> check) {
        static async Task<bool> Soon(Func<bool> done){for(int i=0;i<400&&!done();i++)await Task.Delay(5);return done();}
        // Real client, sites released one at a time and out of order.
        var sites=Hosts.Select(_=>Gate()).ToArray();var lookup=Gate();
        using(var service=new PurityService(new PurityClient(new FakeHandler(async (req,ct)=>{
            var i=Array.IndexOf(Hosts,req.RequestUri!.Host);
            if(i<0){await lookup.Task.WaitAsync(ct);return Reply(Lookup());}
            await sites[i].Task.WaitAsync(ct);
            return i==4?throw new HttpRequestException():Reply(Trace(i==1?"8.8.8.8":V4));
        })),new MemoryPurityKeyStore())) {
            int events=0;service.Progressed+=()=>Interlocked.Increment(ref events);
            check(service.Progress is null,"no progress before a check");
            var run=service.CheckAsync();
            check(service.Progress is {Count:6} first&&first.All(s=>s.State==PurityStepState.Waiting)&&first.Select(s=>s.Name).SequenceEqual(Names),"six waiting sites in order");
            var finished=new HashSet<int>();var ok=true;
            foreach(var i in new[]{3,4,1,0,5,2}) {
                sites[i].SetResult();finished.Add(i);
                ok&=await Soon(()=>service.Progress!.Count(s=>s.State!=PurityStepState.Waiting)==finished.Count);
                var steps=service.Progress!;
                ok&=steps.Select((s,n)=>s.State==(!finished.Contains(n)?PurityStepState.Waiting:n==4?PurityStepState.Silent:PurityStepState.Answered)&&(s.State==PurityStepState.Answered)==(s is {LatencyMs:>=0,CountryCode:"JP"})).All(x=>x);
                ok&=service is {Result:null,Busy:true,State:PurityState.Checking}&&!string.Concat(steps).Contains("93.184")&&!JsonSerializer.Serialize(steps).Contains("8.8.8.8");
                ok&=PurityText.CheckingTitle(steps)==(finished.Count==6?"正在查询线路标记":"正在检测");
            }
            check(ok&&events==6,"each site appears once, without address, verdict or official result");
            lookup.SetResult();await run;
            check(service is {Progress:null,Busy:false,ResultIsPrevious:false,Result.ExitCount:2}&&events==6,"finished check leaves no progress");
        }
        // Whatever ends a check also drops its progress; late reports change nothing and raise nothing.
        foreach(var end in new[]{"save","clear","offline","change","dispose","failure"}) {
            var reports=new List<Action<PurityStep>>();var holds=new List<TaskCompletionSource<(PurityState,PurityResult?)>>();var at=DateTimeOffset.Now;
            var old=new PurityResult(V4,at,Proxy:false,Vpn:false,Tor:false,Hosting:false,Compromised:false);
            using var service=new PurityService((_,_,_,report)=>{reports.Add(report);var hold=new TaskCompletionSource<(PurityState,PurityResult?)>(TaskCreationOptions.RunContinuationsAsynchronously);holds.Add(hold);return hold.Task;},new MemoryPurityKeyStore(),()=>at);
            var run=service.CheckAsync();await Soon(()=>holds.Count==1);holds[0].SetResult((PurityState.Ready,old));await run;at=at.AddMinutes(1);
            run=service.CheckAsync();await Soon(()=>holds.Count==2);
            reports[0](new(Names[0],PurityStepState.Answered,1,"US"));
            check(service.Progress!.All(s=>s.State==PurityStepState.Waiting),"report of the finished check stays out of the next one");
            reports[1](new(Names[2],PurityStepState.Answered,7,"JP"));
            check(service.Progress![2] is {LatencyMs:7}&&ReferenceEquals(service.Result,old)&&service.ResultIsPrevious,"progress is kept apart from the old result");
            switch(end) {
                case "save":service.SaveKey("fake");break;
                case "clear":service.ClearKey();break;
                case "offline":service.Network(false);break;
                case "change":service.NetworkChanged();break;
                case "dispose":service.Dispose();break;
                default:holds[1].SetException(new IOException("simulated"));await run;break;
            }
            int events=0;service.Progressed+=()=>events++;
            check(service is {Progress:null,Busy:false}&&ReferenceEquals(service.Result,old),end+" drops the progress and keeps the old result");
            reports[1](new(Names[3],PurityStepState.Answered,8,"JP"));
            check(service.Progress is null&&events==0,"late report after "+end);
            if(end is "save" or "clear")check(!service.ResultIsPrevious&&service.State==PurityState.Ready,"stopping by "+end+" gives the old result its former standing back");
            else if(end!="dispose")check(service.ResultIsPrevious,end+" shows the old result as previous");
            if(end=="change") {
                at=at.AddMinutes(1);var next=service.CheckAsync();await Soon(()=>holds.Count==3);
                reports[1](new(Names[3],PurityStepState.Answered,8,"JP"));holds[1].TrySetResult((PurityState.Ready,old with{Vpn=true}));await run;
                check(service.Progress!.All(s=>s.State==PurityStepState.Waiting)&&events==0&&service.Busy,"cancelled check cannot touch the newer one");
                holds[2].SetResult((PurityState.Ready,old));await next;check(service is {Progress:null,ResultIsPrevious:false},"newer check finishes normally");
            }
            holds[1].TrySetResult((PurityState.Failed,null));await run;
        }
        // The client itself stays silent once cancelled.
        using var stop=new CancellationTokenSource();var entered=Gate();var release=Gate();int late=0;
        using var client=new PurityClient(new FakeHandler(async (_,_)=>{entered.TrySetResult();await release.Task;return Reply(Trace());}));
        var pending=client.CheckAsync(null,stop.Token,progress:_=>Interlocked.Increment(ref late));await entered.Task;stop.Cancel();release.SetResult();
        try{await pending;check(false,"cancelled client must throw");}catch(OperationCanceledException){}
        check(late==0,"no progress after cancellation");
    }
}
