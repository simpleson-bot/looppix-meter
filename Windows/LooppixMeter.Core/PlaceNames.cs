using System.Globalization;
using System.Text;
using System.Text.Json;
namespace LooppixMeter.Core;

// Chinese names from Assets/place-names.json, looked up by country code and English name, never by name alone.
public static class PlaceNames {
    public const int MaxLength=80;
    static readonly Lazy<(Dictionary<string,string> Cities,Dictionary<string,string> Regions)> Names=new(()=>{
        using var stream=typeof(PlaceNames).Assembly.GetManifestResourceStream("place-names.json")!;
        using var doc=JsonDocument.Parse(stream);
        Dictionary<string,string> Read(string kind) {
            var names=new Dictionary<string,string>(StringComparer.OrdinalIgnoreCase);
            foreach(var country in doc.RootElement.GetProperty(kind).EnumerateObject())
                foreach(var name in country.Value.EnumerateObject())names.Add(country.Name+"/"+name.Name,name.Value.GetString()!);
            return names;
        }
        return (Read("cities"),Read("regions"));
    });
    public static string? City(string? country,string? name)=>name is null?null:Names.Value.Cities.GetValueOrDefault(country+"/"+name,name);
    public static string? Region(string? country,string? name)=>name is null?null:Names.Value.Regions.GetValueOrDefault(country+"/"+name,name);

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
