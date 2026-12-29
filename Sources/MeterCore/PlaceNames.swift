import Foundation

// Both Chinese tables are keyed by country code and English name, never by name alone.
// Without the file every place simply keeps its English name.
public enum PlaceNames {
    public static let maxLength = 80

    struct Table: Sendable {
        var countries: [String: String] = [:]
        var cities: [String: String] = [:]
        var regions: [String: String] = [:]
    }

    private static let hans = loadTable("place-names.json")
    private static let hant = loadTable("place-names-zh-Hant.json")
    private static var table: Table {
        switch I18n.current {
        case .hans: return hans
        case .hant: return hant
        case .english: return Table()
        }
    }
    static func hkCountry(_ code: String) -> String? { hant.countries[code] }

    // Inside the app this is Contents/Resources. For a plain program, such as the check runners, it is the folder of the program.
    public static var bundledURL: URL? {
        Bundle.main.url(forResource: "place-names", withExtension: "json")
    }

    public static var isLoaded: Bool {
        !hans.cities.isEmpty && !hans.regions.isEmpty && !hant.countries.isEmpty
            && Set(hans.cities.keys) == Set(hant.cities.keys) && Set(hans.regions.keys) == Set(hant.regions.keys)
    }

    public static func city(_ country: String?, _ name: String?) -> String? {
        translated(name, country: country, in: table.cities)
    }

    public static func region(_ country: String?, _ name: String?) -> String? {
        translated(name, country: country, in: table.regions)
    }

    private static func translated(_ name: String?, country: String?, in names: [String: String]) -> String? {
        guard let name else { return nil }
        return names[key(country ?? "", name)] ?? name
    }

    private static func key(_ country: String, _ name: String) -> String {
        (country + "/" + name).lowercased()
    }

    private static func loadTable(_ file: String) -> Table {
        if let data = I18n.asset(file), let table = parse(data) { return table }
        return Table()
    }

    static func parse(_ data: Data) -> Table? {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let cities = root["cities"] as? [String: [String: String]],
              let regions = root["regions"] as? [String: [String: String]] else { return nil }
        return Table(countries: root["countries"] as? [String: String] ?? [:], cities: flatten(cities), regions: flatten(regions))
    }

    private static func flatten(_ countries: [String: [String: String]]) -> [String: String] {
        var names: [String: String] = [:]
        for (country, places) in countries {
            for (name, chinese) in places { names[key(country, name)] = chinese }
        }
        return names
    }

    // Text from outside: one short line without control, invisible or direction-changing characters.
    public static func clean(_ text: String?, limit: Int = maxLength) -> String? {
        guard let text else { return nil }
        var line = String.UnicodeScalarView()
        var count = 0
        var marks = 0
        var gap = false
        var hasLetter = false
        for scalar in text.unicodeScalars {
            let kind = scalar.properties.generalCategory
            if isGap(kind) { gap = true; continue }
            if isInvisible(kind) || scalar.value == 0xFFFD { continue }
            // Stacked accents would draw over the neighbouring rows.
            marks = kind == .nonspacingMark || kind == .enclosingMark ? marks + 1 : 0
            if marks > 2 { continue }
            let space = gap && count > 0
            if count + (space ? 1 : 0) >= limit - 1 {
                line.append("…")
                break
            }
            if space {
                line.append(" ")
                count += 1
            }
            gap = false
            line.append(scalar)
            count += 1
            if isLetter(kind) { hasLetter = true }
        }
        // Placeholders such as "-" are no name.
        return hasLetter ? String(line).precomposedStringWithCanonicalMapping : nil
    }

    private static func isGap(_ kind: Unicode.GeneralCategory) -> Bool {
        switch kind {
        case .control, .lineSeparator, .paragraphSeparator, .spaceSeparator: return true
        default: return false
        }
    }

    private static func isInvisible(_ kind: Unicode.GeneralCategory) -> Bool {
        switch kind {
        case .format, .privateUse, .surrogate, .unassigned: return true
        default: return false
        }
    }

    private static func isLetter(_ kind: Unicode.GeneralCategory) -> Bool {
        switch kind {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter: return true
        default: return false
        }
    }
}
