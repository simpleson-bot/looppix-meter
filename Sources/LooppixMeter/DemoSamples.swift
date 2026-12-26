import Foundation
import MeterCore

// Invented numbers for previews and checks. 203.0.113.0/24 is reserved for documentation.
extension UsageSnapshot {
    static func sampleAntigravity(now: Date = Date()) -> UsageSnapshot {
        let gemini = "Gemini Models", other = "Claude and GPT models"
        return UsageSnapshot(windows: [
            QuotaWindow(id: "gemini-weekly", bucket: gemini, label: gemini, remaining: 88, durationMinutes: 10080, resetsAt: now.addingTimeInterval(432_000)),
            QuotaWindow(id: "gemini-5h", bucket: gemini, label: gemini, remaining: 100, durationMinutes: 300, resetsAt: nil),
            QuotaWindow(id: "3p-weekly", bucket: other, label: other, remaining: 61.5, durationMinutes: 10080, resetsAt: now.addingTimeInterval(345_600)),
            QuotaWindow(id: "3p-5h", bucket: other, label: other, remaining: 46, durationMinutes: 300, resetsAt: now.addingTimeInterval(7200))
        ], fetchedAt: now)
    }
}

extension PurityResult {
    static func sample(_ grade: PurityGrade, now: Date = Date()) -> PurityResult {
        switch grade {
        case .veryClean:
            return PurityResult(ip: "203.0.113.24", country: "Japan", region: "Tokyo", city: "Chiyoda", provider: "示例宽带", networkType: "Residential", proxy: false, vpn: false, tor: false, hosting: false, compromised: false, scraper: false, anonymous: false, risk: 0, confidence: 100, checkedAt: now, countryCode: "JP")
        case .clean:
            return PurityResult(ip: "203.0.113.31", country: "Germany", region: "Hesse", city: "Frankfurt", provider: "示例宽带", networkType: "Residential", proxy: false, vpn: false, tor: false, hosting: false, compromised: false, scraper: false, anonymous: false, risk: 18, confidence: 97, checkedAt: now, countryCode: "DE")
        case .moderate:
            return PurityResult(ip: "203.0.113.57", country: "Singapore", region: "Singapore", city: "Singapore", provider: "示例云服务", networkType: "Hosting", proxy: false, vpn: true, tor: false, hosting: true, compromised: false, scraper: false, anonymous: true, risk: 42, confidence: 95, checkedAt: now, countryCode: "SG")
        case .elevated:
            return PurityResult(ip: "203.0.113.72", country: "United Kingdom", region: "England", city: "London", provider: "示例通信", networkType: "Business", proxy: false, vpn: false, tor: false, hosting: false, compromised: false, scraper: false, anonymous: false, risk: 63, confidence: 90, checkedAt: now, countryCode: "GB")
        case .highRisk:
            return PurityResult(ip: "203.0.113.90", country: "United States", region: "California", city: "Los Angeles", provider: "示例主机商", networkType: "Hosting", proxy: true, vpn: true, tor: nil, hosting: true, compromised: true, scraper: false, anonymous: true, risk: 92, confidence: 96, checkedAt: now, countryCode: "US")
        case .unknown:
            return PurityResult(ip: "203.0.113.61", country: nil, region: nil, city: nil, provider: nil, networkType: nil, proxy: nil, vpn: nil, tor: nil, hosting: nil, compromised: nil, scraper: nil, anonymous: nil, risk: nil, confidence: nil, checkedAt: now)
        }
    }
}

extension MeterModel {
    // Preview only: simulated quota and purity, no agy, no network, no Keychain.
    static func demo(purity: PurityResult? = PurityResult.sample(.moderate)) -> MeterModel {
        MeterModel(
            antigravityService: AntigravityService(demo: UsageSnapshot.sampleAntigravity()),
            purityService: PurityService(demo: purity),
            purityKeyStore: MemoryPurityKeyStore(),
            preview: true
        )
    }
}
