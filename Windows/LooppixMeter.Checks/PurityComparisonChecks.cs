using System.Text.Json;
using LooppixMeter.Core;

static class PurityComparisonChecks {
    const string Ip1="203.0.113.11",Ip2="203.0.113.22",Ip3="203.0.113.33",Ip4="203.0.113.44",Ip5="203.0.113.55",Ip6="203.0.113.66";
    const string IpV6Full="2001:0db8:0000:0000:0000:0000:0000:0011",IpV6Short="2001:db8::11";

    static PuritySite[] Sites(string? country,params long?[] latencies) {
        var list=new PuritySite[6];
        for(var i=0;i<6;i++) {
            var ms=i<latencies.Length?latencies[i]:100;
            list[i]=ms is null
                ?new(PurityClient.Targets[i].Name,null,null,PuritySiteStatus.Silent,null)
                :new(PurityClient.Targets[i].Name,ms,country,PurityEvaluator.Supported(country)==false?PuritySiteStatus.UnsupportedRegion:PuritySiteStatus.SameExit,true);
        }
        return list;
    }

    static PurityResult Make(
        string? ip,
        DateTimeOffset at,
        string? country="JP",
        string? city="Tokyo",
        string? region="Tokyo",
        string? provider="示例宽带",
        bool? vpn=false,
        bool? proxy=false,
        bool? tor=false,
        bool? hosting=false,
        bool? compromised=false,
        bool? warp=false,
        int exitCount=1,
        PuritySite[]? sites=null) {
        var actualSites=sites??Sites(country,120,130,140,150,160,170);
        return new PurityResult(ip,at,country,region,city,provider,hosting==true?"Hosting":"Residential",proxy,vpn,tor,hosting,compromised,warp,exitCount) {
            Sites=actualSites
        };
    }

