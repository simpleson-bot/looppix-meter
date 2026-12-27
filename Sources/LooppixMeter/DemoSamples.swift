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
        var sample = PurityResult(ip: "203.0.113.24", checkedAt: now, proxyCountryCode: "JP",
                                  region: "Tokyo", city: "Chiyoda", provider: "示例宽带", networkType: "Residential",
                                  proxy: false, vpn: false, tor: false, hosting: false, compromised: false)
        switch grade {
        case .aPlus: break
        case .a: sample.warp = true
        case .b: sample.vpn = true
        case .c: sample.vpn = true; sample.hosting = true
        case .d: sample.tor = true; sample.hosting = true
        case .f: sample.tor = true; sample.vpn = true; sample.hosting = true
        case .unknown: sample.tor = nil
        }
        return sample
    }
}

extension MeterModel {
    // Preview only: simulated quota and purity, no agy, no network, no Keychain.
    static func demo(purity: PurityResult? = PurityResult.sample(.c)) -> MeterModel {
        MeterModel(
            antigravityService: AntigravityService(demo: UsageSnapshot.sampleAntigravity()),
            purityService: PurityService(demo: purity),
            purityKeyStore: MemoryPurityKeyStore(),
            preview: true
        )
    }
}
