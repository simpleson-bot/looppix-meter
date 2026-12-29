using LooppixMeter.Core;
using System.Globalization;
using System.Text.Json;
using System.Text.RegularExpressions;

static class I18nChecks {
    static readonly Regex PlaceholderRe=new(@"\{([a-zA-Z0-9_]+)\}",RegexOptions.Compiled);
    static readonly Regex HanRe=new(@"[\u4e00-\u9fff]",RegexOptions.Compiled);
    static readonly Regex KeyCallRe=new(@"I18n\.(T|F|Plural)\s*\(\s*""([a-zA-Z0-9_.-]+)""",RegexOptions.Compiled);
    static readonly string[] TwBlacklist=["網路","軟體","專案","雪梨","舊金山","帳號","滑鼠","設定里","里面","这里","那里","哪里","之后","最干淨","數據","默认","默認"];
    static readonly HashSet<char> SimplifiedOnly=new("网软设宽录夹储复隐净简图显标时检测页额读错问关户数项记进线节转广体总选确识连应发无从这们为让个会来没还说对点过样开");

    // Explicit allowlist of Chinese string literals in Core/Desktop source files, with reason per entry.
    // Anything outside this table fails the source scan check.
    static readonly Dictionary<string,(string Literal,string Reason)[]> SourceAllowlist=new(StringComparer.OrdinalIgnoreCase) {
        ["I18n.cs"]=[
            ("--- 繁體中文 ---","Release notes section delimiter defined by i18n spec")
        ],
        ["OrcaTask.cs"]=[
            ("Orca 任务","Stored index sentinel preserved for backward-compatible reading of existing usage caches"),
            (@"^[ \t]*## (?:My request:|我的请求：)","User prompt heading regex recognizing Chinese Orca prompts")
        ],
        ["Usage.cs"]=[
            ("补充：","Stored follow-up marker in existing usage caches; localized on display via DisplayText"),
            ("[已隐藏]","Stored redaction marker in existing usage caches; localized on display via DisplayText"),
            ("## 我的请求：","User prompt delimiter recognizing Chinese Orca prompts"),
            ("补充确认：","User prompt cleaning rule formatting Chinese question replies"),
            ("；","User prompt cleaning rule separator for Chinese question replies"),
            ("确认：","User prompt cleaning rule label for Chinese question replies"),
            ("\n答复：","User prompt cleaning rule label for Chinese question replies"),
            ("(?i)(?:api[_ -]?key|password|密码|cookie|access[_ -]?token|refresh[_ -]?token|token)\\s*[:=：]\\s*[\"']?[^\\s\"',;，；]+","Secret redaction regex matching Chinese password/colon/punctuation"),
            ("我的请求：","User prompt cleaning rule skipping Chinese heading line"),
            ("^(?:那你再|然后|另外|还有|现在|那|你再|请你|麻烦你|能帮我|我还想|我想要|我想|我希望|能不能|可不可以|能否|帮我|请)[，,：: ]*","User prompt cleaning rule stripping Chinese polite prefixes"),
            ("[：:]","User prompt cleaning rule splitting Chinese/ASCII colon"),
            ("不要","User prompt cleaning rule preserving Chinese prohibitions"),
            ("能不能","User prompt cleaning rule distinguishing polite questions from prohibitions"),
            ("不能","User prompt cleaning rule preserving Chinese prohibitions"),
            ("别","User prompt cleaning rule preserving Chinese prohibitions"),
            ("先别","User prompt cleaning rule preserving Chinese prohibitions"),
            ("磨砂","User prompt cleaning rule summarizing Chinese frosted-glass prompts"),
            ("调整","User prompt cleaning rule verb matching"),
            ("调节","User prompt cleaning rule verb matching"),
            ("再透明","User prompt cleaning rule verb matching"),
            ("透明一点","User prompt cleaning rule verb matching"),
            ("淡一点","User prompt cleaning rule verb matching"),
            ("滑块","User prompt cleaning rule disambiguating slider prompts"),
            ("调整磨砂透明度","User prompt cleaning rule concise Chinese title"),
            ("透明度滑块","User prompt cleaning rule matching slider prompts"),
            ("加","User prompt cleaning rule matching add verb"),
            ("添加透明度滑块","User prompt cleaning rule concise Chinese title"),
            ("重置","User prompt cleaning rule matching reset prompts"),
            ("大一点","User prompt cleaning rule matching enlarge prompts"),
            ("明显","User prompt cleaning rule matching visibility prompts"),
            ("放大","User prompt cleaning rule matching enlarge prompts"),
            ("调整重置次数显示","User prompt cleaning rule concise Chinese title"),
            ("识别","User prompt cleaning rule matching detection prompts"),
            ("未找到","User prompt cleaning rule matching not-found prompts"),
            ("修","User prompt cleaning rule matching fix verb"),
            ("检查","User prompt cleaning rule matching check verb"),
            ("解决","User prompt cleaning rule matching resolve verb"),
            ("修复","User prompt cleaning rule concise Chinese title verb"),
            (" Codex 识别","User prompt cleaning rule concise Chinese title suffix"),
            ("^把(.{2,18}?)(?:调大|变大|缩小|改小|放大).*$","User prompt cleaning rule regex"),
            ("调整$1","User prompt cleaning rule replacement"),
            ("^(?:再把|把)(.{2,22}?)(?:也)?实际测试一下$","User prompt cleaning rule regex"),
            ("测试$1","User prompt cleaning rule replacement"),
            ("^在.{1,16}?(?:里面|中|里)(?=(?:加|添加|增加|设置|调整))","User prompt cleaning rule regex"),
            ("^(?:加入|增加|加上|加)(?:一个|一下)?","User prompt cleaning rule regex"),
            ("添加","User prompt cleaning rule replacement"),
            ("(?:一下|一点点|一点|可以吗|好吗|吧)$","User prompt cleaning rule regex")
        ],
        ["SettingsWindow.cs"]=[
            ("简体中文","Native language self-name required in language picker regardless of active UI language"),
            ("繁體中文","Native language self-name required in language picker regardless of active UI language")
        ]
    };

