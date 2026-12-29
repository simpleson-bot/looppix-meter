using System.Globalization;
using System.Net;
using System.Text;
using System.Text.Json.Serialization;
namespace LooppixMeter.Core;

// Public read-only snapshot for UI. Never contains the raw exit IP.
// Stores structured raw fields; display names and place strings are derived when rendered.
public sealed record PurityComparisonItem(
    string Id,
    string? CountryCode,
    string? City,
    string? RegionName,
    string? Provider,
    bool HasAutoName,
    string? CustomName,
    int AnsweredSites,
    int TotalSites,
    bool? Supported,
    long? MedianLatencyMs,
    int? Score,
    PurityGrade Grade,
    DateTimeOffset CheckedAt,
    string MaskedIp,
    bool IsCleanest) {
    public string? CountryName=>PurityText.CountryName(CountryCode);
    public string Country=>CountryName??I18n.T("common.unknown");
    public string? Place=>PurityText.Place(CountryCode,City,RegionName);
    public string? RegionText=>CountryName is not {} country?null:Place is {} place?$"{country} · {place}":country;
    public string Region=>RegionText??I18n.T("common.unknown");
    public string DefaultName=>(RegionText,Provider) switch {
        (not null,not null)=>$"{RegionText} · {Provider}",
        (not null,null)=>RegionText,
        (null,not null)=>Provider,
        _=>MaskedIp
    };
    public string DisplayName=>CustomName??DefaultName;
    public bool HasCustomName=>CustomName is not null;
}

// In-memory only comparison list (max 5 exits). Never persisted to disk and never serializes raw IPs.
public sealed class PurityComparison {
    public const int MaxEntries=5;
    public const int MaxCustomNameLength=16;

    sealed class Slot {
        public required string Id {get;init;}
        // Internal-only canonical main exit key for deduplication; never exposed or serialized.
        public required string ExitKey {get;init;}
        public string? CountryCode {get;set;}
        public string? City {get;set;}
        public string? RegionName {get;set;}
        public string? Provider {get;set;}
        public bool HasAutoName {get;set;}
        public string? CustomName {get;set;}
        public int AnsweredSites {get;set;}
        public int TotalSites {get;set;}
        public bool? Supported {get;set;}
        public long? MedianLatencyMs {get;set;}
        public int? Score {get;set;}
        public PurityGrade Grade {get;set;}
        public DateTimeOffset CheckedAt {get;set;}
        public required string MaskedIp {get;set;}
        public long Sequence {get;set;}
    }

    readonly object gate=new();
    readonly List<Slot> slots=[];
    IReadOnlyList<PurityComparisonItem> snapshot=[];
    long epoch,sequence,nextId;

    // Monotonic epoch incremented by Clear(), used to reject stale callbacks started before Clear().
    [JsonIgnore] public long Epoch {get{lock(gate)return epoch;}}
    public IReadOnlyList<PurityComparisonItem> Items {get{lock(gate)return snapshot;}}
    public event Action? Changed;

    public bool Record(PurityResult? result)=>Record(result,Epoch);

    // Records only a completed result with a main exit whose check started at the current epoch.
    public bool Record(PurityResult? result,long expectedEpoch) {
        if(result is null||result.ExitCount<=0||string.IsNullOrWhiteSpace(result.Ip))return false;
        var exitKey=CanonicalExitKey(result.Ip);
        if(exitKey is null)return false;

        var info=ExtractInfo(result);
        lock(gate) {
            if(expectedEpoch!=epoch)return false;
            var existing=slots.FirstOrDefault(s=>string.Equals(s.ExitKey,exitKey,StringComparison.Ordinal));
            var seq=++sequence;
            if(existing is not null) {
                existing.CountryCode=info.CountryCode;
                existing.City=info.City;
                existing.RegionName=info.RegionName;
                existing.Provider=info.Provider;
                existing.HasAutoName=info.HasAutoName;
                existing.AnsweredSites=info.AnsweredSites;
                existing.TotalSites=info.TotalSites;
                existing.Supported=info.Supported;
                existing.MedianLatencyMs=info.MedianLatencyMs;
                existing.Score=info.Score;
                existing.Grade=info.Grade;
                existing.CheckedAt=info.CheckedAt;
                existing.MaskedIp=info.MaskedIp;
                existing.Sequence=seq;
            }else {
                if(slots.Count>=MaxEntries) {
                    var oldest=slots.MinBy(s=>s.Sequence)!;
                    slots.Remove(oldest);
                }
                slots.Add(new Slot {
                    Id=$"cmp-{++nextId}",
                    ExitKey=exitKey,
                    CountryCode=info.CountryCode,
                    City=info.City,
                    RegionName=info.RegionName,
                    Provider=info.Provider,
                    HasAutoName=info.HasAutoName,
                    CustomName=null,
                    AnsweredSites=info.AnsweredSites,
                    TotalSites=info.TotalSites,
                    Supported=info.Supported,
                    MedianLatencyMs=info.MedianLatencyMs,
                    Score=info.Score,
                    Grade=info.Grade,
                    CheckedAt=info.CheckedAt,
                    MaskedIp=info.MaskedIp,
                    Sequence=seq
                });
            }
            RebuildLocked();
        }
        Changed?.Invoke();
        return true;
    }

