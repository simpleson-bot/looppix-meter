using System.Globalization;
using System.Text;
using System.Text.Json;
namespace LooppixMeter.Core;

// Place names from Assets/place-names.json (zh-Hans) and Assets/place-names-zh-Hant.json (zh-Hant HK),
// looked up by country code and English name, never by name alone. English uses the original English name directly.
public static class PlaceNames {
    public const int MaxLength=80;
    static readonly Lazy<(Dictionary<string,string> Cities,Dictionary<string,string> Regions)> HansNames=new(()=>Load("place-names.json"));
    static readonly Lazy<(Dictionary<string,string> Cities,Dictionary<string,string> Regions,Dictionary<string,string> Countries)> HantNames=new(()=>LoadHant("place-names-zh-Hant.json"));

    static (Dictionary<string,string> Cities,Dictionary<string,string> Regions) Load(string resource) {
        using var stream=typeof(PlaceNames).Assembly.GetManifestResourceStream(resource)!;
        using var doc=JsonDocument.Parse(stream);
        Dictionary<string,string> Read(string kind) {
            var names=new Dictionary<string,string>(StringComparer.OrdinalIgnoreCase);
            foreach(var country in doc.RootElement.GetProperty(kind).EnumerateObject())
                foreach(var name in country.Value.EnumerateObject())names.Add(country.Name+"/"+name.Name,name.Value.GetString()!);
            return names;
        }
        return (Read("cities"),Read("regions"));
    }

    static (Dictionary<string,string> Cities,Dictionary<string,string> Regions,Dictionary<string,string> Countries) LoadHant(string resource) {
        using var stream=typeof(PlaceNames).Assembly.GetManifestResourceStream(resource)!;
        using var doc=JsonDocument.Parse(stream);
        var basePair=Load(resource);
        var countries=new Dictionary<string,string>(StringComparer.OrdinalIgnoreCase);
        foreach(var entry in doc.RootElement.GetProperty("countries").EnumerateObject())
            countries.Add(entry.Name,entry.Value.GetString()!);
        return (basePair.Cities,basePair.Regions,countries);
    }

    public static string? CountryZhHant(string code)=>HantNames.Value.Countries.GetValueOrDefault(code);

    public static string? City(string? country,string? name) {
        if(name is null)return null;
        return I18n.Current switch {
            AppLanguage.En=>name,
            AppLanguage.ZhHant=>HantNames.Value.Cities.GetValueOrDefault(country+"/"+name,name),
            _=>HansNames.Value.Cities.GetValueOrDefault(country+"/"+name,name)
        };
    }

    public static string? Region(string? country,string? name) {
        if(name is null)return null;
        return I18n.Current switch {
            AppLanguage.En=>name,
            AppLanguage.ZhHant=>HantNames.Value.Regions.GetValueOrDefault(country+"/"+name,name),
            _=>HansNames.Value.Regions.GetValueOrDefault(country+"/"+name,name)
        };
    }

    // Text from outside: one short line without control, invisible or direction-changing characters.
    internal static string? Clean(JsonElement value) {
        try{return Clean(value.Str());}
        catch(InvalidOperationException){return null;} // half of a surrogate pair
    }
    public static string? Clean(string? text) {
        if(text is null)return null;
        var line=new StringBuilder();
        int count=0,marks=0;
        var gap=false;
        foreach(var rune in text.EnumerateRunes()) {
            var kind=Rune.GetUnicodeCategory(rune);
            if(kind is UnicodeCategory.Control or UnicodeCategory.LineSeparator or UnicodeCategory.ParagraphSeparator or UnicodeCategory.SpaceSeparator){gap=true;continue;}
            if(kind is UnicodeCategory.Format or UnicodeCategory.PrivateUse or UnicodeCategory.Surrogate or UnicodeCategory.OtherNotAssigned||rune==Rune.ReplacementChar)continue;
            // Stacked accents would draw over the neighbouring rows.
            marks=kind is UnicodeCategory.NonSpacingMark or UnicodeCategory.EnclosingMark?marks+1:0;
            if(marks>2)continue;
            var space=gap&&line.Length>0;
            if(count+(space?1:0)>=MaxLength-1){line.Append('…');break;}
            if(space){line.Append(' ');count++;}
            gap=false;
            line.Append(rune.ToString());count++;
        }
        // Placeholders such as "-" are no name.
        return line.ToString() is var name&&name.Any(char.IsLetter)?name.Normalize():null;
    }
}
