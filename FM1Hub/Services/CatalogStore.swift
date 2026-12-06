import Foundation
import Observation

/// Who a device identity belongs to, as the hub works it out.
struct WhoIs {
    let firmware: Firmware?
    let exact: Bool
    let name: String
    var isStock: Bool { firmware == nil && exact && name.contains("official") }
}

@MainActor
@Observable
final class CatalogStore {
    private(set) var firmwares: [Firmware] = []
    private(set) var stock: StockFirmware?
    private(set) var creators: [String: Creator] = [:]
    private(set) var updated: String?
    private(set) var loading = false
    private(set) var error: String?
    /// When the app last read the hub's list, and when it may read it again. The hub's terms ask apps to read it at most
    /// once a day, so both outlive the app: a launch reads it only when it is due.
    private(set) var fetchedAt: Date?
    private(set) var nextFetch: Date?

    static let fetchedAtKey = "catalogFetchedAt"
    static let nextFetchKey = "catalogNextFetch"
    /// Why the last read failed, kept so a relaunch still says why the app is waiting.
    static let errorKey = "catalogError"
    static let errorBuildKey = "catalogErrorBuild"
    /// The last read got a list this version can't read: a flag, so later versions needn't match the wording.
    static let unreadableKey = "catalogUnreadable"
    static let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
    static let unreadable = "The hub's latest firmware list could not be read: this version of the app may need an update."

    init() {
        fetchedAt = UserDefaults.standard.object(forKey: Self.fetchedAtKey) as? Date
        nextFetch = UserDefaults.standard.object(forKey: Self.nextFetchKey) as? Date
        error = UserDefaults.standard.string(forKey: Self.errorKey)
        if error != nil, UserDefaults.standard.string(forKey: Self.errorBuildKey) != Self.build {
            // the app was updated since that read failed: the old reason no longer holds
            if UserDefaults.standard.bool(forKey: Self.unreadableKey) {
                nextFetch = nil   // the new version may read the list's new form: one read now
                UserDefaults.standard.removeObject(forKey: Self.nextFetchKey)
            }
            error = nil
            keepError()
        }
        let old = Paths.caches.appendingPathComponent("catalog.json")   // where 1.0 kept it
        if FileManager.default.fileExists(atPath: Paths.catalogCache.path) { try? FileManager.default.removeItem(at: old) }
        else { try? FileManager.default.moveItem(at: old, to: Paths.catalogCache) }
        if !loadCache(), fetchedAt != nil {
            // the copy read earlier is gone from the phone or can't be read: one new read now, not a day without a
            // list. fetchedAt comes back only with a copy written, so this happens once per good read.
            fetchedAt = nil
            nextFetch = nil
            UserDefaults.standard.removeObject(forKey: Self.fetchedAtKey)
            UserDefaults.standard.removeObject(forKey: Self.nextFetchKey)
        }
    }

    /// May the app read the hub's list now?
    var isDue: Bool { CatalogSchedule.isDue(nextFetch, now: Date()) }

    /// "in 3 hours": when the app may read the list again, while it may not.
    var nextFetchText: String? {
        guard !isDue, let n = nextFetch else { return nil }
        return n.formatted(.relative(presentation: .named))
    }

    func firmware(id: String) -> Firmware? { firmwares.first { $0.id == id } }

    /// The copy on the phone. false: there is none, or it can't be read.
    @discardableResult
    func loadCache() -> Bool {
        guard let data = try? Data(contentsOf: Paths.catalogCache) else { return false }
        return apply(data, fresh: false)
    }

    /// Unit tests run inside the app: they never read the hub's list.
    static let underUnitTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        || NSClassFromString("XCTestCase") != nil