    public bool Rename(string id,string? name) {
        if(string.IsNullOrEmpty(id))return false;
        var cleaned=CleanCustomName(name);
        lock(gate) {
            var slot=slots.FirstOrDefault(s=>string.Equals(s.Id,id,StringComparison.Ordinal));
            if(slot is null||string.Equals(slot.CustomName,cleaned,StringComparison.Ordinal))return false;
            slot.CustomName=cleaned;
            RebuildLocked();
        }
        Changed?.Invoke();
        return true;
    }

    public bool Remove(string id) {
        if(string.IsNullOrEmpty(id))return false;
        lock(gate) {
            var slot=slots.FirstOrDefault(s=>string.Equals(s.Id,id,StringComparison.Ordinal));
            if(slot is null)return false;
            slots.Remove(slot);
            RebuildLocked();
        }
        Changed?.Invoke();
        return true;
    }

    public void Clear() {
        bool hadItems;
        lock(gate) {
            epoch++;
            hadItems=slots.Count>0;
            if(hadItems) {
                slots.Clear();
                snapshot=[];
            }
        }
        if(hadItems)Changed?.Invoke();
    }

    // Cleans user-entered custom names: removes control and direction-changing characters,
    // limits to 16 user-perceived characters (Unicode grapheme clusters), returns null when empty.
    public static string? CleanCustomName(string? raw) {
        if(string.IsNullOrWhiteSpace(raw))return null;
        var sb=new StringBuilder();
        var pendingSpace=false;
        foreach(var rune in raw.EnumerateRunes()) {
            var cat=Rune.GetUnicodeCategory(rune);
            if(cat is UnicodeCategory.Control or UnicodeCategory.LineSeparator or UnicodeCategory.ParagraphSeparator or UnicodeCategory.SpaceSeparator) {
                pendingSpace=true;
                continue;
            }
            if(cat is UnicodeCategory.PrivateUse or UnicodeCategory.Surrogate or UnicodeCategory.OtherNotAssigned||rune==Rune.ReplacementChar||IsUnsafeFormat(rune))continue;
            if(pendingSpace&&sb.Length>0)sb.Append(' ');
            pendingSpace=false;
            sb.Append(rune.ToString());
        }
        if(sb.Length==0)return null;
        var cleaned=sb.ToString();
        var limited=new StringBuilder();
        var elements=StringInfo.GetTextElementEnumerator(cleaned);
        var count=0;
        while(elements.MoveNext()&&count<MaxCustomNameLength) {
            limited.Append(elements.GetTextElement());
            count++;
        }
        var finalName=limited.ToString().Trim();
        return finalName.Length==0?null:finalName;
    }

    static bool IsUnsafeFormat(Rune rune) {
        var v=rune.Value;
        // Strip bidi controls and BOM while preserving U+200D (ZWJ) and variation selectors used in emoji clusters.
        return v is 0x061C or 0x200E or 0x200F or 0xFEFF or (>=0x202A and <=0x202E) or (>=0x2066 and <=0x2069);
    }

