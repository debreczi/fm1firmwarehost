import Foundation
import Observation

/// Who a device identity belongs to, as the list says.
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
    private(set) var revoked: [Revoked] = []
    /// When the list was made, as the list says.
    private(set) var updated: String?
    private(set) var loading = false
    private(set) var error: String?
    /// When the app last got the list (or was told by the server that its copy is current).
    private(set) var fetchedAt: Date?

    static let fetchedAtKey = "catalogFetchedAt"
    /// The ETag of the copy on the phone, sent back as If-None-Match.
    static let etagKey = "catalogETag"
    /// The highest `seq` accepted so far: a list with a lower one is refused.
    static let seqKey = "catalogSeq"
    /// When the last read failed or was refused.
    static let failedAtKey = "catalogFailedAt"
    /// The withdrawn packages (JSON), kept so they stay withdrawn after a relaunch.
    static let revokedKey = "catalogRevoked"

    /// `loadingCache: false`: do not read the copy on the phone (tests that need a clean store).
    init(loadingCache: Bool = true) {
        fetchedAt = UserDefaults.standard.object(forKey: Self.fetchedAtKey) as? Date
        if let saved = UserDefaults.standard.data(forKey: Self.revokedKey), let items = try? JSONDecoder().decode([Revoked].self, from: saved) {
            revoked = items
            PackageStore.shared.noteWithdrawn(items)
        }
        for stale in ["catalogNextFetch", "catalogError", "catalogErrorBuild", "catalogUnreadable"] {
            UserDefaults.standard.removeObject(forKey: stale)
        }
        // unsigned list files are not used
        let support = Paths.catalogCache.deletingLastPathComponent()
        try? FileManager.default.removeItem(at: support.appendingPathComponent("catalog.json"))
        try? FileManager.default.removeItem(at: Paths.caches.appendingPathComponent("catalog.json"))
        if loadingCache, !loadCache(), fetchedAt != nil {
            // the copy is gone from the phone or fails verification: read again at once
            fetchedAt = nil
            UserDefaults.standard.removeObject(forKey: Self.fetchedAtKey)
            UserDefaults.standard.removeObject(forKey: Self.etagKey)
        }
    }

    func firmware(id: String) -> Firmware? { firmwares.first { $0.id == id } }

    /// The entry a stored id names; when the list no longer has that id (ids changed), the one whose package has the
    /// same SHA-256, then the only one with the same product.
    func firmware(id: String?, sha256: String?, product: String?) -> Firmware? {
        if let id, let f = firmware(id: id) { return f }
        if let sha = sha256?.lowercased(), !sha.isEmpty, let f = firmwares.first(where: { $0.sha256.lowercased() == sha }) { return f }
        if let p = product, !p.isEmpty {
            let same = firmwares.filter { $0.product == p }
            if same.count == 1 { return same[0] }
        }
        return nil
    }

    /// The signed copy on the phone, verified again. false: there is none, or it fails verification.
    @discardableResult
    func loadCache() -> Bool {
        guard let data = try? Data(contentsOf: Paths.catalogCache) else { return false }
        guard accept(data, fresh: false) else { return false }
        rememberSeq()   // the file on the phone is this one
        return true
    }

    /// Unit tests run inside the app: they never read the list.
    static let underUnitTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        || NSClassFromString("XCTestCase") != nil

    /// Reads the list at launch and when the app comes back to the front, if the copy is older than 6 hours; `force`
    /// (pull to refresh, Settings) reads it any time. The ETag makes an unchanged list cost no body. A file that fails
    /// verification is never used: the last good list stays.
    func refresh(force: Bool = false) async {
        if loading || Self.underUnitTests { return }
        let failedAt = UserDefaults.standard.object(forKey: Self.failedAtKey) as? Date
        guard ListRefresh.mayRead(force: force, haveList: !firmwares.isEmpty, fetchedAt: fetchedAt, failedAt: failedAt, now: Date()) else { return }
        loading = true
        error = nil
        defer { loading = false }
        var succeeded = false
        do {
            var (data, http) = try await fetch(useETag: true)
            if http.statusCode == 304 && firmwares.isEmpty { (data, http) = try await fetch(useETag: false) }   // nothing to keep current
            if http.statusCode == 304 {
                markFetched()
                succeeded = true
            } else if !(200..<300).contains(http.statusCode) {
                error = "The firmware list could not be loaded (HTTP \(http.statusCode))."
            } else if accept(data) {
                if (try? data.write(to: Paths.catalogCache, options: .atomic)) != nil {
                    rememberSeq()   // only once the file is safely on the phone: a failed write must not refuse the copy there
                    UserDefaults.standard.set(http.value(forHTTPHeaderField: "ETag"), forKey: Self.etagKey)
                    markFetched()
                    succeeded = true
                } else {
                    error = "The firmware list could not be saved on this phone. It is used until the app is closed."
                }
            }
        } catch {
            if (error as? URLError)?.code == .cancelled || error is CancellationError { return }   // not a failed read
            self.error = "The firmware list could not be loaded: \(error.localizedDescription)"
        }
        // a failed or refused read holds automatic reads back for 15 minutes
        if succeeded { UserDefaults.standard.removeObject(forKey: Self.failedAtKey) }
        else { UserDefaults.standard.set(Date(), forKey: Self.failedAtKey) }
    }

    private func fetch(useETag: Bool) async throws -> (Data, HTTPURLResponse) {
        var req = URLRequest(url: ListAPI.list)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.timeoutInterval = 20
        req.setValue(ListAPI.userAgent, forHTTPHeaderField: "User-Agent")
        if useETag, !firmwares.isEmpty, let tag = UserDefaults.standard.string(forKey: Self.etagKey) {
            req.setValue(tag, forHTTPHeaderField: "If-None-Match")
        }
        let request = req
        let (data, resp) = try await Task { try await URLSession.shared.data(for: request) }.value
        guard let http = resp as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (data, http)
    }

    private func markFetched() {
        fetchedAt = Date()
        UserDefaults.standard.set(fetchedAt, forKey: Self.fetchedAtKey)
    }

    /// The withdrawn set. A list accepted in full makes its own `revoked` the set, so a revocation can be lifted;
    /// `union`: a copy read from the phone, or a list with nothing usable, only adds to it. Kept across launches.
    private func setRevoked(_ items: [Revoked], union: Bool) {
        var all = union ? revoked : []
        for r in items where !all.contains(where: { $0.sha256.lowercased() == r.sha256.lowercased() }) { all.append(r) }
        revoked = all
        PackageStore.shared.noteWithdrawn(all)
        UserDefaults.standard.set(try? JSONEncoder().encode(all), forKey: Self.revokedKey)
    }

    /// The `seq` of the list last accepted; `rememberSeq` keeps it once its file is on the phone.
    private(set) var acceptedSeq: Int?

    func rememberSeq() {
        guard let s = acceptedSeq else { return }
        UserDefaults.standard.set(max(s, UserDefaults.standard.integer(forKey: Self.seqKey)), forKey: Self.seqKey)
    }

    /// Verifies a signed list file and, when it holds, uses it. On failure the list in use stays and, for a fresh read,
    /// `error` says why. `keys` are base64 raw ed25519 public keys.
    @discardableResult
    func accept(_ file: Data, keys: [String] = ListFile.publicKeys, fresh: Bool = true) -> Bool {
        do {
            let list = try ListFile.read(file, keys: keys, highestSeq: max(UserDefaults.standard.integer(forKey: Self.seqKey), acceptedSeq ?? 0))
            use(list, fresh: fresh, strict: true)
            acceptedSeq = list.seq
            return true
        } catch {
            // a signed list with nothing usable still withdraws what it says to withdraw
            if let why = error as? ListFile.Failure, why == .empty || why == .noneUsable,
               let list = try? ListFile.read(file, keys: keys, highestSeq: max(UserDefaults.standard.integer(forKey: Self.seqKey), acceptedSeq ?? 0), allowEmpty: true) {
                setRevoked(list.revoked ?? [], union: true)   // only adds to what is withdrawn
            }
            if fresh { self.error = (error as? ListFile.Failure)?.text ?? ListFile.Failure.unreadable.text }
            return false
        }
    }

    #if DEBUG
    /// Unsigned JSON, for tests only. `fresh`: the list of now, which the app's record of its word follows; a cached
    /// copy may be older, so it only ever adds "the first FM-1s only" to that record, which can only make the check stricter.
    @discardableResult
    func apply(_ data: Data, fresh: Bool = true) -> Bool {
        guard let cat = try? JSONDecoder().decode(Catalog.self, from: data) else { return false }
        use(cat, fresh: fresh, strict: false)
        return true
    }
    #endif

    /// `strict`: the signed list's rules, with a well-formed SHA-256 on every entry.
    private func use(_ cat: Catalog, fresh: Bool, strict: Bool) {
        firmwares = strict ? cat.usable : cat.listed
        stock = cat.stock
        setRevoked(cat.revoked ?? [], union: !fresh)
        // from every decoded entry, also those the selection removed
        let unshared = cat.firmwares.filter { !$0.share }
        PackageStore.shared.noteUnshared(repos: unshared.flatMap(\.repoNames),
                                         hashes: unshared.map(\.sha256))
        updated = cat.updated ?? cat.generated
        PackageStore.shared.noteChips(firmwares, onlyOld: !fresh)   // still the list's word once it carries a newer version
    }

    /// The firmwares of the list an FM-1 reporting this identity may be running: those whose package has it, and
    /// those whose family range names it, because a version the list does not carry reports it too (Skiff 1.4 is
    /// FM-1_714, which Matryoshka also reports).
    func firmwares(reporting identity: String) -> [Firmware] {
        firmwares.filter { f in
            if f.product == identity { return true }
            guard let ident = f.ident, ident != Firmware.anyIdentity, let re = try? NSRegularExpression(pattern: "^(?:" + ident + ")$") else { return false }
            return re.firstMatch(in: identity, range: NSRange(identity.startIndex..., in: identity)) != nil
        }
    }

    /// Can't this identity alone name a firmware? Then nothing may be taken for it: several firmwares have it, or none
    /// does and several ranges cover it; without the list nothing is known; and an official-looking number can be a
    /// custom firmware's. One firmware that has it, with other ranges covering it, still names that one, as the list says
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

    /// The page that puts a backup's firmware back, when its package alone can't. What the list says now counts; what the
    /// backup remembers is for when the list lacks the firmware or is gone.
    func ownInstaller(of s: Snapshot) -> String? {
        guard s.firmwareId != nil, let f = firmware(id: s.firmwareId, sha256: s.packageSHA256, product: s.product) else { return s.ownInstaller }
        return f.needsOwnInstaller ? f.install : nil
    }

    /// A backup whose package nothing ties to the firmware that was on the device.
    func packageIsUnconfirmed(in s: Snapshot) -> Bool {
        guard !Demo.isOn, s.hasPackage, s.packageConfirmed != true else { return false }
        return identityIsAmbiguous(s.identity) || firmwares(reporting: s.identity).count > 1 || (!s.packageExact && s.version == nil)
    }

    /// The firmware behind an identity string, as a lookup: an exact product match names one, a family
    /// range (the "ident" pattern) names one when only one matches. What the device says of itself (`reported`) comes on
    /// top: the listed name and version on this very identity name that firmware. Its name with another version says the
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
        for f in firmwares where f.isShared && f.repo.map(Firmware.isRepoName) == true {   // a package that is not shared is never looked for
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

extension Optional where Wrapped == String {
    var isNilOrEmpty: Bool { self?.isEmpty ?? true }
}