    public static void Run(string tempDir,Action<bool,string> check) {
        var savedLang=I18n.Current;
        var savedProvider=I18n.SystemTagProvider;
        var savedCulture=CultureInfo.CurrentCulture;
        try {
            CheckDictionaries(check);
            CheckPlaceNames(check);
            CheckLanguageMapping(check);
            CheckPreferences(tempDir,check);
            CheckNumbersAndDates(check);
            CheckUpdateNotes(check);
            CheckCrossLanguageConsistency(tempDir,check);
            CheckWin32Limits(check);
            CheckSourceFiles(check);
        }finally {
            I18n.Current=savedLang;
            I18n.SystemTagProvider=savedProvider;
            CultureInfo.CurrentCulture=savedCulture;
        }
    }

    static void CheckDictionaries(Action<bool,string> check) {
        var hans=I18n.Table(AppLanguage.ZhHans);
        var hant=I18n.Table(AppLanguage.ZhHant);
        var en=I18n.Table(AppLanguage.En);
        check(hans.Count>500,"i18n zh-Hans table loaded");
        check(hans.Keys.ToHashSet().SetEquals(hant.Keys),"i18n zh-Hant keys match zh-Hans");
        check(hans.Keys.ToHashSet().SetEquals(en.Keys),"i18n en keys match zh-Hans");
        var emptyBad=new List<string>();
        var phBad=new List<string>();
        var twBad=new List<string>();
        var simpBad=new List<string>();
        var quoteBad=new List<string>();
        var enHanBad=new List<string>();
        foreach(var key in hans.Keys) {
            var sHans=hans[key];
            var sHant=hant.GetValueOrDefault(key,"");
            var sEn=en.GetValueOrDefault(key,"");
            if(string.IsNullOrWhiteSpace(sHans)||string.IsNullOrWhiteSpace(sHant)||string.IsNullOrWhiteSpace(sEn))
                emptyBad.Add(key);
            var p1=PlaceholderRe.Matches(sHans).Select(m=>m.Groups[1].Value).ToHashSet();
            var p2=PlaceholderRe.Matches(sHant).Select(m=>m.Groups[1].Value).ToHashSet();
            var p3=PlaceholderRe.Matches(sEn).Select(m=>m.Groups[1].Value).ToHashSet();
            if(!p1.SetEquals(p2)||!p1.SetEquals(p3))phBad.Add(key);
            foreach(var bad in TwBlacklist)
                if(sHant.Contains(bad,StringComparison.Ordinal))twBad.Add($"{key}:{bad}");
            if(sHant.Contains('“')||sHant.Contains('”'))quoteBad.Add(key);
            var leaked=sHant.Where(c=>SimplifiedOnly.Contains(c)).Distinct().ToArray();
            if(leaked.Length>0)simpBad.Add($"{key}:{new string(leaked)}");
            if(HanRe.IsMatch(sEn))enHanBad.Add(key);
        }
        check(emptyBad.Count==0,"i18n no empty values"+(emptyBad.Count>0?" ("+string.Join(",",emptyBad.Take(5))+")":""));
        check(phBad.Count==0,"i18n placeholders match across 3 languages"+(phBad.Count>0?" ("+string.Join(",",phBad.Take(5))+")":""));
        check(twBad.Count==0,"i18n zh-Hant free of Taiwan blacklist"+(twBad.Count>0?" ("+string.Join(",",twBad.Take(5))+")":""));
        check(quoteBad.Count==0,"i18n zh-Hant uses corner quotes"+(quoteBad.Count>0?" ("+string.Join(",",quoteBad.Take(5))+")":""));
        check(simpBad.Count==0,"i18n zh-Hant free of simplified-only chars"+(simpBad.Count>0?" ("+string.Join(",",simpBad.Take(5))+")":""));
        check(enHanBad.Count==0,"i18n en free of Chinese characters"+(enHanBad.Count>0?" ("+string.Join(",",enHanBad.Take(5))+")":""));

        // Fallback chain: missing key returns key, never throws.
        I18n.Current=AppLanguage.En;
        check(I18n.T("no.such.i18n.key")=="no.such.i18n.key","i18n missing key falls back to key");
        check(I18n.F("no.such.{x}",("x",1))=="no.such.1","i18n F on missing key never throws");
        check(I18n.Plural("no.such.plural",1,("n",1))=="no.such.plural.one","i18n Plural on missing key never throws");
        // Single-pass formatting: replacement value containing {other} is not expanded.
        check(I18n.Format("{a}-{b}",("a","{b}"),("b","ok"))=="{b}-ok","i18n Format is single-pass");
    }

