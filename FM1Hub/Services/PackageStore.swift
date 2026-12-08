import Foundation

extension Firmware {
    /// Why the list withdrew this package, or nil.
    var withdrawnReason: String? { PackageStore.shared.withdrawnReason(sha256) }
}

/// Downloads .fwsc packages, checks them (size, SHA-256, identity) and keeps every one in Documents/Packages, so a
/// firmware that was once on the device can always be put back without the network.
final class PackageStore {
    static let shared = PackageStore()

    func fileName(for f: Firmware) -> String {
        let v = f.version.replacingOccurrences(of: "[^A-Za-z0-9._-]", with: "_", options: .regularExpression)
        var id = f.id.replacingOccurrences(of: "[^A-Za-z0-9._-]", with: "_", options: .regularExpression)   // stays inside the folder
        if id.hasPrefix(".") || id.isEmpty { id = "_" + id }
        return "\(id)-\(v)-\(f.sha256.prefix(8)).fwsc"
    }

    /// The copy of this firmware's package kept on the phone, if it is there, matches, and is not withdrawn. It does not
    /// depend on `share`: a package already on the phone is the user's own copy.
    func cachedPackage(for f: Firmware) -> FWSCPackage? {
        guard withdrawnReason(f.sha256) == nil, let data = try? Data(contentsOf: localURL(for: f)),
              let p = try? FWSCPackage(data: data), p.sha256 == f.sha256, p.product == f.product else { return nil }
        return p
    }

    /// The user's own copy of a package on the phone: the one saved for it, or a picked file or earlier backup with its hash.
    func ownCopy(for f: Firmware) -> FWSCPackage? {
        cachedPackage(for: f) ?? localPackage(product: f.product, sha256: f.sha256)
    }

    func localURL(for f: Firmware) -> URL { Paths.packages.appendingPathComponent(fileName(for: f)) }
    var stockURL: URL { Paths.packages.appendingPathComponent("FM-1_015-official-V15.fwsc") }

    // MARK: Withdrawn packages

    private let withdrawnLock = NSLock()
    private var withdrawn: [String: String] = [:]
    private var unsharedRepos: Set<String> = []
    private var unsharedHashes: Set<String> = []

    /// Repositories and package hashes of listed entries that are not offered for sharing: those repositories'
    /// releases are not searched, and a package with such a hash is never kept.
    func noteUnshared(repos: [String], hashes: [String] = []) {
        withdrawnLock.lock()
        unsharedRepos = Set(repos.map { $0.lowercased() })
        unsharedHashes = Set(hashes.map { $0.lowercased() })
        withdrawnLock.unlock()
    }

    func isUnsharedHash(_ sha: String) -> Bool {
        withdrawnLock.lock(); defer { withdrawnLock.unlock() }
        return unsharedHashes.contains(sha.lowercased())
    }

    func isUnsharedRepo(_ repo: String) -> Bool {
        withdrawnLock.lock(); defer { withdrawnLock.unlock() }
        return unsharedRepos.contains(repo.lowercased())
    }

    /// The list's `revoked` entries, by lowercase SHA-256, with a short reason.
    func noteWithdrawn(_ items: [Revoked]) {
        var out: [String: String] = [:]
        for r in items where !r.sha256.isEmpty { out[r.sha256.lowercased()] = r.reason ?? "" }
        withdrawnLock.lock(); withdrawn = out; withdrawnLock.unlock()
    }

    /// Plain words for why this package may not be installed or saved, or nil when the list has not withdrawn it.
    func withdrawnReason(_ sha256: String) -> String? {
        withdrawnLock.lock(); defer { withdrawnLock.unlock() }
        guard let why = withdrawn[sha256.lowercased()] else { return nil }
        switch why.lowercased() {
        case "": return "The list marks this package as withdrawn."
        case "chip": return "The list marks this package as withdrawn: its flash chip label was wrong."
        default: return "The list marks this package as withdrawn (\(why))."
        }
    }

