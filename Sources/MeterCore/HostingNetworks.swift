import CryptoKit
import Foundation

/// ipverse/as-metadata (CC0). Same delta-encoded resource as Windows. A bad list supplies no evidence.
public enum HostingNetworks {
    public static var bundledURL: URL? { Bundle.main.url(forResource: "hosting-asns", withExtension: "bin") }
    static let numbers: Set<UInt32> = {
        if let url = bundledURL { return (try? Data(contentsOf: url)).map(read) ?? [] }
        #if DEBUG
        let source = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Windows/Assets/hosting-asns.bin")
        if let data = try? Data(contentsOf: source) { return read(data) }
        #endif
        return []
    }()
    public static var count: Int { numbers.count }
    public static func contains(_ value: UInt32?) -> Bool { value.map { numbers.contains($0) } ?? false }

    static func read(_ data: Data) -> Set<UInt32> {
        let b = Array(data)
        guard b.count >= 44, b.starts(with: "LPXASN01".utf8),
              SHA256.hash(data: data.dropFirst(44)).elementsEqual(b[12..<44]) else { return [] }
        var count = 0
        for i in 0..<4 { count |= Int(b[i+8]) << (8*i) }
        guard count <= b.count - 44 else { return [] }
        var result = Set<UInt32>()
        var last: UInt64 = 0
        var at = 44
        for _ in 0..<count {
            var step: UInt64 = 0, shift = 0
            while true {
                guard at < b.count, shift <= 28 else { return [] }
                let byte = b[at]
                at += 1
                step |= UInt64(byte & 127) << shift
                if byte < 128 { break }
                shift += 7
            }
            last += step
            guard step != 0, last <= UInt64(UInt32.max) else { return [] }
            result.insert(UInt32(last))
        }
        return at == b.count ? result : []
    }
    static func parseASN(_ text: String?) -> UInt32? {
        guard let s = text?.trimmingCharacters(in: .whitespacesAndNewlines), s.prefix(2).lowercased() == "as" else { return nil }
        let digits = s.dropFirst(2)
        guard digits.utf8.allSatisfy({ (48...57).contains($0) }), let n = UInt32(digits), n > 0 else { return nil }
        return n
    }
}