    public static long? MedianLatency(IReadOnlyList<PuritySite> sites) {
        var values=sites.Where(s=>s.SameExit is not null&&s.LatencyMs is >=0).Select(s=>s.LatencyMs!.Value).Order().ToArray();
        if(values.Length==0)return null;
        var mid=values.Length/2;
        if((values.Length&1)==1)return values[mid];
        var low=values[mid-1];
        var high=values[mid];
        return low+(high-low+1)/2;
    }

    void RebuildLocked() {
        if(slots.Count==0){snapshot=[];return;}

        string? cleanestId=null;
        if(slots.Count(s=>s.Score is not null)>=2) {
            var winner=slots
                .Where(s=>s.Score is not null&&s.Supported!=false)
                .OrderByDescending(s=>s.Score!.Value)
                .ThenBy(s=>s.MedianLatencyMs??long.MaxValue)
                .ThenByDescending(s=>s.AnsweredSites)
                .ThenByDescending(s=>s.Supported==true)
                .ThenByDescending(s=>s.Sequence)
                .FirstOrDefault();
            cleanestId=winner?.Id;
        }

        var ordered=slots
            .OrderBy(s=>s.Score is not null?0:1)
            .ThenBy(Tier)
            .ThenByDescending(s=>s.Score??int.MinValue)
            .ThenBy(s=>s.MedianLatencyMs??long.MaxValue)
            .ThenByDescending(s=>s.AnsweredSites)
            .ThenByDescending(s=>s.CheckedAt)
            .ThenByDescending(s=>s.Sequence)
            .Select(s=>new PurityComparisonItem(
                Id:s.Id,
                CountryCode:s.CountryCode,
                City:s.City,
                RegionName:s.RegionName,
                Provider:s.Provider,
                HasAutoName:s.HasAutoName,
                CustomName:s.CustomName,
                AnsweredSites:s.AnsweredSites,
                TotalSites:s.TotalSites,
                Supported:s.Supported,
                MedianLatencyMs:s.MedianLatencyMs,
                Score:s.Score,
                Grade:s.Grade,
                CheckedAt:s.CheckedAt,
                MaskedIp:s.MaskedIp,
                IsCleanest:s.Id==cleanestId))
            .ToArray();
        snapshot=Array.AsReadOnly(ordered);
    }

    static int Tier(Slot s) {
        if(s.Supported==false)return 2;
        if(s.Supported==true&&s.TotalSites>0&&s.AnsweredSites>=s.TotalSites)return 0;
        return 1;
    }

    static string? CanonicalExitKey(string rawIp) {
        var trimmed=rawIp.Trim();
        if(trimmed.Length==0)return null;
        return IPAddress.TryParse(trimmed,out var addr)?addr.ToString():trimmed;
    }

    static (string? CountryCode,string? City,string? RegionName,string? Provider,bool HasAutoName,int AnsweredSites,int TotalSites,bool? Supported,long? MedianLatencyMs,int? Score,PurityGrade Grade,DateTimeOffset CheckedAt,string MaskedIp) ExtractInfo(PurityResult r) {
        // Reuse existing external text cleaning and country-consistency check; defer localized formatting to display time.
        var cleaned=r with {City=PlaceNames.Clean(r.City),Region=PlaceNames.Clean(r.Region)};
        var verified=PurityEvaluator.CheckPlace(cleaned,cleaned.CountryCode);
        var countryCode=PurityText.CountryName(verified.CountryCode) is not null?verified.CountryCode!.Trim().ToUpperInvariant():null;
        var city=countryCode is not null?verified.City:null;
        var regionName=countryCode is not null?verified.Region:null;
        var provider=PlaceNames.Clean(r.Provider);
        var hasAutoName=countryCode is not null||provider is not null;
        var totalSites=r.Sites.Count>0?r.Sites.Count:PurityClient.Targets.Count;
        var answered=r.Sites.Count(s=>s.Status!=PuritySiteStatus.Silent&&s.SameExit is not null);
        return (
            countryCode,
            city,
            regionName,
            provider,
            hasAutoName,
            answered,
            totalSites,
            r.Supported,
            MedianLatency(r.Sites),
            r.Score,
            r.Grade,
            r.CheckedAt,
            r.MaskedIp);
    }
}