    /// Reads the hub's list when it is due (`CatalogSchedule`): at launch, back in front, pull to refresh or Settings.
    /// Otherwise the copy on the phone stays.
    func refresh() async {
        if loading || Self.underUnitTests || !isDue { return }
        loading = true
        error = nil
        defer { loading = false; keepError() }
        var outcome = CatalogSchedule.Outcome.failed
        do {
            var req = URLRequest(url: HubAPI.catalog)
            req.cachePolicy = .reloadIgnoringLocalCacheData
            req.timeoutInterval = 20
            req.setValue(HubAPI.userAgent, forHTTPHeaderField: "User-Agent")
            let request = req
            let (data, resp) = try await Task { try await URLSession.shared.data(for: request) }.value
            guard let http = resp as? HTTPURLResponse else { throw URLError(.badServerResponse) }
            if http.statusCode == 429 || http.statusCode == 403 {
                outcome = .limited(CatalogSchedule.retryAfter(http.value(forHTTPHeaderField: "Retry-After"), now: Date()))
                error = "The Firmware Hub limits how often apps read its list."
            } else if !(200..<300).contains(http.statusCode) {
                outcome = .unavailable
                error = "The catalogue could not be loaded (HTTP \(http.statusCode))."
            } else if apply(data) {
                outcome = .ok
                if (try? data.write(to: Paths.catalogCache, options: .atomic)) != nil {
                    fetchedAt = Date()
                    UserDefaults.standard.set(fetchedAt, forKey: Self.fetchedAtKey)
                }
            } else {
                // an answer in a form this version can't read: the day's read all the same
                outcome = .ok
                error = Self.unreadable
            }
        } catch {
            self.error = "The catalogue could not be loaded: \(error.localizedDescription)"
            // offline, no DNS, a network that won't let it through: nothing reached the hub, so the read stays due
            if CatalogSchedule.neverSent(error) { return }
        }
        nextFetch = CatalogSchedule.next(after: outcome, now: Date(), haveList: !firmwares.isEmpty)
        UserDefaults.standard.set(nextFetch, forKey: Self.nextFetchKey)
    }

    /// Kept with the build that saw it, so an app update starts without it.
    private func keepError() {
        UserDefaults.standard.set(error, forKey: Self.errorKey)
        UserDefaults.standard.set(error == nil ? nil : Self.build, forKey: Self.errorBuildKey)
        UserDefaults.standard.set(error == Self.unreadable, forKey: Self.unreadableKey)
    }

    /// `fresh`: the hub's catalogue of now, which the app's record of its word follows; a cached copy may be older,
    /// so it only ever adds "the first FM-1s only" to that record, which can only make the check stricter.
    @discardableResult
    func apply(_ data: Data, fresh: Bool = true) -> Bool {
        guard let cat = try? JSONDecoder().decode(Catalog.self, from: data) else { return false }
        // `pkg` is the hub's own copy, which the app no longer downloads: an entry with a SHA-256 is enough
        firmwares = cat.firmwares.filter { !$0.product.isEmpty && (!$0.pkg.isEmpty || !$0.sha256.isEmpty) }
        stock = cat.stock
        creators = cat.creators ?? [:]
        updated = cat.updated
        PackageStore.shared.noteChips(firmwares, onlyOld: !fresh)   // still the hub's word once it lists a newer version
        return true
    }

    /// The firmwares of the catalogue an FM-1 reporting this identity may be running: those whose package has it, and
    /// those whose family range names it, because a version the hub no longer lists reports it too (Skiff 1.4 is
    /// FM-1_714, which the hub's Matryoshka also reports).
    func firmwares(reporting identity: String) -> [Firmware] {
        firmwares.filter { f in
            if f.product == identity { return true }
            guard let ident = f.ident, ident != Firmware.anyIdentity, let re = try? NSRegularExpression(pattern: "^(?:" + ident + ")$") else { return false }
            return re.firstMatch(in: identity, range: NSRange(identity.startIndex..., in: identity)) != nil
        }
    }

