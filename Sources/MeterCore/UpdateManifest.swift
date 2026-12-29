import CryptoKit
import Foundation

public struct UpdateRelease: Equatable, Sendable {
    public let version: String
    public let build: Int
    public let publishedAt: Date
    public let notes: String
    public let releasePageURL: URL
}

enum UpdateError: Error, Equatable, Sendable {
    case format, key, signature, oversized, url, redirects, missing, server, timeout, connection
    var rawValue: String {
        switch self {
        case .format: return I18n.t("update.err.manifestFormat")
        case .key: return I18n.t("update.err.unknownKey")
        case .signature: return I18n.t("update.err.badSignature")
        case .oversized: return I18n.t("update.err.manifestTooLarge")
        case .url: return I18n.t("update.err.urlNotAllowed")
        case .redirects: return I18n.t("update.err.tooManyRedirects")
        case .missing: return I18n.t("update.err.notFound")
        case .server: return I18n.t("mac.update.server")
        case .timeout: return I18n.t("update.err.timeout")
        case .connection: return I18n.t("update.err.network")
        }
    }
}

enum UpdateManifest {
    static let maxBytes = 64 * 1024
    static let keys = [
        "primary": "MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAENUoN+KjXHuaeegV/VFoV+eLOGJJJvDxbOdzEofqwSD4YWd35gs069R36kGtsKhOH29/157XAfMdMPOzr8HhhJA==",
        "backup": "MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEYsuQ+rvdtIlxM+xj1agKeSCgswyXTotSnWZ4L78ULEPbQ9lSRlPKZonj1zkKCOa8IeU7P0G16FiNIzmeeYXfWg=="
    ]
    static let page = "https://github.com/simpleson-bot/looppix-meter/releases/tag/"

    static func verify(_ data: Data, keys: [String: String] = UpdateManifest.keys) throws -> UpdateRelease {
        guard data.count <= maxBytes else { throw UpdateError.oversized }
        var outer = UpdateObject(data)
        let fields = try outer.read(strings: ["keyId", "payload", "signature"])
        guard let encoded = keys[fields["keyId"]!], let der = Data(base64Encoded: encoded),
              let key = try? P256.Signing.PublicKey(derRepresentation: der) else { throw UpdateError.key }
        guard let payload = Data(base64Encoded: fields["payload"]!),
              let raw = Data(base64Encoded: fields["signature"]!), raw.count == 64,
              let signature = try? P256.Signing.ECDSASignature(rawRepresentation: raw),
              key.isValidSignature(signature, for: payload) else { throw UpdateError.signature }

        var inner = UpdateObject(payload)
        let item = try inner.read(strings: ["platform", "channel", "version", "publishedAt", "notes", "releasePageUrl"],
                                  integers: ["schemaVersion", "build"])
        let notes = item["notes"]!
        guard item["schemaVersion"] == "1", item["platform"] == "mac", item["channel"] == "beta",
              validVersion(item["version"]!), let build = Int32(item["build"]!), build > 0,
              let date = publicationDate(item["publishedAt"]!),
              !notes.unicodeScalars.allSatisfy({ $0.properties.isWhitespace }),
              !notes.unicodeScalars.contains(where: {
                  $0.properties.generalCategory == .control && ![9, 10, 13].contains($0.value)
              }) else { throw UpdateError.format }

        // Validate the signed string before URL parsing can normalize path components.
        let address = item["releasePageUrl"]!
        let tag = address.dropFirst(page.count)
        guard address.hasPrefix(page), !tag.isEmpty, tag != ".", !tag.contains(".."),
              tag.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) ||
                  (97...122).contains($0) || [45, 46, 95, 126].contains($0) }),
              let url = URL(string: address), url.absoluteString == address else { throw UpdateError.url }
        return UpdateRelease(version: item["version"]!, build: Int(build), publishedAt: date,
                             notes: notes, releasePageURL: url)
    }

    static func validVersion(_ version: String) -> Bool {
        let parts = version.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 3 && parts.allSatisfy { part in
            part.utf8.allSatisfy { (48...57).contains($0) } && Int32(part) != nil
        }
    }

    private static func publicationDate(_ text: String) -> Date? {
        // DateTimeOffset "O" can include seven fractional digits. Keep the fraction separate.
        let pattern = #"\A[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(\.[0-9]{1,7})?(Z|[+-][0-9]{2}:[0-9]{2})\z"#
        guard text.range(of: pattern, options: .regularExpression) != nil else { return nil }
        let zone = text.hasSuffix("Z") ? "Z" : String(text.suffix(6))
        if zone != "Z" {
            guard let hour = Int(zone.dropFirst().prefix(2)), let minute = Int(zone.suffix(2)),
                  minute < 60, hour * 60 + minute <= 840 else { return nil }
        }
        let fraction = text.dropFirst(19).dropLast(zone.count)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ssXXXXX"
        formatter.isLenient = false
        guard let date = formatter.date(from: String(text.prefix(19)) + zone) else { return nil }
        let result = date.addingTimeInterval(Double("0" + String(fraction)) ?? 0)
        return result.timeIntervalSince1970 > -62135596800 ? result : nil
    }
}

// Both schemas are flat. JSONDecoder alone coalesces duplicate keys and can decode
// 1.0 as an integer. Scan the delimiters, but leave JSON string escapes to Foundation.
private struct UpdateObject {
    private let bytes: [UInt8]
    private var index = 0

    init(_ data: Data) { bytes = Array(data) }

    mutating func read(strings: Set<String>, integers: Set<String> = []) throws -> [String: String] {
        var fields = [String: String]()
        guard take(123) else { throw UpdateError.format } // {
        repeat {
            let name = try string()
            guard fields[name] == nil, take(58) else { throw UpdateError.format } // :
            if strings.contains(name) {
                fields[name] = try string()
            } else if integers.contains(name) {
                whitespace()
                let start = index
                while index < bytes.count && (48...57).contains(bytes[index]) { index += 1 }
                guard index > start, index == start + 1 || bytes[start] != 48 else { throw UpdateError.format }
                fields[name] = String(decoding: bytes[start..<index], as: UTF8.self)
            } else {
                throw UpdateError.format
            }
        } while take(44) // ,
        guard take(125), fields.count == strings.count + integers.count else { throw UpdateError.format } // }
        whitespace()
        guard index == bytes.count else { throw UpdateError.format }
        return fields
    }

    private mutating func whitespace() {
        while index < bytes.count && [9, 10, 13, 32].contains(bytes[index]) { index += 1 }
    }

    private mutating func take(_ byte: UInt8) -> Bool {
        whitespace()
        guard index < bytes.count, bytes[index] == byte else { return false }
        index += 1
        return true
    }

    private mutating func string() throws -> String {
        guard take(34) else { throw UpdateError.format }
        let start = index - 1
        while index < bytes.count {
            let byte = bytes[index]
            index += 1
            if byte == 92 { index += 1 }
            if byte == 34 {
                guard let value = try? JSONDecoder().decode(String.self, from: Data(bytes[start..<index])) else {
                    throw UpdateError.format
                }
                return value
            }
        }
        throw UpdateError.format
    }
}