    /// Saved for this firmware: a file under its name, or one whose name ends in its hash's first 8 digits (kept from a
    /// picked file, or saved before the list's ids changed). Names only: nothing is read, so a view can ask. `package(for:)`
    /// checks the file's real hash before it is used.
    func isCached(_ f: Firmware) -> Bool {
        let names = cachedNames()
        return names.contains(fileName(for: f).lowercased()) || names.contains { $0.hasSuffix(hashTail(f)) }
    }

    private func hashTail(_ f: Firmware) -> String { "-\(f.sha256.lowercased().prefix(8)).fwsc" }

    private let nameLock = NSLock()
    private var nameMemo: (names: Set<String>, at: TimeInterval)?

    /// The cache's file names (lower case), kept in memory: refreshed when the app writes or deletes a file, and after
    /// 10 seconds (files can also arrive through the Files app).
    private func cachedNames() -> Set<String> {
        nameLock.lock(); defer { nameLock.unlock() }
        let now = ProcessInfo.processInfo.systemUptime
        if let m = nameMemo, now - m.at < 10 { return m.names }
        let names = Set(cachedFiles().map { $0.lastPathComponent.lowercased() })
        nameMemo = (names, now)
        return names
    }

    private func cacheChanged() { nameLock.lock(); nameMemo = nil; nameLock.unlock() }

    /// Is a package that really is this firmware's saved? Reads and hashes the file: not for a view body, off the main thread.
    func hasVerifiedCopy(_ f: Firmware) -> Bool {
        if cachedPackage(for: f) != nil { return true }
        let tail = hashTail(f)
        for u in cachedFiles() where u.lastPathComponent.lowercased().hasSuffix(tail) {
            if let d = try? Data(contentsOf: u), let p = try? FWSCPackage(data: d),
               p.sha256 == f.sha256, p.product == f.product, withdrawnReason(p.sha256) == nil { return true }
        }
        return false
    }

    // MARK: The makers

    /// Where a package downloaded by hand goes.
    static let filesHint = "download its .fwsc there, then use “FM-1 tab › More and log › Install a .fwsc from Files”."

    /// The package of a listed firmware: from disk when it is there and still matches, else from its maker's GitHub
    /// release (`Firmware.makerDownload`). The listed SHA-256 has to match.
    func package(for f: Firmware, onProgress: ((Double) -> Void)? = nil) async throws -> FWSCPackage {
        guard f.share, !isUnsharedHash(f.sha256) else {   // per entry, and per hash: another entry may list the same package as not shared
            throw FM1Error.package(f.notSharedText)
        }
        if let why = withdrawnReason(f.sha256) { throw FM1Error.package(why + " Nothing was written.") }
        let url = localURL(for: f)
        if let data = try? Data(contentsOf: url), let p = try? FWSCPackage(data: data), p.sha256 == f.sha256, p.product == f.product {
            return p
        }
        // a file saved under an older id, or kept from a picked file: the hash vouches for it
        if let p = localPackage(product: f.product, sha256: f.sha256) { return p }
        let sources = f.makerDownloads
        guard !sources.isEmpty else {
            throw FM1Error.package("\(f.name)'s package is not on a GitHub release this app can read." + (f.makerPage == nil ? "" : " Its maker's page has it: \(Self.filesHint)"))
        }
        let exact = f.size > 0 ? f.size : nil
        var problem = ""
        var changed = false   // a file there that is not the one listed
        var offline = false   // the last try got no answer at all
        // the next place when one fails: a maker can change or remove a release file after it was listed
        for source in sources {
            if Task.isCancelled { throw FM1Error.cancelled }
            do {
                let data: Data
                switch source {
                case .asset(let u):
                    data = try await download(u, expectedSize: f.size, exactSize: exact, accept: "application/octet-stream", onProgress: onProgress)
                case .direct(let u):
                    data = try await download(u, expectedSize: f.size, exactSize: exact, onProgress: onProgress)
                case .release(let repo, let tag):
                    data = try await releaseFile(of: f, repo: repo, tag: tag, onProgress: onProgress)
                case .none:
                    continue
                }
                let p = try FWSCPackage(data: data)
                guard p.sha256 == f.sha256 else { problem = "The package on \(f.name)'s release does not match the list (SHA-256). Nothing was written."; changed = true; continue }
                guard p.product == f.product else { problem = "The package identity is \(p.product), the list says \(f.product). Nothing was written."; changed = true; continue }
                try? data.write(to: url, options: .atomic)
                cacheChanged()
                return p
            } catch FM1Error.cancelled {
                throw FM1Error.cancelled
            } catch {
                offline = error is URLError
                if !changed { problem = error.localizedDescription }   // a file that differs from the list says more
            }
        }
        if Task.isCancelled { throw FM1Error.cancelled }
        // a changed file is no file to install by hand: the list has to catch up first
        let next = changed ? " \(f.name)'s release may have changed since it was listed: pull to refresh the firmware list and try again."
            : offline || f.makerPage == nil ? "" : " Its maker's page may have it: \(Self.filesHint)"
        throw FM1Error.package(problem + next)
    }

