using System.Globalization;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.Json;
namespace LooppixMeter.Core;

public enum AppLanguage { ZhHans, ZhHant, En }

public static class I18n {
    static readonly Dictionary<AppLanguage,IReadOnlyDictionary<string,string>> Tables=new() {
        [AppLanguage.ZhHans]=Load("i18n/zh-Hans.json"),
        [AppLanguage.ZhHant]=Load("i18n/zh-Hant.json"),
        [AppLanguage.En]=Load("i18n/en.json")
    };
    static AppLanguage current=AppLanguage.ZhHans;
    static Func<string>? systemTag;

    public static AppLanguage Current {get=>current;set=>current=value;}
    internal static Func<string>? SystemTagProvider {get=>systemTag;set=>systemTag=value;}

    static IReadOnlyDictionary<string,string> Load(string resource) {
        using var stream=typeof(I18n).Assembly.GetManifestResourceStream(resource)
            ??throw new InvalidOperationException("Missing i18n resource "+resource);
        var dict=JsonSerializer.Deserialize<Dictionary<string,string>>(stream)
            ??throw new InvalidOperationException("Invalid i18n resource "+resource);
        return dict.AsReadOnly();
    }

    public static IReadOnlyDictionary<string,string> Table(AppLanguage language)=>Tables[language];

    public static string Code(this AppLanguage language)=>language switch {
        AppLanguage.ZhHant=>"zh-Hant",
        AppLanguage.En=>"en",
        _=>"zh-Hans"
    };

    public static AppLanguage? ParseExplicit(string? value)=>value?.Trim() switch {
        "zh-Hans"=>AppLanguage.ZhHans,
        "zh-Hant"=>AppLanguage.ZhHant,
        "en"=>AppLanguage.En,
        _=>null
    };

    // BCP-47 mapping: inspect script (Hans/Hant) before region (TW/HK/MO); other zh -> zh-Hans; everything else -> en.
    public static AppLanguage FromTag(string? tag) {
        if(string.IsNullOrWhiteSpace(tag))return AppLanguage.En;
        var parts=tag.Trim().Replace('_','-').ToLowerInvariant().Split('-',StringSplitOptions.RemoveEmptyEntries);
        if(parts.Length==0||parts[0]!="zh")return AppLanguage.En;
        foreach(var p in parts.Skip(1)) {
            if(p=="hans")return AppLanguage.ZhHans;
            if(p=="hant")return AppLanguage.ZhHant;
        }
        foreach(var p in parts.Skip(1))
            if(p is "tw" or "hk" or "mo")return AppLanguage.ZhHant;
        return AppLanguage.ZhHans;
    }

    public static AppLanguage Resolve(string? preference,string? osTag=null) {
        if(ParseExplicit(preference) is {} chosen)return chosen;
        return FromTag(osTag??GetSystemTag());
    }

    public static void ApplyPreference(string? preference)=>current=Resolve(preference);

    public static string GetSystemTag() {
        if(systemTag is not null)return systemTag();
        if(OperatingSystem.IsWindows()&&TryGetWindowsPreferredLanguage() is {} preferred)return preferred;
        return CultureInfo.CurrentUICulture.Name;
    }

    static string? TryGetWindowsPreferredLanguage() {
        try {
            const uint muiLanguageName=0x8;
            uint count=0,length=0;
            if(!GetUserPreferredUILanguages(muiLanguageName,out count,null,ref length)||length==0)return null;
            var buffer=new char[length];
            if(!GetUserPreferredUILanguages(muiLanguageName,out count,buffer,ref length)||count==0)return null;
            var end=Array.IndexOf(buffer,'\0');
            return end>0?new string(buffer,0,end):null;
        }catch{return null;}
    }

