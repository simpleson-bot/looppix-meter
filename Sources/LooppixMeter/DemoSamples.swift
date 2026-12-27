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
                                  region: "Tokyo", city: "Tokyo", provider: "示例宽带", networkType: "Residential",
                                  proxy: false, vpn: false, tor: false, hosting: false, compromised: false, warp: false)
        switch grade {
        case .aPlus: break
        case .a: sample.warp = true
        case .b: sample.vpn = true
        case .c: sample.vpn = true; sample.hosting = true
        case .d: sample.tor = true; sample.hosting = true
        case .f: sample.tor = true; sample.vpn = true; sample.hosting = true
        case .unknown: sample.tor = nil
        }
        return sample.withSites()
    }
    // One clean line in the given country, unless a flag says otherwise.
    static func sample(country: String, region: String?, city: String?, network: String = "Residential", vpn: Bool = false, hosting: Bool = false) -> PurityResult {
        PurityResult(ip: "203.0.113.24", checkedAt: Date(), proxyCountryCode: country, region: region, city: city,
                     provider: hosting ? "示例主机商" : "示例宽带", networkType: network,
                     proxy: false, vpn: vpn, tor: false, hosting: hosting, compromised: false, warp: false)
    }
    // Sites listed in silent never answered; seen replaces the country they report. Follows the rules of a real check.
    func withSites(silent: Set<Int> = [], seen: String? = nil) -> PurityResult {
        let code = seen ?? countryCode
        let status = PurityEvaluator.supported(code) == false ? "不支持地区" : "一致"
        var filled = self
        filled.sites = PurityClient.targets.enumerated().map { index, target in
            if silent.contains(index) { return PuritySite(name: target.name, latencyMs: nil, countryCode: nil, status: "无响应") }
            return PuritySite(name: target.name, latencyMs: 65 + index * 10, countryCode: code, status: status, sameExit: true)
        }
        return PurityEvaluator.checkPlace(filled)
    }
}

// The purity page in every state worth looking at, for the preview images and the checks.
enum PurityScene: String, CaseIterable {
    case idle, city
    case longCity = "long-city"
    case mismatch, unsupported
    case needsKey = "needs-key"
    case checking, partial, silent, previous, offline

    @MainActor func model() -> MeterModel {
        let newYork = PurityResult.sample(country: "US", region: "New York", city: "New York")
        switch self {
        case .idle: return MeterModel.demo(purity: nil)
        case .city: return MeterModel.demo(purity: newYork.withSites())
        case .longCity:
            // One of the longest place names there is, in a single word.
            let village = "Llanfairpwllgwyngyllgogerychwyrndrobwllllantysiliogogogoch"
            return MeterModel.demo(purity: PurityResult.sample(country: "GB", region: "Wales", city: village).withSites())
        case .mismatch:
            // The sites see another country than proxycheck, so its city is not shown.
            return MeterModel.demo(purity: newYork.withSites(seen: "DE"))
        case .unsupported:
            return MeterModel.demo(purity: PurityResult.sample(country: "HK", region: nil, city: nil, network: "Hosting", vpn: true, hosting: true).withSites())
        case .needsKey:
            let unmarked = PurityResult(ip: "203.0.113.61", checkedAt: Date(), proxyCountryCode: "US", warp: false)
            return MeterModel.demo(purity: unmarked.withSites(), state: .needsKey)
        case .checking: return MeterModel.demo(purity: PurityResult.sample(.a), progress: PurityScene.halfway)
        case .partial: return MeterModel.demo(purity: PurityResult.sample(.c).withSites(silent: [3, 5]))
        case .silent:
            let none = PurityResult(ip: nil, checkedAt: Date(), exitCount: 0)
            return MeterModel.demo(purity: none.withSites(silent: [0, 1, 2, 3, 4, 5]))
        case .previous: return MeterModel.demo(purity: PurityResult.sample(.a), previous: true)
        case .offline: return MeterModel.demo(purity: PurityResult.sample(.a), state: .offline, previous: true)
        }
    }
    static var halfway: [PurityStep] {
        PurityClient.targets.enumerated().map { index, target in
            switch index {
            case 0, 4: return PurityStep(name: target.name, state: .answered, latencyMs: 65 + index * 10, countryCode: "JP")
            case 3: return PurityStep(name: target.name, state: .silent)
            default: return PurityStep(name: target.name)
            }
        }
    }
}

// The software update group in every state, for --update, the preview images and the checks.
enum UpdateScene: String, CaseIterable {
    case available, long, later, current, failed, checking, cancelled, disabled

    @MainActor func apply(to model: MeterModel) {
        model.expandUpdate()
        model.previewUpdateNotes = nil
        switch self {
        case .available: model.updates.simulate(.available)
        case .long:
            let lines = (1...24).map { "\($0). 模拟的更新说明，用来看文字很长时能不能自己滚动。" }
            // Must stay plain text: neither bold nor a link.
            model.previewUpdateNotes = "**不是粗体** [不是链接](https://example.com)\n" + lines.joined(separator: "\n")
            model.updates.simulate(.available)
        case .later:
            model.updates.simulate(.available)
            model.collapseUpdate()
        case .current: model.updates.simulate(.current)
        case .failed: model.updates.simulate(.failed)
        case .checking: model.updates.simulate(.checking)
        case .cancelled: model.updates.simulate(.cancelled)
        case .disabled: model.updates.simulate(.disabled)
        }
    }
}

extension MeterModel {
    // Preview only: simulated quota and purity, no agy, no network, no Keychain.
    static func demo(
        purity: PurityResult? = PurityResult.sample(.c), state: PurityState? = nil,
        previous: Bool = false, progress: [PurityStep]? = nil
    ) -> MeterModel {
        MeterModel(
            antigravityService: AntigravityService(demo: UsageSnapshot.sampleAntigravity()),
            purityService: PurityService(demo: purity, demoState: state, demoPrevious: previous, demoProgress: progress),
            purityKeyStore: MemoryPurityKeyStore(),
            preview: true
        )
    }
}