    static void CheckPlaceNames(Action<bool,string> check) {
        var repo=FindRepoRoot();
        if(repo is null){check(false,"locate repo root for place-names check");return;}
        using var hansDoc=JsonDocument.Parse(File.ReadAllText(Path.Combine(repo,"Assets","place-names.json")));
        using var hantDoc=JsonDocument.Parse(File.ReadAllText(Path.Combine(repo,"Assets","place-names-zh-Hant.json")));
        foreach(var section in new[]{"cities","regions"}) {
            var sObj=hansDoc.RootElement.GetProperty(section);
            var tObj=hantDoc.RootElement.GetProperty(section);
            var sPairs=new HashSet<string>(StringComparer.Ordinal);
            foreach(var country in sObj.EnumerateObject())
                foreach(var place in country.Value.EnumerateObject())
                    sPairs.Add(country.Name+":"+place.Name);
            var tPairs=new HashSet<string>(StringComparer.Ordinal);
            var bad=new List<string>();
            foreach(var country in tObj.EnumerateObject()) {
                foreach(var place in country.Value.EnumerateObject()) {
                    tPairs.Add(country.Name+":"+place.Name);
                    var v=place.Value.GetString()??"";
                    if(string.IsNullOrWhiteSpace(v))bad.Add("empty:"+country.Name+":"+place.Name);
                    foreach(var tw in TwBlacklist)if(v.Contains(tw,StringComparison.Ordinal))bad.Add("tw:"+country.Name+":"+place.Name+"="+v);
                    if(v.Any(c=>SimplifiedOnly.Contains(c)))bad.Add("simp:"+country.Name+":"+place.Name+"="+v);
                }
            }
            check(sPairs.SetEquals(tPairs),$"place-names-zh-Hant {section} keys match place-names.json ({sPairs.Count})");
            check(bad.Count==0,$"place-names-zh-Hant {section} valid HK zh-Hant"+(bad.Count>0?" ("+string.Join(",",bad.Take(5))+")":""));
        }
        var cBad=new List<string>();
        foreach(var country in hantDoc.RootElement.GetProperty("countries").EnumerateObject()) {
            var v=country.Value.GetString()??"";
            if(string.IsNullOrWhiteSpace(v))cBad.Add("empty:"+country.Name);
            foreach(var tw in TwBlacklist)if(v.Contains(tw,StringComparison.Ordinal))cBad.Add("tw:"+country.Name+"="+v);
            if(v.Any(c=>SimplifiedOnly.Contains(c)))cBad.Add("simp:"+country.Name+"="+v);
        }
        check(cBad.Count==0,"place-names-zh-Hant countries valid HK zh-Hant"+(cBad.Count>0?" ("+string.Join(",",cBad.Take(5))+")":""));
        I18n.Current=AppLanguage.ZhHans;
        check(PlaceNames.City("US","San Francisco")=="旧金山"&&PlaceNames.City("AU","Sydney")=="悉尼"&&PlaceNames.City("AE","Dubai")=="迪拜"&&PlaceNames.City("CA","Montreal")=="蒙特利尔","place names zh-Hans");
        check(PurityText.CountryName("CN")=="中国大陆"&&PurityText.CountryName("HK")=="中国香港"&&PurityText.CountryName("MO")=="中国澳门"&&PurityText.CountryName("TW")=="中国台湾","country short names zh-Hans");

        I18n.Current=AppLanguage.ZhHant;
        check(PlaceNames.City("US","San Francisco")=="三藩市"&&PlaceNames.City("US","New York")=="紐約"&&PlaceNames.City("AU","Sydney")=="悉尼"&&PlaceNames.City("AE","Dubai")=="杜拜"&&PlaceNames.City("CA","Montreal")=="滿地可","place names HK zh-Hant");
        check(PurityText.CountryName("CN")=="中國大陸"&&PurityText.CountryName("HK")=="中國香港"&&PurityText.CountryName("MO")=="中國澳門"&&PurityText.CountryName("TW")=="中國台灣","country short names HK zh-Hant");
        check(PurityText.CountryName("AU")=="澳洲"&&PurityText.CountryName("NZ")=="紐西蘭"&&PurityText.CountryName("IT")=="意大利"&&PurityText.CountryName("AE")=="阿聯酋"&&PurityText.CountryName("SA")=="沙特阿拉伯"&&PurityText.CountryName("QA")=="卡塔爾"&&PurityText.CountryName("HR")=="克羅地亞"&&PurityText.CountryName("KE")=="肯尼亞"&&PurityText.CountryName("NG")=="尼日利亞"&&PurityText.CountryName("KZ")=="哈薩克斯坦","HK country overrides zh-Hant");

        I18n.Current=AppLanguage.En;
        check(PlaceNames.City("US","San Francisco")=="San Francisco"&&PlaceNames.Region("US","California")=="California","place names en keep English");
        check(PurityText.CountryName("CN")=="Mainland China"&&PurityText.CountryName("HK")=="Hong Kong"&&PurityText.CountryName("MO")=="Macao"&&PurityText.CountryName("TW")=="Taiwan"&&PurityText.CountryName("US")=="United States","country names en");
    }