    public static async Task Run(Action<bool,string> check) {
        var t0=new DateTimeOffset(2026,12,27,10,0,0,TimeSpan.FromHours(8));

        foreach(var (ip,echo) in new[]{(Ip1,Ip1),(Ip1,"::ffff:"+Ip1),(IpV6Short,IpV6Full.ToUpperInvariant()),(IpV6Full,IpV6Short)}){
            var body=JsonSerializer.Serialize(new Dictionary<string,object>{
                ["status"]="ok",[ip]=new{network=new{provider="示例 "+echo},location=new{country_code="JP",city_name="Tokyo "+echo,region_name="线路 "+echo}}
            });
            var parsed=PurityParser.ParseProxyCheck(ip,System.Net.HttpStatusCode.OK,body,t0).Result;
            check(parsed is {Provider:"示例",City:"Tokyo",Region:"线路"},"redact exit in ordinary result");
            var raw=Make(ip,t0,city:"Tokyo "+echo,provider:"示例 ["+echo+"]");
            var cmp=new PurityComparison();
            check(cmp.Record(raw)&&!JsonSerializer.Serialize(cmp.Items).Contains(echo,StringComparison.OrdinalIgnoreCase)&&
                !PurityText.Region(raw).Contains(echo,StringComparison.OrdinalIgnoreCase),"redact exit in comparison and spoken region");
        }
        // 1. Default naming (Chinese place, country verification, external text cleaning) & IP secrecy.
        {
            var cmp=new PurityComparison();
            var jp=Make(Ip1,t0,"JP","Tokyo","Tokyo","示例宽带");
            var sg=Make(Ip2,t0.AddMinutes(1),"SG","Singapore","Singapore","示例\u202e\n机房\0");
            var mismatch=Make(Ip3,t0.AddMinutes(2),"US","New York","New York","云商",sites:Sites("DE",100,110,120,130,140,150));
            var unknown=Make(Ip4,t0.AddMinutes(3),null,null,null,"---");
            check(cmp.Record(jp)&&cmp.Record(sg)&&cmp.Record(mismatch)&&cmp.Record(unknown),"comparison records valid results");

            var byMask=cmp.Items.ToDictionary(x=>x.DefaultName);
            check(byMask.ContainsKey("日本 · 东京 · 示例宽带")&&byMask["日本 · 东京 · 示例宽带"] is {CountryCode:"JP",City:"Tokyo",RegionName:"Tokyo",Provider:"示例宽带",HasAutoName:true},"comparison default name uses Chinese city and provider and keeps raw fields");
            check(byMask.ContainsKey("新加坡 · 示例 机房")&&byMask["新加坡 · 示例 机房"] is {CountryCode:"SG",Provider:"示例 机房",HasAutoName:true},"comparison cleans provider and omits duplicate city-country");
            check(byMask.ContainsKey("美国 · 云商")&&byMask["美国 · 云商"] is {CountryCode:"US",City:null,RegionName:null,Place:null,Region:"美国",Provider:"云商",HasAutoName:true},"comparison drops unverified city when sites disagree on country");
            check(byMask.ContainsKey("203.0.*.*")&&byMask["203.0.*.*"] is {CountryCode:null,City:null,RegionName:null,Provider:null,HasAutoName:false,CountryName:null,RegionText:null,Country:"未知"},"comparison falls back to masked IP when country and provider absent");

            // Provider-only entry without a country still has an auto name, while its structured region stays null.
            var providerOnly=Make(Ip5,t0.AddMinutes(4),null,null,null,"仅运营商");
            check(cmp.Record(providerOnly)&&cmp.Items.Single(x=>x.DefaultName=="仅运营商") is {CountryCode:null,Provider:"仅运营商",HasAutoName:true,RegionText:null,Country:"未知"},"comparison provider-only has auto name without country");

            // Serialization & ToString must never expose raw IP.
            var serialized=JsonSerializer.Serialize(cmp)+JsonSerializer.Serialize(cmp.Items)+string.Join("|",cmp.Items.Select(i=>i.ToString()));
            foreach(var ip in new[]{Ip1,Ip2,Ip3,Ip4,Ip5})
                check(!serialized.Contains(ip,StringComparison.Ordinal),"comparison never exposes raw IP "+ip);
        }

        // 2. Median latency (odd, even rounding, ignoring silent sites).
        {
            check(PurityComparison.MedianLatency(Sites("JP",300,100,200,null,null,null))==200,"comparison odd median latency");
            check(PurityComparison.MedianLatency(Sites("JP",100,120,140,150,180,220))==145,"comparison even median latency exact");
            check(PurityComparison.MedianLatency(Sites("JP",100,140,141,200,null,null))==141,"comparison even median latency rounds up .5");
            check(PurityComparison.MedianLatency(Sites("JP",null,null,null,null,null,null)) is null,"comparison all silent latency null");
        }

        // 3. Capacity 5 (newest evicts oldest), same exit updates & keeps custom name (including IPv6 canonicalization), remove & clear.
        {
            var cmp=new PurityComparison();
            var events=0;cmp.Changed+=()=>events++;
            cmp.Record(Make(Ip1,t0,"JP","Tokyo",provider:"节点1",vpn:true));
            var id1=cmp.Items.Single().Id;
            check(cmp.Rename(id1,"日本 1")&&cmp.Items.Single().DisplayName=="日本 1"&&cmp.Items.Single().HasCustomName,"comparison rename applies");

            // Re-check same exit -> updates score/latency/raw fields, preserves custom name & Id.
            cmp.Record(Make(Ip1,t0.AddMinutes(1),"JP","Osaka","Osaka","新宽带",vpn:false,sites:Sites("JP",80,90,100,110,120,130)));
            check(cmp.Items.Count==1&&cmp.Items[0] is {Id:var keptId,CustomName:"日本 1",HasCustomName:true,DisplayName:"日本 1",City:"Osaka",Provider:"新宽带",DefaultName:"日本 · 大阪 · 新宽带",Score:96,MedianLatencyMs:105}&&keptId==id1,"comparison recheck updates raw fields and keeps custom name");

            // IPv6 canonical match.
            cmp.Record(Make(IpV6Full,t0.AddMinutes(2),"US","New York",provider:"V6"));
            var v6Id=cmp.Items.Single(x=>x.Country=="美国").Id;
            cmp.Rename(v6Id,"美V6");
            cmp.Record(Make(IpV6Short,t0.AddMinutes(3),"US","New York",provider:"V6",vpn:true));
            check(cmp.Items.Count==2&&cmp.Items.Single(x=>x.Id==v6Id) is {CustomName:"美V6",Score:64},"comparison deduplicates canonical IPv6");
            check(!JsonSerializer.Serialize(cmp.Items).Contains(IpV6Short)&&!JsonSerializer.Serialize(cmp.Items).Contains(IpV6Full),"comparison never serializes raw IPv6");

            // Fill to 5, then 6th evicts oldest (id1, which was sequence 2; v6 was sequence 4).
            cmp.Record(Make(Ip3,t0.AddMinutes(4),"SG",null,null,"节点3"));
            cmp.Record(Make(Ip4,t0.AddMinutes(5),"DE",null,null,"节点4"));
            cmp.Record(Make(Ip5,t0.AddMinutes(6),"GB",null,null,"节点5"));
            check(cmp.Items.Count==5,"comparison holds up to 5 items");
            cmp.Record(Make(Ip6,t0.AddMinutes(7),"FR",null,null,"节点6"));
            check(cmp.Items.Count==5&&cmp.Items.All(x=>x.Id!=id1)&&cmp.Items.Any(x=>x.Country=="法国"),"comparison 6th entry evicts oldest");

            // Remove one & Clear.
            var beforeRemove=events;
            check(cmp.Remove(v6Id)&&cmp.Items.Count==4&&events==beforeRemove+1,"comparison remove deletes one entry and raises Changed");
            check(!cmp.Remove("missing-id"),"comparison remove missing returns false");
            cmp.Clear();
            check(cmp.Items.Count==0,"comparison clear empties list");
        }

        // 4. Custom name sanitization: control chars stripped, max 16 user-perceived characters (emoji/combining), empty restores default.
        {
            var cmp=new PurityComparison();
            cmp.Record(Make(Ip1,t0,"JP","Tokyo",provider:"示例宽带"));
            var id=cmp.Items.Single().Id;

            cmp.Rename(id,"  \u0000日本\t\r\n\u202e主力\u0007  ");
            check(cmp.Items.Single().CustomName=="日本 主力","comparison custom name strips control and bidi chars");

            // 17 user-perceived characters using 4-byte flags, ZWJ family emoji, combining marks, and CJK.
            var seventeen="🇯🇵👨‍👩‍👧e\u0301四五六七八九十甲乙丙丁戊己庚";
            cmp.Rename(id,seventeen);
            var kept=cmp.Items.Single().CustomName!;
            check(new System.Globalization.StringInfo(kept).LengthInTextElements==16&&kept.StartsWith("🇯🇵👨‍👩‍👧e\u0301")&&!kept.EndsWith("庚"),"comparison custom name caps at 16 grapheme clusters");

            cmp.Rename(id,"   \r\n\t\u202e  ");
            check(cmp.Items.Single().CustomName is null&&!cmp.Items.Single().HasCustomName&&cmp.Items.Single().DisplayName=="日本 · 东京 · 示例宽带","comparison blank custom name restores default");

            // Literally naming a node "未知线路" is still a user's custom name, not an unnamed fallback.
            cmp.Rename(id,"未知线路");
            check(cmp.Items.Single() is {CustomName:"未知线路",HasCustomName:true,DisplayName:"未知线路"},"comparison keeps literal unknown-line custom name");
        }

        // 5. Sorting tiers & "最干净" marking rules.
        {
            var cmp=new PurityComparison();
            // Single scored item -> no "最干净".
            cmp.Record(Make(Ip1,t0,"JP","Tokyo",provider:"单条",vpn:false,sites:Sites("JP",150,150,150,150,150,150)));
            check(!cmp.Items.Single().IsCleanest,"comparison single scored item never marked cleanest");

            // Add:
            // - Ip2: supported, 6/6, score 96, latency 110ms (beats Ip1 on latency!)
            // - Ip3: supported, 5/6 (1 silent), score capped at 89, latency 80ms -> sorts AFTER 6/6 tier and is no longer the cleanest
            // - Ip4: unsupported HK, 6/6, score 46, latency 40ms -> tier 2, never cleanest
            // - Ip5: unscored (vpn=null), 6/6, latency 30ms -> after all scored items, never cleanest
            cmp.Record(Make(Ip2,t0.AddMinutes(1),"US","New York",provider:"美6通",vpn:false,sites:Sites("US",110,110,110,110,110,110)));
            cmp.Record(Make(Ip3,t0.AddMinutes(2),"SG",null,null,"新5通",vpn:false,sites:Sites("SG",80,80,80,80,80,null)));
            cmp.Record(Make(Ip4,t0.AddMinutes(3),"HK",null,null,"港不支持",vpn:false,sites:Sites("HK",40,40,40,40,40,40)));
            cmp.Record(Make(Ip5,t0.AddMinutes(4),"DE",null,null,"德无分",vpn:null,sites:Sites("DE",30,30,30,30,30,30)));

            var order=cmp.Items.Select(x=>x.DefaultName).ToArray();
            check(order.SequenceEqual([
                "美国 · 纽约 · 美6通",
                "日本 · 东京 · 单条",
                "新加坡 · 新5通",
                "中国香港 · 港不支持",
                "德国 · 德无分"
            ]),"comparison sorts: scored supported 6/6 (score, latency) -> partial -> unsupported -> unscored");

            // Cleanest rule: highest score (96), tie-break lowest latency (110ms on 美6通), excluding unsupported/unscored.
            check(cmp.Items.Count(x=>x.IsCleanest)==1&&cmp.Items.Single(x=>x.IsCleanest).DefaultName=="美国 · 纽约 · 美6通"&&cmp.Items.Single(x=>x.DefaultName=="新加坡 · 新5通").Score==89,"comparison cleanest picks highest score then lowest latency");

            // Verify unsupported items never get cleanest even when 2+ unsupported items are scored.
            var onlyBad=new PurityComparison();
            onlyBad.Record(Make(Ip1,t0,"HK",null,null,"港1",vpn:false,sites:Sites("HK",30,30,30,30,30,30)));
            onlyBad.Record(Make(Ip2,t0.AddMinutes(1),"CN",null,null,"陆1",vpn:true,sites:Sites("CN",20,20,20,20,20,20)));
            check(onlyBad.Items.All(x=>!x.IsCleanest),"comparison unsupported nodes never marked cleanest");

            // Verify 1 scored + 1 unscored (< 2 scored) gets no cleanest.
            var oneScored=new PurityComparison();
            oneScored.Record(Make(Ip1,t0,"JP","Tokyo",provider:"有分",vpn:false));
            oneScored.Record(Make(Ip2,t0.AddMinutes(1),"US","New York",provider:"无分",vpn:null));
            check(oneScored.Items.All(x=>!x.IsCleanest),"comparison fewer than 2 scored nodes gets no cleanest");
        }

        // 6. PurityService integration: failures/no-response/cancel excluded, NetworkChanged/SaveKey/offline keeps existing but drops invalidated check, Clear blocks stale callback.
        {
            var at=t0;
            var started=new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
            var release=new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
            var call=0;
            Func<int,Task<(PurityState,PurityResult?)>> plan=async n=>n switch {
                1=>(PurityState.Ready,Make(Ip1,at,"JP","Tokyo",provider:"节点1")),
                2=>(PurityState.Failed,Make(Ip2,at,"US","New York",provider:"失败带trace",vpn:null)),
                3=>(PurityState.Ready,Make(null,at,null,null,null,null,exitCount:0,sites:Sites(null,null,null,null,null,null))),
                4=>await Hold(Make(Ip3,at,"SG",null,null,"被换网打断")),
                5=>await Hold(Make(Ip4,at,"DE",null,null,"被清空打断")),
                6=>(PurityState.Ready,Make(Ip5,at,"FR",null,null,"清空后新测")),
                _=>throw new InvalidOperationException()
            };
            async Task<(PurityState,PurityResult?)> Hold(PurityResult r){started.TrySetResult();await release.Task;return (PurityState.Ready,r);}

            using var svc=new PurityService((_,_,_)=>plan(Interlocked.Increment(ref call)),new MemoryPurityKeyStore(),()=>at);

            // 1: valid Ready -> added.
            await svc.CheckAsync();
            check(svc.Comparison.Items.Count==1&&svc.Comparison.Items[0].Country=="日本","service records completed check with main exit");

            // 2: Failed (even with partial result) -> NOT added.
            at=at.AddSeconds(20);
            await svc.CheckAsync();
            check(svc.Comparison.Items.Count==1,"service does not record failed check");

            // 3: Ready with 0 exits (all 6 silent) -> NOT added.
            at=at.AddSeconds(20);
            await svc.CheckAsync();
            check(svc.Comparison.Items.Count==1,"service does not record all-silent check");

            // 4: NetworkChanged during check -> keeps existing (日本), drops invalidated check (新加坡).
            at=at.AddSeconds(20);
            var check4=svc.CheckAsync();
            await started.Task.WaitAsync(TimeSpan.FromSeconds(2));
            svc.NetworkChanged();
            check(svc.Comparison.Items.Count==1&&svc.Comparison.Items[0].Country=="日本","service NetworkChanged keeps existing comparison items");
            release.SetResult();
            await check4;
            check(svc.Comparison.Items.Count==1&&svc.Comparison.Items[0].Country=="日本","service invalidated check after NetworkChanged never enters comparison");

            // SaveKey / ClearKey / Offline also keep existing comparison items.
            svc.SaveKey("fake-key");
            svc.ClearKey();
            svc.Network(false);
            svc.Network(true);
            check(svc.Comparison.Items.Count==1&&svc.Comparison.Items[0].Country=="日本","service key changes and offline keep existing comparison items");

            // 5: Clear() called while check is in flight -> stale callback arriving after Clear() MUST NOT add old result back!
            started=new(TaskCreationOptions.RunContinuationsAsynchronously);
            release=new(TaskCreationOptions.RunContinuationsAsynchronously);
            at=at.AddSeconds(20);
            var check5=svc.CheckAsync();
            await started.Task.WaitAsync(TimeSpan.FromSeconds(2));
            svc.Comparison.Clear();
            check(svc.Comparison.Items.Count==0,"service Clear empties comparison immediately");
            release.SetResult();
            await check5;
            check(svc.Comparison.Items.Count==0,"service callback from check started before Clear does not repopulate comparison");

            // 6: New check started AFTER Clear() IS recorded normally.
            at=at.AddSeconds(20);
            await svc.CheckAsync();
            check(svc.Comparison.Items.Count==1&&svc.Comparison.Items[0].Country=="法国","service check started after Clear is recorded");
        }
    }
}