    [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true)]
    static extern bool GetUserPreferredUILanguages(uint dwFlags,out uint pulNumLanguages,char[]? pwszLanguagesBuffer,ref uint pcchLanguagesBuffer);

    // Fallback: current -> zh-Hans -> key. Never throws.
    public static string T(string key)=>T(key,current);
    public static string T(string key,AppLanguage language) {
        if(Tables.TryGetValue(language,out var table)&&table.TryGetValue(key,out var text)&&!string.IsNullOrEmpty(text))
            return text;
        if(language!=AppLanguage.ZhHans&&Tables[AppLanguage.ZhHans].TryGetValue(key,out var fallback)&&!string.IsNullOrEmpty(fallback))
            return fallback;
        return key;
    }

    public static string F(string key,params (string Name,object? Value)[] args)=>Format(T(key),args);
    public static string F(AppLanguage language,string key,params (string Name,object? Value)[] args)=>Format(T(key,language),args);

    public static string Plural(string keyBase,long count,params (string Name,object? Value)[] args) {
        var suffix=current==AppLanguage.En&&count==1?".one":".other";
        return Format(T(keyBase+suffix),args);
    }

    public static string Plural(string keyBase,double count,params (string Name,object? Value)[] args) {
        var suffix=current==AppLanguage.En&&count==1d?".one":".other";
        return Format(T(keyBase+suffix),args);
    }

    // Single-pass named placeholder substitution so replacement values containing {x} are never expanded again.
    internal static string Format(string template,params (string Name,object? Value)[] args) {
        if(args.Length==0||!template.Contains('{'))return template;
        var sb=new StringBuilder(template.Length+16);
        for(var i=0;i<template.Length;i++) {
            if(template[i]=='{') {
                var end=template.IndexOf('}',i+1);
                if(end>i+1) {
                    var name=template.AsSpan(i+1,end-i-1);
                    var matched=false;
                    foreach(var (argName,val) in args) {
                        if(!name.Equals(argName,StringComparison.Ordinal))continue;
                        sb.Append(val is IFormattable fmt?fmt.ToString(null,CultureInfo.InvariantCulture):val?.ToString());
                        matched=true;
                        break;
                    }
                    if(matched){i=end;continue;}
                }
            }
            sb.Append(template[i]);
        }
        return sb.ToString();
    }

    public static string ClaudeSetupUrl()=>current switch {
        AppLanguage.En=>"https://code.claude.com/docs/en/setup",
        AppLanguage.ZhHant=>"https://code.claude.com/docs/zh-TW/setup",
        _=>"https://code.claude.com/docs/zh-CN/setup"
    };

    // Fixed-culture date/time formatting (never varies with OS regional format).
    static string MonthToken(int month)=>current==AppLanguage.En
        ?new DateOnly(2026,month,1).ToDateTime(TimeOnly.MinValue).ToString("MMM",CultureInfo.InvariantCulture)
        :month.ToString(CultureInfo.InvariantCulture);

    public static string FormatMonthDayTime(DateTimeOffset at) {
        var local=at.ToLocalTime();
        return F("time.monthDayTime",("month",MonthToken(local.Month)),("day",local.Day),("time",local.ToString("HH:mm",CultureInfo.InvariantCulture)));
    }

    public static string FormatRelativeDateTime(DateTimeOffset at,DateTime today) {
        var local=at.ToLocalTime();
        var days=(today.Date-local.Date).Days;
        var hhmm=local.ToString("HH:mm",CultureInfo.InvariantCulture);
        if(days==0)return F("time.todayAt",("time",hhmm));
        if(days==1)return F("time.yesterdayAt",("time",hhmm));
        return FormatMonthDayTime(at);
    }

    public static string FormatResetAt(DateTimeOffset resetAt,DateTimeOffset now,bool sentence=false) {
        var local=resetAt.ToLocalTime();
        var sameDay=local.Date==now.LocalDateTime.Date;
        var hhmm=local.ToString("HH:mm",CultureInfo.InvariantCulture);
        if(sameDay)return F(sentence?"quota.reset.todaySentence":"quota.reset.today",("time",hhmm));
        var when=FormatMonthDayTime(resetAt);
        return F(sentence?"quota.reset.dateSentence":"quota.reset.date",("time",when));
    }

    public static string FormatDayHeading(DateOnly day,DateOnly today) {
        var prefix=day==today?T("time.todayPrefix"):day==today.AddDays(-1)?T("time.yesterdayPrefix"):"";
        var weekday=T($"weekday.short.{(int)day.DayOfWeek}");
        var month=MonthToken(day.Month);
        return day.Year==today.Year
            ?F("time.dayHeadingSameYear",("prefix",prefix),("month",month),("day",day.Day),("weekday",weekday))
            :F("time.dayHeadingDiffYear",("prefix",prefix),("year",day.Year),("month",month),("day",day.Day),("weekday",weekday));
    }

    public static string FormatWeeklyRange(DateOnly start,DateOnly end) {
        var sm=MonthToken(start.Month);
        var em=MonthToken(end.Month);
        if(start.Year!=end.Year)
            return F("weekly.range.diffYear",("startYear",start.Year),("startMonth",sm),("startDay",start.Day),("endYear",end.Year),("endMonth",em),("endDay",end.Day));
        if(start.Month!=end.Month)
            return F("weekly.range.diffMonth",("startMonth",sm),("startDay",start.Day),("endMonth",em),("endDay",end.Day));
        return F("weekly.range.sameMonth",("startMonth",sm),("startDay",start.Day),("endDay",end.Day));
    }

    public static string WeeklyWeekday(DayOfWeek day)=>T($"weekly.weekday.{(int)day}");
}

// Parses release notes segmented by standalone "--- 繁體中文 ---" / "--- English ---" lines.
// Simplified Chinese comes first; falls back to Simplified Chinese when the current language section is absent,
// or returns the whole string when no delimiter line is present.
public static class UpdateNotes {
    public const string ZhHantDelimiter="--- 繁體中文 ---";
    public const string EnDelimiter="--- English ---";

    public static string Extract(string? notes)=>Extract(notes,I18n.Current);
    public static string Extract(string? notes,AppLanguage language) {
        if(string.IsNullOrWhiteSpace(notes))return "";
        var normalized=notes.Replace("\r\n","\n").Replace('\r','\n');
        var lines=normalized.Split('\n');
        var sections=new Dictionary<AppLanguage,List<string>> {
            [AppLanguage.ZhHans]=[],
            [AppLanguage.ZhHant]=[],
            [AppLanguage.En]=[]
        };
        var active=AppLanguage.ZhHans;
        var hasDelimiter=false;
        foreach(var line in lines) {
            var trimmed=line.Trim();
            if(trimmed==ZhHantDelimiter){active=AppLanguage.ZhHant;hasDelimiter=true;continue;}
            if(trimmed==EnDelimiter){active=AppLanguage.En;hasDelimiter=true;continue;}
            sections[active].Add(line);
        }
        if(!hasDelimiter)return normalized.Trim();
        var picked=string.Join("\n",sections[language]).Trim();
        if(picked.Length>0)return picked;
        var fallback=string.Join("\n",sections[AppLanguage.ZhHans]).Trim();
        return fallback.Length>0?fallback:normalized.Trim();
    }
}