    /// The package of a release the list names by its tag only: that release's .fwsc with the listed size and
    /// SHA-256 (a release can hold SMK-37 builds too).
    private func releaseFile(of f: Firmware, repo: String, tag: String, onProgress: ((Double) -> Void)?) async throws -> Data {
        guard let releaseURL = ListAPI.gitHubRelease(repo: repo, tag: tag) else { throw FM1Error.package("\(f.name)'s release address is not valid.") }
        var req = URLRequest(url: releaseURL)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue(ListAPI.userAgent, forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 20
        let (body, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200, let release = try? JSONDecoder().decode(Release.self, from: body) else {
            throw FM1Error.package(Self.httpProblem(code == 200 ? -1 : code, what: "\(f.name)'s release on GitHub could not be read"))
        }
        let files = release.assets.filter { $0.name.lowercased().hasSuffix(".fwsc") && (f.size <= 0 || $0.size == f.size) }
        for a in files.prefix(4) {
            if Task.isCancelled { throw FM1Error.cancelled }
            guard let u = URL(string: a.browser_download_url), u.scheme == "https" else { continue }
            if let data = try? await download(u, expectedSize: a.size, exactSize: a.size, onProgress: onProgress),
               FWSCPackage.sha256Hex(data) == f.sha256 { return data }
        }
        if Task.isCancelled { throw FM1Error.cancelled }
        throw FM1Error.package("\(f.name)'s release on GitHub has no package matching the list (size and SHA-256). Nothing was written.")
    }

    /// M-VAVE's V15 (the recovery image), from M-VAVE's own repository on GitHub: only the exact file is accepted.
    func stockPackage(onProgress: ((Double) -> Void)? = nil) async throws -> FWSCPackage {
        if let data = try? Data(contentsOf: stockURL), let p = try? FWSCPackage(data: data), p.isStockV15 { return p }
        let data = try await download(ListAPI.stockV15, expectedSize: FWSCPackage.stockV15Size, exactSize: FWSCPackage.stockV15Size, onProgress: onProgress)
        let p = try FWSCPackage(data: data)
        guard p.isStockV15 else { throw FM1Error.package("This is not the unmodified official FM-1 V15 file.") }
        try? data.write(to: stockURL, options: .atomic)
        cacheChanged()
        return p
    }

    // MARK: M-VAVE's own server

    /// The current official firmware from M-VAVE's download server (V16 at the time of writing; whatever they publish next).
    /// `cachedOnly`: no network, the newest official package on the phone.
    /// `commit`: keep the file and note its hash here; the version check does that itself (`commitOfficial`).
    func officialLatest(cachedOnly: Bool = false, commit: Bool = true, onProgress: ((Double) -> Void)? = nil) async throws -> FWSCPackage {
        if cachedOnly {
            guard let p = newestCachedOfficial() else { throw FM1Error.package("No official firmware on this phone yet.") }
            return p
        }
        // M-VAVE publish no size for this one, so only the ceiling in download() and this floor bound it.
        let data = try await download(ListAPI.officialLatest, expectedSize: 720_000, sameHost: true, onProgress: onProgress)
        guard data.count > 200_000 else { throw FM1Error.package("M-VAVE's file is only \(data.count) bytes: not an FM-1 firmware.") }
        let p = try FWSCPackage(data: data)
        guard p.isOfficial else { throw FM1Error.package("M-VAVE's file is not an official FM-1 firmware (it reports \(p.product)).") }
        if Task.isCancelled { throw FM1Error.cancelled }   // nothing kept for a check or install given up on
        if commit { commitOfficial(p) }
        return p
    }

    /// Keeps M-VAVE's file and records its hash as M-VAVE's own. The version check calls this on the main actor, after
    /// its last look, so that Delete cache can't land between that look and the write.
    func commitOfficial(_ p: FWSCPackage) {
        try? keep(p)
        noteOfficial(p.sha256)
    }

    private static let officialKey = "officialSHA256s"

    /// Is this package one the app fetched from M-VAVE's download server (or the official V15)? Only those count as
    /// M-VAVE's own: an official-looking number alone can be a custom firmware's (SPAMPY is FM-1_036).
    func isFetchedOfficial(_ sha256: String) -> Bool {
        sha256 == FWSCPackage.stockV15SHA256 || (UserDefaults.standard.stringArray(forKey: Self.officialKey) ?? []).contains(sha256)
    }

    private static let chipKey = "chipBySHA256"
    private static let stockLoaderKey = "stockLoaderSHA256s"

    /// The list's word on each package, kept in the app's own storage whenever the app reads the list, so it still
    /// counts once the list carries a newer version: which flash chips it works on, and whether it is built on
    /// M-VAVE's code (and so written by M-VAVE's update loader). The latest word wins; silence, or a value the app
    /// doesn't know, takes back only a claim that a package is safe on newer FM-1s, never "the first FM-1s only". A
    /// backup's or record's files, which can be edited, never stand in for it. `onlyOld`: a list from the phone's
    /// cache, which may be older, only adds "the first FM-1s only".
    func noteChips(_ firmwares: [Firmware], onlyOld: Bool = false) {
        var all = UserDefaults.standard.dictionary(forKey: Self.chipKey) as? [String: String] ?? [:]
        var changed = false
        var stock = Set(UserDefaults.standard.stringArray(forKey: Self.stockLoaderKey) ?? [])
        let stockBefore = stock
        for f in firmwares where !f.sha256.isEmpty {
            let c = f.chipSupport
            if onlyOld {
                if c == .old, all[f.sha256] != c.rawValue { all[f.sha256] = c.rawValue; changed = true }
                continue
            }
            if c == .new || c == .any || c == .old {
                if all[f.sha256] != c.rawValue { all[f.sha256] = c.rawValue; changed = true }
            } else if let was = all[f.sha256], was != ChipSupport.old.rawValue {
                all.removeValue(forKey: f.sha256)   // the list does not say it is safe now
                changed = true
            }
            if f.usesStockLoader { stock.insert(f.sha256) } else { stock.remove(f.sha256) }
        }
        if changed { UserDefaults.standard.set(all, forKey: Self.chipKey) }
        if stock != stockBefore { UserDefaults.standard.set(Array(stock), forKey: Self.stockLoaderKey) }
    }

    /// Did the list say, when the app last read it, that this package is built on M-VAVE's code?
    func seenStockLoader(_ sha256: String) -> Bool {
        (UserDefaults.standard.stringArray(forKey: Self.stockLoaderKey) ?? []).contains(sha256)
    }

    /// What the list last said of this package when the app read it, or unknown.
    func seenChip(_ sha256: String) -> ChipSupport {
        guard let v = (UserDefaults.standard.dictionary(forKey: Self.chipKey) as? [String: String])?[sha256],
              let c = ChipSupport(rawValue: v), c == .new || c == .any || c == .old else { return .unknown }
        return c
    }

    private func noteOfficial(_ sha256: String) {
        var all = UserDefaults.standard.stringArray(forKey: Self.officialKey) ?? []
        guard !all.contains(sha256) else { return }
        all.append(sha256)
        UserDefaults.standard.set(all, forKey: Self.officialKey)
    }

    /// The newest official package on the phone: one fetched from M-VAVE, never another file that only looks official
    /// (every package installed is kept here, files and custom firmwares too).
    func newestCachedOfficial() -> FWSCPackage? {
        var best: FWSCPackage?
        for u in cachedFiles() where u.lastPathComponent.hasPrefix("FM-1_0") {
            // below V15 such a number can be a custom firmware's: Bubba is FM-1_003
            if let data = try? Data(contentsOf: u), let p = try? FWSCPackage(data: data), p.isOfficial, p.product >= FWSCPackage.stockV15Product,
               isFetchedOfficial(p.sha256) {
                if best == nil || p.product > best!.product { best = p }
            }
        }
        return best
    }

    // MARK: The phone

    /// Keeps a package under its identity and hash, whatever its source (a file, M-VAVE, a maker's release).
    /// Throws when the phone cannot store it: an install about to enter the loader needs this to have worked, or an
    /// interrupted update has no package to resume from.
    @discardableResult
    func keep(_ p: FWSCPackage) throws -> URL {
        if let why = withdrawnReason(p.sha256) { throw FM1Error.package(why + " It was not stored.") }
        let url = Paths.packages.appendingPathComponent("\(p.product)-\(p.sha256.prefix(8)).fwsc")
        // A file already under that name may be a truncated earlier write: only its own bytes may vouch for it,
        // because this is the file a resume looks up by hash later. Anything else is replaced.
        if let there = try? Data(contentsOf: url), FWSCPackage.sha256Hex(there) == p.sha256 { return url }
        do {
            try Data(p.bytes).write(to: url, options: .atomic)
            cacheChanged()
        } catch {
            throw FM1Error.package("The package could not be stored on the phone (\(error.localizedDescription)). Free some space and try again.")
        }
        return url
    }

    /// A package with this identity anywhere on the phone: the package cache, or inside an earlier backup.
    /// With `sha256` given, only that exact build counts.
    func localPackage(product: String, sha256: String? = nil) -> FWSCPackage? {
        var urls = cachedFiles()
        if let snaps = try? FileManager.default.contentsOfDirectory(at: Paths.snapshots, includingPropertiesForKeys: nil) {
            for d in snaps { urls.append(d.appendingPathComponent("package.fwsc")) }
        }
        for u in urls {
            guard let h = FileHandle(forReadingAtPath: u.path) else { continue }   // a withdrawn one is skipped below
            let head = (try? h.read(upToCount: FWSCPackage.blocks * FWSCPackage.blockSize)) ?? nil
            try? h.close()
            guard let head = head, head.count == FWSCPackage.blocks * FWSCPackage.blockSize, FWSCPackage.productOf([UInt8](head)) == product else { continue }
            if let data = try? Data(contentsOf: u), let p = try? FWSCPackage(data: data), p.product == product,
               sha256 == nil || p.sha256 == sha256, withdrawnReason(p.sha256) == nil { return p }
        }
        return nil
    }

    // MARK: The makers' GitHub releases

    private struct Release: Decodable {
        struct Asset: Decodable { let name: String; let browser_download_url: String; let size: Int }
        let tag_name: String
        let assets: [Asset]
    }

    /// Does this release tag or file name carry exactly this version? 2.8 is not 2.8.4.
    static func carries(version: String, _ text: String) -> Bool {
        let pattern = "(?<![0-9.])" + NSRegularExpression.escapedPattern(for: version) + "(?![0-9]|\\.[0-9])"
        return text.range(of: pattern, options: .regularExpression) != nil
    }

    /// Is this file of that release this version? A whole number can be part of any name ("sid1-1.0.0.fwsc",
    /// "zen-1-1.2.fwsc"), so it has to end the release's tag: "v39", "quest-39".
    static func isVersion(_ version: String, tag: String, asset: String) -> Bool {
        if !version.contains(".") {
            let pattern = "(?:^|[^0-9A-Za-z.])[vV]?" + NSRegularExpression.escapedPattern(for: version) + "$"
            return tag.range(of: pattern, options: .regularExpression) != nil
        }
        return carries(version: version, tag) || carries(version: version, asset)
    }

    /// The one build found of a version. Two different ones, like ChoralRoot's standard and 1-core packages, report the
    /// same identity, and only the user knows which was on the device.
    static func theOnlyBuild(of found: [FWSCPackage]) -> FWSCPackage? {
        guard let first = found.first, found.allSatisfy({ $0.sha256 == first.sha256 }) else { return nil }
        return first
    }

    /// The release package that reports `product`, among the latest releases of the candidates' repositories; with
    /// `version`, only that version, further back, and only if there is one build of it. `onStatus` names what is being
    /// tried, for the progress sheet.
    func releasePackage(product: String, candidates: [Firmware], version: String? = nil, onStatus: @escaping (String) -> Void) async -> ReleaseSearch {
        var skip = ReleaseSearch.none
        for f in candidates {
            guard f.isShared, let repo = f.repo, Firmware.isRepoName(repo), !isUnsharedRepo(repo) else { continue }   // never fetch what is not shared
            onStatus("Checking \(f.name)'s releases on GitHub…")
            guard let listURL = ListAPI.releases(repo: repo, count: version == nil ? 4 : 30) else { continue }
            var req = URLRequest(url: listURL)
            req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            req.setValue(ListAPI.userAgent, forHTTPHeaderField: "User-Agent")
            req.timeoutInterval = 20
            guard let (data, resp) = try? await URLSession.shared.data(for: req),
                  (resp as? HTTPURLResponse)?.statusCode == 200,
                  let releases = try? JSONDecoder().decode([Release].self, from: data) else { continue }
            // the FM-1 packages, the plain build before SMK-37 variants, newest release first
            var assets: [(String, Release.Asset)] = []
            for r in releases {
                let fw = r.assets.filter { $0.name.lowercased().hasSuffix(".fwsc") && $0.size > 100_000 && $0.size < 4_000_000 }
                    .filter { a in version.map { PackageStore.isVersion($0, tag: r.tag_name, asset: a.name) } ?? true }
                    .sorted { ($0.name.lowercased().contains("smk") ? 1 : 0) < ($1.name.lowercased().contains("smk") ? 1 : 0) }
                for a in fw { assets.append((r.tag_name, a)) }
            }
            var ofThatVersion: [FWSCPackage] = []
            var sawAll = assets.count <= 8
            for (tag, a) in assets.prefix(8) {
                guard let url = URL(string: a.browser_download_url) else { continue }
                onStatus("Trying \(f.name) \(tag): \(a.name)…")
                guard let data = try? await download(url, expectedSize: a.size, exactSize: a.size, onProgress: nil),
                      let p = try? FWSCPackage(data: data) else {
                    sawAll = false   // a build not seen may be another of that version
                    continue
                }
                if p.product == product {
                    let withdrawnBuild = withdrawnReason(p.sha256) != nil
                    if withdrawnBuild || isUnsharedHash(p.sha256) {
                        onStatus(withdrawnBuild ? "A package of \(f.name) was withdrawn from the list: not saved."
                                                : "A package of \(f.name) is not offered for sharing: not saved.")
                        if withdrawnBuild { skip = .skippedWithdrawn } else if skip == .none { skip = .skippedUnshared }
                        sawAll = false   // a build not taken may be another of that version
                        continue   // not kept, so no later lookup can take it for the user's own copy
                    }
                    if version != nil {
                        ofThatVersion.append(p)
                        continue
                    }
                    try? keep(p)
                    return .found(p)
                }
            }
            if sawAll, let p = PackageStore.theOnlyBuild(of: ofThatVersion) {
                try? keep(p)
                return .found(p)
            }
        }
        return skip
    }

    /// What a search of the makers' releases came to. A skip says a package with the identity was passed over.
    enum ReleaseSearch: Equatable {
        case found(FWSCPackage)
        case skippedWithdrawn, skippedUnshared, none

        static func == (a: ReleaseSearch, b: ReleaseSearch) -> Bool {
            switch (a, b) {
            case (.found(let x), .found(let y)): return x.sha256 == y.sha256
            case (.skippedWithdrawn, .skippedWithdrawn), (.skippedUnshared, .skippedUnshared), (.none, .none): return true
            default: return false
            }
        }
    }

    // MARK: Plumbing

    /// The largest .fwsc that can still be a plausible FM-1 package (they are about 0.7 MB). A body that passes this
    /// is refused, so a broken or hostile endpoint cannot fill the phone's memory until the app is killed.
    static let maxPackageBytes = 4_000_000

    /// Streams a package into memory under a hard ceiling. `exactSize` is the size the list (or a GitHub
    /// release) states for this asset: when it is given, the body has to match it to the byte, before anything is
    /// parsed or kept. `expectedSize` is only the progress bar's estimate for when the server announces no length.
    /// `sameHost`: the file must come from the host asked, over HTTPS, wherever a redirect points.
    /// `accept`: the Accept header; GitHub's API sends a release file itself for application/octet-stream.
    private func download(_ url: URL, expectedSize: Int, exactSize: Int? = nil,
                          maxBytes: Int = PackageStore.maxPackageBytes, sameHost: Bool = false, accept: String? = nil,
                          onProgress: ((Double) -> Void)?) async throws -> Data {
        if let exact = exactSize, exact <= 0 || exact > maxBytes {
            throw FM1Error.package("This package is listed as \(exact) bytes, which cannot be an FM-1 package. Nothing was downloaded.")
        }
        var req = URLRequest(url: url)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.timeoutInterval = 60
        req.setValue(ListAPI.userAgent, forHTTPHeaderField: "User-Agent")
        if let accept { req.setValue(accept, forHTTPHeaderField: "Accept") }
        let (bytes, resp) = try await URLSession.shared.bytes(for: req)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw FM1Error.package(Self.httpProblem((resp as? HTTPURLResponse)?.statusCode ?? 0, what: "The package could not be downloaded"))
        }
        if sameHost, http.url?.host != url.host || http.url?.scheme != "https" {
            throw FM1Error.package("The download was sent on to another server (\(http.url?.host ?? "unknown")): nothing was kept.")
        }
        // what the server says it will send, refused before the first byte is kept
        let announced = http.expectedContentLength > 0 ? Int(http.expectedContentLength) : nil
        if let n = announced, n > maxBytes {
            throw FM1Error.package("The server offers \(n) bytes for a package; this app accepts at most \(maxBytes). Nothing was downloaded.")
        }
        if let exact = exactSize, let n = announced, n != exact {
            throw FM1Error.package("The server offers \(n) bytes, the list says \(exact). Nothing was downloaded.")
        }
        let total = announced ?? exactSize ?? expectedSize
        var data = Data()
        data.reserveCapacity(min(max(total, 0), maxBytes))
        var last = 0
        for try await b in bytes {
            data.append(b)
            if data.count > maxBytes {
                throw FM1Error.package("The download passed \(maxBytes) bytes without ending, so it is not an FM-1 package. It was stopped.")
            }
            if total > 0, data.count - last >= 16384 {
                last = data.count
                onProgress?(min(1, Double(data.count) / Double(total)))
            }
        }
        if let exact = exactSize, data.count != exact {
            throw FM1Error.package("The package is \(data.count) bytes, the list says \(exact). Nothing was kept.")
        }
        onProgress?(1)
        return data
    }

    /// What a failed request means to the user. GitHub allows 60 requests an hour from one network without an account.
    /// `code` 0: no HTTP answer; -1: an answer the app could not read.
    static func httpProblem(_ code: Int, what: String) -> String {
        switch code {
        case 403, 429: return "\(what): the server limits requests from this network for now (HTTP \(code)). Try again in an hour."
        case 404: return "\(what): it is no longer there (HTTP 404)."
        case 0: return "\(what). Check the connection and try again."
        case -1: return "\(what): its answer could not be read."
        default: return "\(what) (HTTP \(code))."
        }
    }

    func cachedFiles() -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: Paths.packages, includingPropertiesForKeys: [.fileSizeKey])) ?? [])
            .filter { $0.pathExtension == "fwsc" }
    }

    func cacheSize() -> Int64 { Paths.size(of: Paths.packages) }

    /// m-vave.com's last answer, which the device layer keeps: when, and which identity.
    static let officialCheckedAtKey = "officialCheckedAt"
    static let officialCheckedProductKey = "officialCheckedProduct"

    func clearCache() {
        for u in cachedFiles() { try? FileManager.default.removeItem(at: u) }
        cacheChanged()
        // that answer's file is gone with them: the next check must not be skipped
        UserDefaults.standard.removeObject(forKey: Self.officialCheckedAtKey)
        UserDefaults.standard.removeObject(forKey: Self.officialCheckedProductKey)
    }
}
