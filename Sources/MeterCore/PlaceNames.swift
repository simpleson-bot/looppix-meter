import Foundation

// Chinese names from Assets/place-names.json, looked up by country code and English name, never by name alone.
// Without the file every place simply keeps its English name.
public enum PlaceNames {
    public static let maxLength = 80

    struct Table: Sendable {
        var cities: [String: String] = [:]
        var regions: [String: String] = [:]
    }

    private static let table: Table = loadTable()

    // Inside the app this is Contents/Resources. For a plain program, such as the check runners, it is the folder of the program.
    public static var bundledURL: URL? {
        Bundle.main.url(forResource: "place-names", withExtension: "json")
    }

    public static var isLoaded: Bool { !table.cities.isEmpty && !table.regions.isEmpty }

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

    private static func loadTable() -> Table {
        if let url = bundledURL, let data = try? Data(contentsOf: url), let table = parse(data) { return table }
        #if DEBUG
        // `swift test` and `swift run` have no app bundle. Release builds never contain this path.
        let source = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Assets/place-names.json")
        if let data = try? Data(contentsOf: source), let table = parse(data) { return table }
        #endif
        return Table()
    }

    static func parse(_ data: Data) -> Table? {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let cities = root["cities"] as? [String: [String: String]],
              let regions = root["regions"] as? [String: [String: String]] else { return nil }
        return Table(cities: flatten(cities), regions: flatten(regions))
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