    static void CheckLanguageMapping(Action<bool,string> check) {
        foreach(var (tag,expected) in new[]{
            ("zh-Hant",AppLanguage.ZhHant),("zh-Hant-HK",AppLanguage.ZhHant),("zh-Hant-TW",AppLanguage.ZhHant),
            ("zh-Hant-MO",AppLanguage.ZhHant),("zh-Hant-SG",AppLanguage.ZhHant),("zh-TW",AppLanguage.ZhHant),
            ("zh-HK",AppLanguage.ZhHant),("zh-MO",AppLanguage.ZhHant),("zh_HK",AppLanguage.ZhHant),
            ("zh",AppLanguage.ZhHans),("zh-CN",AppLanguage.ZhHans),("zh-SG",AppLanguage.ZhHans),("zh-MY",AppLanguage.ZhHans),
            ("zh-Hans",AppLanguage.ZhHans),("zh-Hans-CN",AppLanguage.ZhHans),("zh-Hans-HK",AppLanguage.ZhHans),("zh-Hans-TW",AppLanguage.ZhHans),
            ("en",AppLanguage.En),("en-US",AppLanguage.En),("en-GB",AppLanguage.En),("ja-JP",AppLanguage.En),
            ("ko-KR",AppLanguage.En),("fr-FR",AppLanguage.En),("",AppLanguage.En),(null,AppLanguage.En)
        })
            check(I18n.FromTag(tag)==expected,$"lang tag {tag??"<null>"} -> {expected}");

        check(I18n.Resolve("en","zh-CN")==AppLanguage.En,"explicit en overrides zh-CN");
        check(I18n.Resolve("zh-Hant","en-US")==AppLanguage.ZhHant,"explicit zh-Hant overrides en-US");
        check(I18n.Resolve("zh-Hans","ja-JP")==AppLanguage.ZhHans,"explicit zh-Hans overrides ja-JP");
        check(I18n.Resolve("system","zh-HK")==AppLanguage.ZhHant,"system resolves zh-HK -> zh-Hant");
        check(I18n.Resolve("unknown","ja-JP")==AppLanguage.En,"unknown pref falls back to system");
    }

    static void CheckPreferences(string tempDir,Action<bool,string> check) {
        var oldJson="""{"Theme":"dark","FontSize":"large","Accent":"#3478F6","ShowPercentage":true,"Transparency":55}""";
        var oldPrefs=JsonSerializer.Deserialize<Preferences>(oldJson)!;
        oldPrefs.Normalize();
        check(oldPrefs.Language=="system"&&oldPrefs.Theme=="dark"&&oldPrefs.FontSize=="large"&&oldPrefs.Accent=="#3478F6"&&oldPrefs.ShowPercentage&&oldPrefs.Transparency==55,"old Preferences without Language defaults to system and keeps all settings");

        var unknownJson="""{"Language":"fr-FR","Theme":"light","UsagePalette":"colorful"}""";
        var unknownPrefs=JsonSerializer.Deserialize<Preferences>(unknownJson)!;
        unknownPrefs.Normalize();
        check(unknownPrefs.Language=="system"&&unknownPrefs.Theme=="light"&&unknownPrefs.UsagePalette=="colorful","unknown Language normalizes to system without touching other settings");

        var file=Path.Combine(tempDir,"prefs-lang.json");
        foreach(var lang in new[]{"system","zh-Hans","zh-Hant","en"}) {
            var p=new Preferences{Language=lang,Theme="dark"};
            p.SaveTo(file);
            var loaded=JsonSerializer.Deserialize<Preferences>(File.ReadAllText(file))!;
            loaded.Normalize();
            check(loaded.Language==lang&&loaded.Theme=="dark",$"Preferences round-trip {lang}");
        }
    }

    static void CheckNumbersAndDates(Action<bool,string> check) {
        I18n.Current=AppLanguage.ZhHans;
        check(WeeklyNumbers.Split(999)==("999",""),"zh-Hans 999");
        check(WeeklyNumbers.Split(10_000)==("1","万"),"zh-Hans 10,000");
        check(WeeklyNumbers.Split(99_994_999)==("9999","万"),"zh-Hans 99,994,999");
        check(WeeklyNumbers.Split(99_995_000)==("1","亿"),"zh-Hans 99,995,000 carry");
        check(I18n.ClaudeSetupUrl()=="https://code.claude.com/docs/zh-CN/setup","Claude setup URL zh-Hans");

        I18n.Current=AppLanguage.ZhHant;
        check(WeeklyNumbers.Split(10_000)==("1","萬"),"zh-Hant 10,000");
        check(WeeklyNumbers.Split(99_995_000)==("1","億"),"zh-Hant 99,995,000 carry");
        check(I18n.ClaudeSetupUrl()=="https://code.claude.com/docs/zh-TW/setup","Claude setup URL zh-Hant");

        // Test English numbers & dates under non-English OS cultures (de-DE and zh-CN) to prove fixed culture.
        I18n.Current=AppLanguage.En;
        check(I18n.ClaudeSetupUrl()=="https://code.claude.com/docs/en/setup","Claude setup URL en");
        foreach(var cultureName in new[]{"de-DE","zh-CN","en-US"}) {
            CultureInfo.CurrentCulture=CultureInfo.GetCultureInfo(cultureName);
            check(WeeklyNumbers.Split(999)==("999",""),$"en ({cultureName}) 999");
            check(WeeklyNumbers.Split(1_000)==("1","K"),$"en ({cultureName}) 1,000");
            check(WeeklyNumbers.Split(999_499)==("999","K"),$"en ({cultureName}) 999,499");
            check(WeeklyNumbers.Split(999_500)==("1","M"),$"en ({cultureName}) 999,500 carry -> 1 M");
            check(WeeklyNumbers.Split(999_499_999)==("999","M"),$"en ({cultureName}) 999,499,999");
            check(WeeklyNumbers.Split(999_500_000)==("1","B"),$"en ({cultureName}) 999,500,000 carry -> 1 B");
            check(WeeklyNumbers.Split(1_500_000_000)==("1.5","B"),$"en ({cultureName}) 1.5 B");

            var baseDay=new DateTimeOffset(2026,1,1,17,0,0,TimeZoneInfo.Local.GetUtcOffset(new DateTime(2026,1,1)));
            var sameDay=new DateTimeOffset(2026,1,1,19,10,0,TimeZoneInfo.Local.GetUtcOffset(new DateTime(2026,1,1)));
            var laterDay=new DateTimeOffset(2026,1,4,1,0,0,TimeZoneInfo.Local.GetUtcOffset(new DateTime(2026,1,4)));
            check(I18n.FormatResetAt(sameDay,baseDay)=="Resets 19:10",$"en ({cultureName}) same-day reset");
            check(I18n.FormatResetAt(laterDay,baseDay)=="Resets Jan 4, 01:00",$"en ({cultureName}) multi-day reset");
            check(I18n.FormatWeeklyRange(new(2026,12,24),new(2026,12,30))=="Dec 24 – 30",$"en ({cultureName}) weekly range same month");
            check(I18n.FormatWeeklyRange(new(2026,12,28),new(2027,1,3))=="Dec 28, 2026 – Jan 3, 2027",$"en ({cultureName}) weekly range diff year");
            var days=Enumerable.Range(0,7).Select(i=>I18n.WeeklyWeekday((DayOfWeek)i)).ToArray();
            check(days.SequenceEqual(["Sun","Mon","Tue","Wed","Thu","Fri","Sat"]),$"en ({cultureName}) weekdays Sun-Sat");
        }
    }