    /// Can't this identity alone name a firmware? Then nothing may be taken for it: several firmwares have it, or none
    /// does and several ranges cover it; without the catalogue nothing is known; and an official-looking number can be a
    /// custom firmware's. One firmware that has it, with other ranges covering it, still names that one, as the hub says
    /// (FM-1_714 is Matryoshka), but no backup can be sure of it: see `packageIsUnconfirmed`.
    func identityIsAmbiguous(_ identity: String) -> Bool {
        let may = firmwares(reporting: identity)
        if FWSCPackage.isOfficialProduct(identity) { return !may.isEmpty }
        if firmwares.isEmpty { return true }
        let owners = may.filter { $0.product == identity }
        return owners.count > 1 || (owners.isEmpty && may.count > 1)
    }

    /// What to call a backup's firmware in a sentence: not "one of 23 firmwares that report FM-1_900".
    func firmwareName(of s: Snapshot) -> String {
        s.firmwareId == nil && identityIsAmbiguous(s.identity) ? "the firmware of backup “\(s.name)”" : s.firmwareName
    }

    /// The page that puts a backup's firmware back, when its package alone can't. What the hub says now counts; what the
    /// backup remembers is for when the hub has dropped the firmware or the catalogue is gone.
    func ownInstaller(of s: Snapshot) -> String? {
        guard let f = s.firmwareId.flatMap({ firmware(id: $0) }) else { return s.ownInstaller }
        return f.needsOwnInstaller ? f.install : nil
    }

    /// A backup whose package nothing ties to the firmware that was on the device.
    func packageIsUnconfirmed(in s: Snapshot) -> Bool {
        guard !Demo.isOn, s.hasPackage, s.packageConfirmed != true else { return false }
        return identityIsAmbiguous(s.identity) || firmwares(reporting: s.identity).count > 1 || (!s.packageExact && s.version == nil)
    }

    /// The firmware behind an identity string, as the hub's whoIs(): an exact product match names one, a family
    /// range (the "ident" pattern) names one when only one matches. What the device says of itself (`reported`) comes on
    /// top: the hub's name and version on this very identity name that firmware. Its name with another version says the
    /// firmware alone on this number is another version of itself or, on a number with no such owner, names which firmware
    /// the identity is. A firmware alone on its number stays itself whatever other name it says: many keep the name of what
    /// they are built on (Rainbow Mode says "FELUCCA v1.1.5").
    func whoIs(_ text: String?, named reported: String? = nil) -> WhoIs? {
        guard let text = text, !text.isEmpty else { return nil }
        let may = firmwares(reporting: text)
        let official = FWSCPackage.officialVersion(of: text)
        if text == "FM-1_000" { return WhoIs(firmware: nil, exact: true, name: "the USB rescue mode (FM-1_000)") }
        if let v = official, may.isEmpty { return WhoIs(firmware: nil, exact: true, name: "the official firmware (\(v))") }
        if text.lowercased().hasPrefix("ota-") { return WhoIs(firmware: nil, exact: true, name: "the update loader (\(text))") }
        if let f = Firmware.named(reported, among: may), f.product == text { return WhoIs(firmware: f, exact: true, name: f.name) }
        if let v = official { return WhoIs(firmware: nil, exact: false, name: (may.map(\.name) + ["the official firmware (\(v))"]).joined(separator: " or ")) }
        let owners = may.filter { $0.product == text }
        if owners.count == 1 { return WhoIs(firmware: owners[0], exact: owners[0].versionSaid(in: reported) == nil, name: owners[0].name) }
        let sameName = Firmware.saidName(reported, among: may, identity: text)
        if sameName.count == 1 { return WhoIs(firmware: sameName[0], exact: false, name: sameName[0].name) }
        let list = owners.isEmpty ? may : owners
        if list.count == 2 { return WhoIs(firmware: nil, exact: false, name: list.map(\.name).joined(separator: " or ")) }
        if list.count > 2 { return WhoIs(firmware: nil, exact: false, name: "one of \(list.count) firmwares that report \(text)") }
        var fam = firmwares.filter { f in
            guard let ident = f.ident, let re = try? NSRegularExpression(pattern: "^(?:" + ident + ")$") else { return false }
            return re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
        }
        if fam.count > 1 { fam = fam.filter { $0.ident != Firmware.anyIdentity } }
        if fam.count == 1 { return WhoIs(firmware: fam[0], exact: false, name: fam[0].name) }
        return WhoIs(firmware: nil, exact: false, name: "another firmware (\(text))")
    }