    static void CheckUpdateNotes(Action<bool,string> check) {
        var multi="简体第一行\n简体第二行\n--- 繁體中文 ---\n繁體第一行\n繁體第二行\n--- English ---\nEnglish line 1\nEnglish line 2";
        check(UpdateNotes.Extract(multi,AppLanguage.ZhHans)=="简体第一行\n简体第二行","update notes zh-Hans section");
        check(UpdateNotes.Extract(multi,AppLanguage.ZhHant)=="繁體第一行\n繁體第二行","update notes zh-Hant section");
        check(UpdateNotes.Extract(multi,AppLanguage.En)=="English line 1\nEnglish line 2","update notes en section");

        var crlf=multi.Replace("\n","\r\n");
        check(UpdateNotes.Extract(crlf,AppLanguage.ZhHant)=="繁體第一行\n繁體第二行","update notes CRLF zh-Hant");
        check(UpdateNotes.Extract(crlf,AppLanguage.En)=="English line 1\nEnglish line 2","update notes CRLF en");

        var onlyHansAndEn="简体内容\n--- English ---\nEnglish content";
        check(UpdateNotes.Extract(onlyHansAndEn,AppLanguage.En)=="English content","update notes en present");
        check(UpdateNotes.Extract(onlyHansAndEn,AppLanguage.ZhHant)=="简体内容","update notes missing zh-Hant falls back to zh-Hans");

        var onlyHansAndHant="简体内容\n--- 繁體中文 ---\n繁體內容";
        check(UpdateNotes.Extract(onlyHansAndHant,AppLanguage.En)=="简体内容","update notes missing en falls back to zh-Hans");

        var plain="单一语言说明\n第二行";
        foreach(var lang in new[]{AppLanguage.ZhHans,AppLanguage.ZhHant,AppLanguage.En})
            check(UpdateNotes.Extract(plain,lang)==plain,$"update notes without delimiters returns whole string ({lang})");
    }

    static void CheckCrossLanguageConsistency(string tempDir,Action<bool,string> check) {
        var now=new DateTimeOffset(2026,12,28,12,0,0,TimeSpan.Zero);
        PurityResult EvalIn(AppLanguage lang) {
            I18n.Current=lang;
            var sites=PurityClient.TargetDefs.Select((t,i)=>new PuritySite(I18n.T(t.Key),80+i*5,i==0?"US":"JP",i==0?PuritySiteStatus.DifferentExit:PuritySiteStatus.SameExit,i!=0,t.Key)).ToArray();
            var raw=new PurityResult("203.0.113.24",now,"JP","Tokyo","Tokyo","Example ISP","Hosting",Vpn:true,Proxy:false,Hosting:true,Tor:false,Compromised:false,Warp:false,ExitCount:2){Sites=sites};
            return PurityEvaluator.CheckPlace(raw,"JP");
        }
        var rHans=EvalIn(AppLanguage.ZhHans);
        var rHant=EvalIn(AppLanguage.ZhHant);
        var rEn=EvalIn(AppLanguage.En);
        check(rHans.Score==rHant.Score&&rHans.Score==rEn.Score&&rHans.Grade==rHant.Grade&&rHans.Grade==rEn.Grade,"purity score/grade identical across 3 languages");
        check(rHans.LineKind==rHant.LineKind&&rHans.LineKind==rEn.LineKind&&rHans.AllSitesConsistent==rEn.AllSitesConsistent,"purity line kind & consistency identical across 3 languages");
        check(rHans.Deductions.Count==rHant.Deductions.Count&&rHans.Deductions.Count==rEn.Deductions.Count&&rHans.Cap?.Max==rEn.Cap?.Max,"purity deductions & cap identical across 3 languages");
        check(rHans.Sites.Select(s=>s.Status).SequenceEqual(rEn.Sites.Select(s=>s.Status)),"purity site statuses identical across 3 languages");

        // Comparison: auto name updates live, custom name preserved, ordering & cleanest identical.
        I18n.Current=AppLanguage.ZhHans;
        var comp=new PurityComparison();
        var clean=new PurityResult("203.0.113.10",now,"JP","Tokyo","Tokyo","Example ISP","Residential",false,false,false,false,false,false,ExitCount:1){
            Sites=PurityClient.TargetDefs.Select(t=>new PuritySite(I18n.T(t.Key),70,"JP",PuritySiteStatus.SameExit,true,t.Key)).ToArray()};
        comp.Record(rHans);
        comp.Record(clean);
        var customId=comp.Items.First(x=>x.Score==rHans.Score).Id;
        var autoId=comp.Items.First(x=>x.Score==clean.Score).Id;
        comp.Rename(customId,"My Custom Node");
        var hansAuto=comp.Items.Single(x=>x.Id==autoId).DisplayName;
        var cleanestHans=comp.Items.Single(x=>x.IsCleanest).Id;

        I18n.Current=AppLanguage.En;
        var enAuto=comp.Items.Single(x=>x.Id==autoId).DisplayName;
        var enCustom=comp.Items.Single(x=>x.Id==customId).DisplayName;
        var cleanestEn=comp.Items.Single(x=>x.IsCleanest).Id;
        check(cleanestHans==cleanestEn&&enCustom=="My Custom Node"&&hansAuto!=enAuto&&enAuto.Contains("Japan",StringComparison.Ordinal),"comparison preserves custom name & cleanest while updating auto name live");

        // Update rollback flag identical across 3 languages and message switches live.
        var svc=new UpdateService(new Preferences(),()=>{},(_,_,_)=>Task.CompletedTask,preview:true);
        I18n.Current=AppLanguage.ZhHans;
        svc.Start(true,previousFailure:true);
        var rbHans=svc.IsRollbackFailure;var msgHans=svc.Message;
        I18n.Current=AppLanguage.ZhHant;
        var rbHant=svc.IsRollbackFailure;var msgHant=svc.Message;
        I18n.Current=AppLanguage.En;
        var rbEn=svc.IsRollbackFailure;var msgEn=svc.Message;
        check(rbHans&&rbHant&&rbEn&&msgHans!=msgEn&&msgHant!=msgHans&&!HanRe.IsMatch(msgEn),"update rollback flag identical across languages and message switches live");
        svc.DisposeAsync().AsTask().GetAwaiter().GetResult();

        // UsageIndex cache written in zh-Hans loads cleanly under en and translates stored markers on display.
        var home=Path.Combine(tempDir,"i18n-usage-home");
        var sessions=Path.Combine(home,"sessions");
        Directory.CreateDirectory(sessions);
        var logFile=Path.Combine(sessions,"orca.jsonl");
        var cacheFile=Path.Combine(tempDir,"i18n-usage-cache.json");
        var rows=new[]{
            JsonSerializer.Serialize(new{type="session_meta",payload=new{id="c1",cwd=@"C:\Projects\Demo"}}),
            JsonSerializer.Serialize(new{type="event_msg",timestamp=now,payload=new{type="task_started",turn_id="t1"}}),
            JsonSerializer.Serialize(new{type="response_item",payload=new{role="user",content=new[]{new{type="input_text",text="Check token=secret999"}},internal_chat_message_metadata_passthrough=new{turn_id="t1"}}}),
            JsonSerializer.Serialize(new{type="response_item",payload=new{role="user",content=new[]{new{type="input_text",text="Second note"}},internal_chat_message_metadata_passthrough=new{turn_id="t1"}}}),
            JsonSerializer.Serialize(new{type="event_msg",payload=new{type="token_count",info=new{total_token_usage=new{input_tokens=100,output_tokens=50},last_token_usage=new{input_tokens=100,output_tokens=50}}}}),
            JsonSerializer.Serialize(new{type="event_msg",timestamp=now,payload=new{type="task_complete",turn_id="t1"}}),
            JsonSerializer.Serialize(new{type="event_msg",timestamp=now.AddMinutes(1),payload=new{type="task_started",turn_id="t2"}}),
            JsonSerializer.Serialize(new{type="response_item",payload=new{role="user",content=new[]{new{type="input_text",text="You are working inside Orca, a multi-agent IDE. No request heading here."}},internal_chat_message_metadata_passthrough=new{turn_id="t2"}}}),
            JsonSerializer.Serialize(new{type="event_msg",payload=new{type="token_count",info=new{total_token_usage=new{input_tokens=200,output_tokens=80},last_token_usage=new{input_tokens=100,output_tokens=30}}}}),
            JsonSerializer.Serialize(new{type="event_msg",timestamp=now.AddMinutes(1),payload=new{type="task_complete",turn_id="t2"}})
        };
        File.WriteAllText(logFile,string.Join("\n",rows)+"\n");
        I18n.Current=AppLanguage.ZhHans;
        var built=new UsageIndex(home,cacheFile).Scan();
        check(built.Tasks.Count==2&&built.Tasks.Single(t=>t.Id=="t1").Instruction!.Text.Contains("[已隐藏]")&&built.Tasks.Single(t=>t.Id=="t1").Instruction!.Text.Contains("\n补充："),"zh-Hans usage cache stores canonical markers");

        I18n.Current=AppLanguage.En;
        var reloaded=new UsageIndex(home,cacheFile).Scan();
        var t1=reloaded.Tasks.Single(t=>t.Id=="t1");
        var t2=reloaded.Tasks.Single(t=>t.Id=="t2");
        check(reloaded.BytesRead==0&&reloaded.Tasks.Count==2,"zh-Hans cache loads in en with 0 bytes re-read");
        check(t1.Instruction!.Text.Contains("[已隐藏]")&&t1.Instruction.DisplayText.Contains("[redacted]")&&t1.Instruction.DisplayText.Contains("\nFollow-up: "),"en translates stored markers on display without mutating stored text");
        check(t1.Title.Contains("[redacted]")&&!t1.Title.Contains("已隐藏")&&Instruction.ShowRedacted("Read [已隐藏]")=="Read [redacted]","en translates hidden marker in task and chat titles");
        check(new Instruction("PLEASE IMPLEMENT THIS PLAN:\nLogin page",false).Title.StartsWith("Implement ",StringComparison.Ordinal),"plan title prefix follows the language");
        check(t2.Title.StartsWith("Orca task · ",StringComparison.Ordinal),"en translates Orca unknown task title on display");
    }