    /// The firmwares whose makers may have released the version an FM-1 reports: the family the identity pattern names,
    /// and those whose own number has the same length and leading digit (Skiff 1.4 is FM-1_714, Skiff 2.0.1 FM-1_720).
    /// Nearest number first.
    func familyCandidates(for text: String) -> [Firmware] {
        guard let id = FM1Identity.parse(text: text), let us = text.lastIndex(of: "_") else { return [] }
        let digits = text[text.index(after: us)...]
        var out: [Firmware] = []
        for f in firmwares where !f.repo.isNilOrEmpty {
            let own = f.productDigits
            var hit = false
            if let ident = f.ident, ident != Firmware.anyIdentity, let re = try? NSRegularExpression(pattern: "^(?:" + ident + ")$"),
               re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil { hit = true }
            if own.count == digits.count, own.first == digits.first { hit = true }
            if hit && !out.contains(where: { $0.repo == f.repo }) { out.append(f) }
        }
        return out.sorted { abs((Int($0.productDigits) ?? 0) - id.version) < abs((Int($1.productDigits) ?? 0) - id.version) }
    }
}

/// When the app may read the hub's list again. A day after it did, as the hub asks. When the hub says it is too soon
/// (HTTP 429): when it says, but not sooner than an hour or later than two days. After a failure: an hour, or five
/// minutes while the phone has no list at all.
enum CatalogSchedule {
    enum Outcome: Equatable {
        case ok
        case limited(TimeInterval?)
        /// the hub answered with an error: with a list, tomorrow; without one, in an hour
        case unavailable
        /// no answer, perhaps after reaching the hub (a timeout): with a list, tomorrow; without one, in 5 minutes
        case failed
    }

    static let day: TimeInterval = 24 * 3600

    static func next(after outcome: Outcome, now: Date, haveList: Bool) -> Date {
        switch outcome {
        case .ok: return now.addingTimeInterval(day)
        case .limited(let wait): return now.addingTimeInterval(min(max(wait ?? day, 3600), 2 * day))
        case .unavailable: return now.addingTimeInterval(haveList ? day : 3600)
        case .failed: return now.addingTimeInterval(haveList ? day : 300)
        }
    }

    /// Errors that come before the hub serves anything: no connection, no DNS, or a network in between whose
    /// certificate isn't the hub's (a Wi-Fi login page). Such a try doesn't count.
    static func neverSent(_ error: Error) -> Bool {
        guard let code = (error as? URLError)?.code else { return false }
        let before: [URLError.Code] = [.notConnectedToInternet, .cannotFindHost, .dnsLookupFailed, .cannotConnectToHost,
                                       .dataNotAllowed, .internationalRoamingOff, .secureConnectionFailed,
                                       .serverCertificateUntrusted, .serverCertificateHasBadDate,
                                       .serverCertificateNotYetValid, .serverCertificateHasUnknownRoot]
        return before.contains(code)
    }

    /// A time further off than any wait the app sets means the clock was set back since: due.
    static func isDue(_ next: Date?, now: Date) -> Bool {
        guard let next else { return true }
        return now >= next || next.timeIntervalSince(now) > 2 * day
    }

    /// The Retry-After header: whole seconds, or an HTTP date.
    static func retryAfter(_ value: String?, now: Date) -> TimeInterval? {
        guard let v = value?.trimmingCharacters(in: .whitespaces), !v.isEmpty else { return nil }
        if let seconds = Int(v) { return seconds >= 0 ? TimeInterval(seconds) : nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "GMT")
        f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        guard let date = f.date(from: v) else { return nil }
        return max(0, date.timeIntervalSince(now))
    }
}

extension Optional where Wrapped == String {
    var isNilOrEmpty: Bool { self?.isEmpty ?? true }
}