    static void CheckWin32Limits(Action<bool,string> check) {
        var now=DateTimeOffset.Now;
        var claudeSnap=new Snapshot([new("claude:session","Claude","Claude",100,300,now.AddHours(2)),new("claude:week:all models","all models","all models",100,10080,now.AddDays(4))],now,false,null);
        var agySnap=new Snapshot([new("3p-5h","Claude and GPT models","Claude and GPT models",100,300,now.AddHours(2)),new("3p-weekly","Claude and GPT models","Claude and GPT models",100,10080,now.AddDays(4))],now,false,null);
        var codexSnap=new Snapshot([new("codex:primary","codex","Codex",100,300,now.AddHours(2)),new("codex:secondary","codex","Codex",100,10080,now.AddDays(4))],now,false,null);
        foreach(var lang in new[]{AppLanguage.ZhHans,AppLanguage.ZhHant,AppLanguage.En}) {
            I18n.Current=lang;
            QuotaToolStatus[] tools=[
                new(QuotaToolId.Claude,"Claude",true,false,MeterState.Green,claudeSnap,MeterState.Green.Title(),""),
                new(QuotaToolId.Antigravity,"Antigravity",true,false,MeterState.Green,agySnap,MeterState.Green.Title(),""),
                new(QuotaToolId.Codex,"Codex",true,false,MeterState.Green,codexSnap,MeterState.Green.Title(),"")
            ];
            var tip=QuotaSummary.TrayTip(tools);
            var weekly=now.AddDays(4);
            Snapshot One(string id,string group,double left)=>new([new(id,group,group,left,10080,weekly)],now,false,null);
            QuotaToolStatus[] longest=[
                tools[0] with{Snapshot=One("claude:week:Sonnet only","Sonnet only",89)},
                tools[1] with{Snapshot=One("3p-weekly","Claude and GPT models",100)},
                tools[2] with{Snapshot=One("codex:secondary","codex",100)}
            ];
            var longTip=QuotaSummary.TrayTip(longest);
            check(longTip.Length<=127&&longTip.Split('\n').Length==4,$"weekly limits of one model fit the tray tip in {lang} (actual {longTip.Length}: {longTip.Replace("\n"," | ")})");
            check(tip.Length<=127,$"3-tool tray tip <=127 chars in {lang} (actual {tip.Length}: {tip.Replace("\n"," | ")})");
            // Check worst-case notification title (<=63) & body (<=255) lengths using i18n keys.
            var group=AntigravityGroups.TrayDisplayName("Claude and GPT models")+" ";
            var period=new QuotaWindow("w","Claude and GPT models","Claude and GPT models",20,10080,now.AddDays(2)).Period;
            var lowTitle=I18n.F("notice.lowTitle",("tool","Antigravity"),("group",group),("period",period),("percent","20"));
            var recTitle=I18n.F("notice.recoveredTitle",("tool","Antigravity"),("group",group),("period",period));
            var multiTitle=I18n.Plural("notice.multiTitle",3,("n",3));
            var runsOut=I18n.Plural("forecast.minutes",45,("n","45"));
            var paceBody=I18n.F("notice.bodyWithReset",("body",I18n.F("notice.paceBody",("runsOut",runsOut))),("reset",I18n.FormatResetAt(now.AddDays(2),now,sentence:true)));
            var multiBody=string.Join("\n",[lowTitle,recTitle,lowTitle]);
            check(lowTitle.Length<=63&&recTitle.Length<=63&&multiTitle.Length<=63,$"notice title <=63 chars in {lang} (max {Math.Max(lowTitle.Length,Math.Max(recTitle.Length,multiTitle.Length))})");
            check(paceBody.Length<=255&&multiBody.Length<=255,$"notice body <=255 chars in {lang} (max {Math.Max(paceBody.Length,multiBody.Length)})");
        }
    }

    static void CheckSourceFiles(Action<bool,string> check) {
        var repo=FindRepoRoot();
        if(repo is null){check(false,"locate repo root for source scan");return;}
        var hans=I18n.Table(AppLanguage.ZhHans);
        var files=Directory.EnumerateFiles(Path.Combine(repo,"Windows","LooppixMeter.Core"),"*.cs")
            .Concat(Directory.EnumerateFiles(Path.Combine(repo,"Windows","LooppixMeter.Desktop"),"*.cs"))
            .ToArray();
        var missingKeys=new List<string>();
        var unexpectedHan=new List<string>();
        foreach(var file in files) {
            var name=Path.GetFileName(file);
            var text=File.ReadAllText(file);
            var code=StripComments(text);
            // 1. Verify all literal I18n.T / F / Plural keys exist in dictionary.
            foreach(Match m in KeyCallRe.Matches(code)) {
                var kind=m.Groups[1].Value;
                var key=m.Groups[2].Value;
                if(kind=="Plural") {
                    if(!hans.ContainsKey(key+".one")||!hans.ContainsKey(key+".other"))
                        missingKeys.Add($"{name}:{key}(.one/.other)");
                }else if(!hans.ContainsKey(key)) {
                    missingKeys.Add($"{name}:{key}");
                }
            }
            // 2. Scan string literals for Chinese characters outside documented allowlist.
            var allowed=SourceAllowlist.TryGetValue(name,out var entries)
                ?entries.Select(e=>e.Literal).ToHashSet(StringComparer.Ordinal)
                :new HashSet<string>(StringComparer.Ordinal);
            foreach(var literal in ExtractStringLiterals(code)) {
                if(!HanRe.IsMatch(literal))continue;
                if(!allowed.Contains(literal))unexpectedHan.Add($"{name}: \"{literal}\"");
            }
        }
        check(missingKeys.Count==0,"all I18n keys referenced in Core/Desktop exist"+(missingKeys.Count>0?" ("+string.Join(", ",missingKeys.Take(10))+")":""));
        check(unexpectedHan.Count==0,"Core/Desktop free of unallowlisted Chinese literals"+(unexpectedHan.Count>0?" ("+string.Join(", ",unexpectedHan.Take(10))+")":""));
    }

    static string StripComments(string code) {
        var sb=new System.Text.StringBuilder(code.Length);
        var i=0;
        while(i<code.Length) {
            if(code[i]=='/'&&i+1<code.Length&&code[i+1]=='/') {
                while(i<code.Length&&code[i]!='\n')i++;
                continue;
            }
            if(code[i]=='/'&&i+1<code.Length&&code[i+1]=='*') {
                i+=2;
                while(i+1<code.Length&&!(code[i]=='*'&&code[i+1]=='/'))i++;
                i=Math.Min(code.Length,i+2);
                continue;
            }
            if(code[i]=='"'||(code[i]=='@'&&i+1<code.Length&&code[i+1]=='"')||(code[i]=='$'&&i+1<code.Length&&(code[i+1]=='"'||(code[i+1]=='@'&&i+2<code.Length&&code[i+2]=='"')))||(code[i]=='@'&&i+1<code.Length&&code[i+1]=='$'&&i+2<code.Length&&code[i+2]=='"')) {
                var verbatim=code[i]=='@'||(i+1<code.Length&&code[i+1]=='@');
                while(i<code.Length&&code[i]!='"')sb.Append(code[i++]);
                if(i<code.Length)sb.Append(code[i++]);
                while(i<code.Length) {
                    if(verbatim) {
                        if(code[i]=='"'&&i+1<code.Length&&code[i+1]=='"'){sb.Append("\"\"");i+=2;continue;}
                        sb.Append(code[i]);
                        if(code[i++]=='"')break;
                    }else {
                        if(code[i]=='\\'&&i+1<code.Length){sb.Append(code[i]);sb.Append(code[i+1]);i+=2;continue;}
                        sb.Append(code[i]);
                        if(code[i++]=='"')break;
                    }
                }
                continue;
            }
            sb.Append(code[i++]);
        }
        return sb.ToString();
    }

    static IEnumerable<string> ExtractStringLiterals(string code) {
        var i=0;
        while(i<code.Length) {
            var verbatim=false;
            var interpolated=false;
            if(code[i]=='@'&&i+1<code.Length&&code[i+1]=='"'){verbatim=true;i+=2;}
            else if(code[i]=='$'&&i+1<code.Length&&code[i+1]=='"'){interpolated=true;i+=2;}
            else if((code[i]=='$'&&i+2<code.Length&&code[i+1]=='@'&&code[i+2]=='"')||(code[i]=='@'&&i+2<code.Length&&code[i+1]=='$'&&code[i+2]=='"')){verbatim=true;interpolated=true;i+=3;}
            else if(code[i]=='"'){i++;}
            else if(code[i]=='\'') {
                // Skip char literal
                i++;
                if(i<code.Length&&code[i]=='\\')i+=2;else i++;
                if(i<code.Length&&code[i]=='\'')i++;
                continue;
            }else{i++;continue;}
            var sb=new System.Text.StringBuilder();
            while(i<code.Length) {
                if(verbatim) {
                    if(code[i]=='"'&&i+1<code.Length&&code[i+1]=='"'){sb.Append('"');i+=2;continue;}
                    if(code[i]=='"'){i++;break;}
                    sb.Append(code[i++]);
                }else {
                    if(code[i]=='\\'&&i+1<code.Length) {
                        var esc=code[i+1];
                        sb.Append(esc switch{'n'=>'\n','r'=>'\r','t'=>'\t','\\'=>'\\','"'=>'"',_=>esc});
                        i+=2;
                        continue;
                    }
                    if(code[i]=='"'){i++;break;}
                    sb.Append(code[i++]);
                }
            }
            var raw=sb.ToString();
            if(interpolated) {
                // Only inspect literal text outside {...} expressions
                var plain=Regex.Replace(raw,@"\{[^}]*\}","");
                yield return plain;
            }else {
                yield return raw;
            }
        }
    }

    static string? FindRepoRoot() {
        for(var dir=new DirectoryInfo(AppContext.BaseDirectory);dir is not null;dir=dir.Parent)
            if(Directory.Exists(Path.Combine(dir.FullName,"Assets","i18n"))&&Directory.Exists(Path.Combine(dir.FullName,"Windows","LooppixMeter.Core")))
                return dir.FullName;
        var cwd=Directory.GetCurrentDirectory();
        return Directory.Exists(Path.Combine(cwd,"Assets","i18n"))?cwd:null;
    }
}
