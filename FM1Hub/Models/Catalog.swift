import CryptoKit
import Foundation

/// One entry of the signed firmware list ("firmwares").
struct Firmware: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let author: String
    let version: String
    let what: String
    let kinds: [String]
    let ambient: Bool
    let vintage: Bool
    let beta: Bool
    let pkg: String
    let product: String
    let size: Int
    let sha256: String
    let ident: String?
    let repo: String?
    let site: String?
    let source: String?
    let release: String?
    /// The GitHub id of the release file the package is, then its date: "707958195 2026-11-04T02:36:31Z".
    let asset: String?
    let editor: String?
    let play: String?
    let cheat: String?
    let talk: String?
    let install: String?
    let loader: String?
    let lic: String?
    let tag: String?
    let date: String?
    let added: String?
    let published: String?
    let stars: Int?
    let installs: Int?
    let hid: HID?
    /// Which flash chips it works on, as read from the package: "new", "any" or "old".
    let chip: String?
    /// false: not offered for sharing. The app then shows the maker's page only. Absent means true.
    let share: Bool
    /// Its picture, relative to the list's folder ("img/<id>.webp").
    let img: String?

    struct HID: Codable, Hashable {
        let keyboard: Bool?
        let mouse: Bool?
        var kinds: [String] { [(keyboard == true ? "keyboard" : nil), (mouse == true ? "mouse" : nil)].compactMap { $0 } }
    }

    enum CodingKeys: String, CodingKey {
        case id, name, author, version, what, kind, ambient, vintage, beta, pkg, product, size, sha256, ident, repo, site, source,
             release, asset, editor, play, cheat, talk, install, loader, lic, tag, date, added, published, stars, installs, hid, chip, share, img
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        guard Firmware.isSafeID(id) else { throw DecodingError.dataCorruptedError(forKey: .id, in: c, debugDescription: "not a usable id") }
        name = try c.decode(String.self, forKey: .name)
        author = try c.decodeIfPresent(String.self, forKey: .author) ?? ""
        version = try c.decodeIfPresent(String.self, forKey: .version) ?? ""
        what = try c.decodeIfPresent(String.self, forKey: .what) ?? ""
        if let one = try? c.decode(String.self, forKey: .kind) { kinds = [one] }
        else { kinds = (try? c.decode([String].self, forKey: .kind)) ?? ["other"] }
        ambient = (try? c.decode(Bool.self, forKey: .ambient)) ?? false
        vintage = (try? c.decode(Bool.self, forKey: .vintage)) ?? false
        beta = (try? c.decode(Bool.self, forKey: .beta)) ?? false
        pkg = try c.decodeIfPresent(String.self, forKey: .pkg) ?? ""
        product = try c.decodeIfPresent(String.self, forKey: .product) ?? ""
        size = (try? c.decode(Int.self, forKey: .size)) ?? 0
        sha256 = (try c.decodeIfPresent(String.self, forKey: .sha256) ?? "").lowercased()
        ident = try? c.decodeIfPresent(String.self, forKey: .ident)
        repo = try? c.decodeIfPresent(String.self, forKey: .repo)
        site = try? c.decodeIfPresent(String.self, forKey: .site)
        source = try? c.decodeIfPresent(String.self, forKey: .source)
        release = try? c.decodeIfPresent(String.self, forKey: .release)
        asset = try? c.decodeIfPresent(String.self, forKey: .asset)
        editor = try? c.decodeIfPresent(String.self, forKey: .editor)
        play = try? c.decodeIfPresent(String.self, forKey: .play)
        cheat = try? c.decodeIfPresent(String.self, forKey: .cheat)
        talk = try? c.decodeIfPresent(String.self, forKey: .talk)
        install = try? c.decodeIfPresent(String.self, forKey: .install)
        loader = try? c.decodeIfPresent(String.self, forKey: .loader)
        lic = try? c.decodeIfPresent(String.self, forKey: .lic)
        tag = try? c.decodeIfPresent(String.self, forKey: .tag)
        date = try? c.decodeIfPresent(String.self, forKey: .date)
        added = try? c.decodeIfPresent(String.self, forKey: .added)
        published = try? c.decodeIfPresent(String.self, forKey: .published)
        stars = try? c.decodeIfPresent(Int.self, forKey: .stars)
        installs = try? c.decodeIfPresent(Int.self, forKey: .installs)
        hid = try? c.decodeIfPresent(HID.self, forKey: .hid)
        chip = try? c.decodeIfPresent(String.self, forKey: .chip)
        // absent: shared. Present but not a Bool, null included: not shared (a restriction fails closed)
        if c.contains(.share) {
            share = (try? c.decode(Bool.self, forKey: .share)) ?? false
        } else {
            share = true
        }
        img = try? c.decodeIfPresent(String.self, forKey: .img)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id); try c.encode(name, forKey: .name); try c.encode(author, forKey: .author)
        try c.encode(version, forKey: .version); try c.encode(what, forKey: .what); try c.encode(kinds, forKey: .kind)
        try c.encode(ambient, forKey: .ambient); try c.encode(vintage, forKey: .vintage); try c.encode(beta, forKey: .beta)
        try c.encode(pkg, forKey: .pkg); try c.encode(product, forKey: .product); try c.encode(size, forKey: .size)
        try c.encode(sha256, forKey: .sha256)
        try c.encodeIfPresent(ident, forKey: .ident); try c.encodeIfPresent(repo, forKey: .repo); try c.encodeIfPresent(site, forKey: .site)
        try c.encodeIfPresent(source, forKey: .source); try c.encodeIfPresent(release, forKey: .release); try c.encodeIfPresent(asset, forKey: .asset)
        try c.encodeIfPresent(editor, forKey: .editor)
        try c.encodeIfPresent(play, forKey: .play); try c.encodeIfPresent(cheat, forKey: .cheat); try c.encodeIfPresent(talk, forKey: .talk)
        try c.encodeIfPresent(install, forKey: .install); try c.encodeIfPresent(loader, forKey: .loader); try c.encodeIfPresent(lic, forKey: .lic)
        try c.encodeIfPresent(tag, forKey: .tag); try c.encodeIfPresent(date, forKey: .date); try c.encodeIfPresent(added, forKey: .added)
        try c.encodeIfPresent(published, forKey: .published); try c.encodeIfPresent(stars, forKey: .stars); try c.encodeIfPresent(installs, forKey: .installs)
        try c.encodeIfPresent(hid, forKey: .hid); try c.encodeIfPresent(chip, forKey: .chip)
        try c.encode(share, forKey: .share); try c.encodeIfPresent(img, forKey: .img)
    }

    /// Which flash chips this package works on. The list carries only each firmware's newest version, so this
    /// is for this very package (by its SHA-256), not for other versions of the firmware.
    var chipSupport: ChipSupport { ChipSupport(catalogValue: chip) }

    /// The kinds a filter can tick: the type(s), plus "ambient" and "vintage" when they hold.
    var allKinds: [String] { kinds + (ambient ? ["ambient"] : []) + (vintage ? ["vintage"] : []) }
    var isDevOnly: Bool { allKinds == ["dev"] }
    /// Installed by its own installer, not by this app's protocol (the package alone is not all of it).
    var needsOwnInstaller: Bool { install != nil && !(install ?? "").isEmpty }
    /// Written by M-VAVE's own loader (a firmware built on the official V15).
    var usesStockLoader: Bool { loader == "mvave" }
    /// Its picture: `img` resolved against the list's folder, on the list's own host. None without one.
    var imageURL: URL? {
        guard let img, !img.isEmpty, !img.hasPrefix("/"), !img.contains(":"), !img.contains("\\"), !img.contains("?"), !img.contains("#") else { return nil }
        let lower = img.lowercased()
        guard !lower.contains("%2f"), !lower.contains("%5c"), !lower.contains("%2e") else { return nil }
        guard !img.split(separator: "/", omittingEmptySubsequences: false).contains(where: { $0 == ".." || $0 == "." || $0.isEmpty }) else { return nil }
        guard let u = URL(string: img, relativeTo: ListAPI.listBase)?.absoluteURL,
              u.scheme == "https", u.host?.lowercased() == ListAPI.listBase.host, u.port == nil, u.user == nil, u.password == nil,
              u.path.hasPrefix(ListAPI.listBase.path), u.path.count > ListAPI.listBase.path.count else { return nil }
        return u
    }

    /// Where the app downloads this package, in the order it tries them: from its maker's GitHub release. A full
    /// download link first, as GitHub's API allows only 60 requests an hour from one network; then the release file by
    /// its id; then the release's .fwsc of the listed size. The listed SHA-256 is checked whatever the source. None
    /// when it is not offered for sharing.
    var makerDownloads: [MakerDownload] {
        guard share else { return [] }
        var out: [MakerDownload] = []
        if let u = URL(string: pkg), u.scheme == "https", u.host?.lowercased() == "github.com",
           u.pathComponents.count >= 7, u.pathComponents[3] == "releases", u.pathComponents[4] == "download" {
            out.append(.direct(u))
        }
        let page = Firmware.gitHubRelease(release)
        if let id = assetID, let r = page?.repo ?? repo, Firmware.isRepoName(r) {
            if let u = ListAPI.gitHubAsset(repo: r, id: id) { out.append(.asset(u)) }
        }
        if let page, let tag = page.tag { out.append(.release(repo: page.repo, tag: tag)) }
        return out
    }

    /// The first place the app tries, or none.
    var makerDownload: MakerDownload { makerDownloads.first ?? .none }

    /// Can the app download this package from its maker?
    var hasMakerDownload: Bool { !makerDownloads.isEmpty }

    /// The firmware's GitHub repository.
    var repoURL: URL? {
        guard let r = repo, Firmware.isRepoName(r) else { return nil }
        return URL(string: "https://github.com/\(r)")
    }

    /// The sentence for an entry that is not offered for sharing; it points to the maker's page only when `makerPage` (the link the view shows) exists.
    var notSharedText: String {
        var t = "\(name) is not offered for sharing here."
        if makerPage != nil { t += " Get it from the maker's page." }
        return t
    }

    /// Every GitHub repository this entry points at: `repo`, its release page, and a GitHub download link in `pkg`.
    var repoNames: [String] {
        var out: [String] = []
        if let r = repo, Firmware.isRepoName(r) { out.append(r) }
        if let r = Firmware.gitHubRelease(release)?.repo { out.append(r) }
        if let u = URL(string: pkg), u.scheme == "https", u.host?.lowercased() == "github.com",
           u.pathComponents.count >= 5, u.pathComponents[3] == "releases", u.pathComponents[4] == "download" {
            let r = u.pathComponents[1] + "/" + u.pathComponents[2]
            if Firmware.isRepoName(r) { out.append(r) }
        }
        return out
    }

    /// Where its maker offers it: its own installer, its release, its site or its repository.
    var makerPage: URL? {
        for s in [install, release, site] {
            if let s, let u = URL(string: s), u.scheme == "https" { return u }
        }
        return repoURL
    }

    /// The release file's GitHub id, the first word of `asset`.
    var assetID: String? {
        guard let first = asset?.split(separator: " ").first, (1...20).contains(first.count), first.allSatisfy(\.isASCII), first.allSatisfy(\.isNumber) else { return nil }
        return String(first)
    }

    /// An entry id that can be a file name part: lowercase letters, digits, ".", "_" and "-", starting with a letter or digit.
    static func isSafeID(_ s: String) -> Bool {
        s.range(of: "^[a-z0-9][a-z0-9._-]*\\z", options: .regularExpression) != nil && !s.contains("..")
    }

    /// "owner/name", as GitHub allows it.
    static func isRepoName(_ s: String) -> Bool {
        s.range(of: "^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+\\z", options: .regularExpression) != nil && !s.contains("..")
    }

    /// The repository and tag of a GitHub release page: https://github.com/owner/name/releases/tag/v1.2.
    static func gitHubRelease(_ page: String?) -> (repo: String, tag: String?)? {
        guard let page, let u = URL(string: page), u.scheme == "https", u.host?.lowercased() == "github.com" else { return nil }
        let parts = u.path.split(separator: "/").map(String.init)
        guard parts.count >= 3, parts[2] == "releases" else { return nil }
        let repo = parts[0] + "/" + parts[1]
        guard isRepoName(repo) else { return nil }
        let tag = parts.count >= 5 && parts[3] == "tag" ? parts[4...].joined(separator: "/") : nil
        return (repo, tag?.isEmpty == true ? nil : tag)
    }
    var sizeText: String { ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file) }
    /// The licence as listed; none stated when it is missing or "none".
    var licenseText: String {
        guard let l = lic?.trimmingCharacters(in: .whitespaces), !l.isEmpty, l.lowercased() != "none" else { return "No licence stated" }
        return l
    }
    /// The number after "FM-1_", as text.
    var productDigits: Substring { product.split(separator: "_").last ?? "" }
    var searchText: String { [name, author, what, version, kinds.joined(separator: " "), product].joined(separator: " ").lowercased() }

    /// The "ident" pattern of a firmware that says nothing about the identities it reports.
    static let anyIdentity = "FM-1_\\d{3,8}"

    /// The firmware a device's own words name, among those sharing its identity. Only name and version together count:
    /// a firmware built on another can keep that one's name with its own base version ("SLOOP 2.4.1"). What the list adds
    /// after a dash is not in the firmware's words: the listed MYCELIUM 1.0-test says "MYCELIUM 1.0".
    static func named(_ reported: String?, among all: [Firmware]) -> Firmware? {
        guard let said = reported.map({ EditorInfo.plain($0).trimmingCharacters(in: .whitespaces).lowercased() }), !said.isEmpty else { return nil }
        let hits = all.filter {
            if EditorInfo.plain("\($0.name) \($0.version)").lowercased() == said { return true }
            guard let version = $0.versionSaid(in: said) else { return false }
            // a version can start with its v here, with no space before it for `plain` to go by
            return EditorInfo.plain(" " + $0.version).dropFirst().lowercased().hasPrefix(version + "-")
        }
        return hits.count == 1 ? hits[0] : nil
    }

    /// The version a device's own words give for this firmware, if they name it: "2.8.3" from "SLOOP 2.8.3".
    func versionSaid(in reported: String?) -> String? {
        let own = EditorInfo.plain(name)
        guard let said = reported.map({ EditorInfo.plain($0).trimmingCharacters(in: .whitespaces) }), said.lowercased().hasPrefix(own.lowercased() + " ") else { return nil }
        let rest = said.dropFirst(own.count + 1)
        return rest.first?.isNumber == true ? String(rest) : nil
    }

    /// Those among the firmwares an identity may be whose name the device said, with any version. Where firmwares have
    /// this identity as their package's, another's range says nothing: WaveLoop, on FM-1_910, says "FELUCCA v1.0.5.2-midi23",
    /// and Felucca's range covers that number.
    static func saidName(_ reported: String?, among all: [Firmware], identity: String) -> [Firmware] {
        let owners = all.filter { $0.product == identity }
        return (owners.isEmpty ? all : owners).filter { $0.versionSaid(in: reported) != nil }
    }

    /// Did the device itself name this very package, on this identity?
    func isNamed(by reported: String?, identity: String) -> Bool {
        product == identity && Firmware.named(reported, among: [self]) != nil
    }

    /// Those sharing an identity, the likeliest first: the one whose name the device used, the one last installed with
    /// this app, then the most installed.
    static func likeliestFirst(_ all: [Firmware], identity: String, reported: String?, lastInstalled: String?) -> [Firmware] {
        let said = saidName(reported, among: all, identity: identity)
        func rank(_ f: Firmware) -> Int {
            if said.contains(f) { return 0 }
            return f.id == lastInstalled ? 1 : 2
        }
        return all.sorted {
            let (a, b) = (rank($0), rank($1))
            if a != b { return a < b }
            if ($0.installs ?? 0) != ($1.installs ?? 0) { return ($0.installs ?? 0) > ($1.installs ?? 0) }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }
}

/// M-VAVE's official V15 as the list gives it ("stock", when present). The app downloads it from M-VAVE's own repository
/// (`ListAPI.stockV15`), and accepts only the exact file.
struct StockFirmware: Codable, Hashable {
    let pkg: String
    let sha256: String
    let size: Int
    let product: String
    let license: String?
    let notice: String?
    let terms: String?
    let source: String?
}

/// Where a listed package comes from (`Firmware.makerDownload`).
enum MakerDownload: Equatable {
    /// The release file named by its GitHub id.
    case asset(URL)
    /// A file on a GitHub release, named in full by the list.
    case direct(URL)
    /// A GitHub release the list names by its tag only: the package is its .fwsc of the listed size and SHA-256.
    case release(repo: String, tag: String)
    /// No GitHub release the app can read: its maker's page has it.
    case none
}

/// A package found unsafe after it was listed ("revoked").
struct Revoked: Codable, Hashable {
    let sha256: String
    let reason: String?

    enum CodingKeys: String, CodingKey { case sha256, reason }

    init(sha256: String, reason: String?) {
        self.sha256 = sha256
        self.reason = reason
    }

    /// Only a well-formed `sha256` (64 hex digits, stored lowercase) is required; `reason` is read if it is a string.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let sha = try c.decode(String.self, forKey: .sha256).lowercased()   // a revocation matches whatever the case
        guard Catalog.isSHA256(sha) else {
            throw DecodingError.dataCorruptedError(forKey: .sha256, in: c, debugDescription: "not a SHA-256")
        }
        sha256 = sha
        reason = try? c.decodeIfPresent(String.self, forKey: .reason)
    }
}

/// The JSON of the signed list. Everything but `firmwares` can be missing; an entry that can't be read is skipped.
struct Catalog: Decodable {
    let format: Int?
    let seq: Int?
    let generated: String?
    let licence: String?
    let credit: String?
    let updated: String?
    let firmwares: [Firmware]
    let stock: StockFirmware?
    let revoked: [Revoked]?

    enum CodingKeys: String, CodingKey { case format, seq, generated, licence, credit, updated, firmwares, stock, revoked }

    /// One entry that may fail to decode without failing the list.
    private struct Lossy: Decodable {
        let value: Firmware?
        init(from decoder: Decoder) throws { value = try? Firmware(from: decoder) }
    }

    /// One revoked item that may fail to decode without failing the others.
    private struct LossyRevoked: Decodable {
        let value: Revoked?
        init(from decoder: Decoder) throws { value = try? Revoked(from: decoder) }
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        format = try? c.decodeIfPresent(Int.self, forKey: .format)
        seq = try? c.decodeIfPresent(Int.self, forKey: .seq)
        generated = try? c.decodeIfPresent(String.self, forKey: .generated)
        licence = try? c.decodeIfPresent(String.self, forKey: .licence)
        credit = try? c.decodeIfPresent(String.self, forKey: .credit)
        updated = try? c.decodeIfPresent(String.self, forKey: .updated)
        firmwares = try c.decode([Lossy].self, forKey: .firmwares).compactMap(\.value)
        stock = try? c.decodeIfPresent(StockFirmware.self, forKey: .stock)
        // valid items are kept; a `revoked` that is present but not a list (null included) refuses the whole list
        if c.contains(.revoked) {
            guard let items = try? c.decode([LossyRevoked].self, forKey: .revoked) else {
                throw DecodingError.dataCorruptedError(forKey: .revoked, in: c, debugDescription: "revoked is not a list")
            }
            revoked = items.compactMap(\.value)
        } else {
            revoked = nil
        }
    }

    /// Entries with an id, a name, an identity, a package link or hash, and a 64-character lowercase hex SHA-256.
    /// Entries are checked first, then of equal ids the first valid one stays.
    var usable: [Firmware] { select(strict: true) }

    /// The same without the SHA-256 rule (the unsigned path of the tests).
    var listed: [Firmware] { select(strict: false) }

    private func select(strict: Bool) -> [Firmware] {
        var seen = Set<String>()
        return firmwares.filter { f in
            guard Firmware.isSafeID(f.id), !f.name.isEmpty, !f.product.isEmpty, !f.pkg.isEmpty || !f.sha256.isEmpty else { return false }
            if strict && !Catalog.isSHA256(f.sha256) { return false }
            return seen.insert(f.id).inserted
        }
    }

    static func isSHA256(_ s: String) -> Bool {
        s.utf8.count == 64 && s.utf8.allSatisfy { ($0 >= 48 && $0 <= 57) || ($0 >= 97 && $0 <= 102) }
    }
}

/// The signed list file: line 1 is the base64 ed25519 signature over everything after the first newline, which is the JSON.
enum ListFile {
    /// The keys the app accepts, as base64 raw ed25519 public keys. A new key can ship before the old one is retired.
    static let publicKeys = ["1PKPTF7YISifEEsBB701yFsqTv21w7rrZhXJA5u9b5Q="]
    static let supportedFormat = 1

    enum Failure: Error, Equatable {
        /// no first line, or it is not a 64-byte base64 signature
        case malformed
        /// no accepted key signed these bytes
        case badSignature
        /// the JSON is not a list
        case unreadable
        /// a format this version does not know
        case unsupportedFormat
        /// a `seq` below the highest accepted
        case older
        /// signed, with no entry at all
        case empty
        /// signed, with entries but none the app can use
        case noneUsable

        var text: String {
            switch self {
            case .malformed, .badSignature: return "The firmware list could not be verified. The app keeps the last good one."
            case .unreadable: return "The firmware list could not be read. The app keeps the last good one."
            case .unsupportedFormat: return "The firmware list is in a form this version can't read. The app keeps the last good one."
            case .older: return "The firmware list offered is older than the one in use. The app keeps the one in use."
            case .empty: return "The firmware list offered has no firmwares. The app keeps the last good one."
            case .noneUsable: return "The firmware list offered has no usable firmware. The app keeps the last good one."
            }
        }
    }

    /// The JSON bytes, when one of `keys` signed them.
    static func verified(_ file: Data, keys: [String]) throws -> Data {
        guard let newline = file.firstIndex(of: 0x0A) else { throw Failure.malformed }
        let first = String(decoding: file[file.startIndex..<newline], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let signature = Data(base64Encoded: first), signature.count == 64 else { throw Failure.malformed }
        let body = Data(file[file.index(after: newline)...])
        for k in keys {
            guard let raw = Data(base64Encoded: k), let key = try? Curve25519.Signing.PublicKey(rawRepresentation: raw) else { continue }
            if key.isValidSignature(signature, for: body) { return body }
        }
        throw Failure.badSignature
    }

    /// Verifies and decodes a list file. `highestSeq`: the highest `seq` accepted before; a lower one is refused.
    /// `allowEmpty`: return a list with nothing usable too (its `revoked` still counts).
    static func read(_ file: Data, keys: [String] = publicKeys, highestSeq: Int = 0, allowEmpty: Bool = false) throws -> Catalog {
        let json = try verified(file, keys: keys)
        struct Head: Decodable { let format: Int? }
        guard let head = try? JSONDecoder().decode(Head.self, from: json) else { throw Failure.unreadable }
        guard head.format == supportedFormat else { throw Failure.unsupportedFormat }
        guard let list = try? JSONDecoder().decode(Catalog.self, from: json) else { throw Failure.unreadable }
        guard let seq = list.seq else { throw Failure.unreadable }
        guard seq >= highestSeq else { throw Failure.older }
        guard allowEmpty || !list.usable.isEmpty else { throw list.firmwares.isEmpty ? Failure.empty : Failure.noneUsable }
        return list
    }
}

/// When the app reads the list: on launch and coming back to the front when its copy is older than 6 hours, and on pull to refresh.
enum ListRefresh {
    static let maxAge: TimeInterval = 6 * 3600
    /// After a failed or refused read, automatic reads wait this long; pull to refresh does not.
    static let backoff: TimeInterval = 15 * 60

    /// May the app read now? `force`: the user asked. A recent failed read holds automatic reads back, with or without a list.
    static func mayRead(force: Bool, haveList: Bool, fetchedAt: Date?, failedAt: Date?, now: Date) -> Bool {
        if force { return true }
        if let failedAt, now.timeIntervalSince(failedAt) >= 0, now.timeIntervalSince(failedAt) < backoff { return false }
        return !haveList || isStale(fetchedAt, now: now)
    }

    /// No copy, one older than `maxAge`, or a read time in the future (the clock was set back).
    static func isStale(_ fetchedAt: Date?, now: Date) -> Bool {
        guard let fetchedAt else { return true }
        let age = now.timeIntervalSince(fetchedAt)
        return age >= maxAge || age < 0
    }
}

enum ListAPI {
    /// The list's folder: the signed file and the pictures are in it.
    static let listBase = URL(string: "https://torindrax.com/FM1Hub/list/v1/")!
    static let list = URL(string: "https://torindrax.com/FM1Hub/list/v1/firmwares.signed")!
    static let about = URL(string: "https://torindrax.com/FM1Hub/about/")!
    /// Getting a stuck FM-1 back from a computer, and how to read its flash chip there.
    static let rescue = URL(string: "https://torindrax.com/FM1Hub/rescue/")!
    static let stockDownload = URL(string: "https://www.m-vave.com/download")!
    /// M-VAVE's current official FM-1 firmware, the file behind "PC Firmware > FM-1" on m-vave.com/download.
    static let officialLatest = URL(string: "https://yms-file-store.oss-cn-hongkong.aliyuncs.com/software/firmware/FM-1.fwsc")!
    static let officialNotes = URL(string: "https://yms-file-store.oss-cn-hongkong.aliyuncs.com/software/releaseNote/firmware/FM-1.txt")!
    static func releases(repo: String, count: Int = 4) -> URL? { Firmware.isRepoName(repo) ? URL(string: "https://api.github.com/repos/\(repo)/releases?per_page=\(count)") : nil }
    /// A release file by its id; asked with Accept: application/octet-stream, GitHub sends the file itself.
    static func gitHubAsset(repo: String, id: String) -> URL? { Firmware.isRepoName(repo) ? URL(string: "https://api.github.com/repos/\(repo)/releases/assets/\(id)") : nil }
    static func gitHubRelease(repo: String, tag: String) -> URL? { Firmware.isRepoName(repo) ? URL(string: "https://api.github.com/repos/\(repo)/releases/tags/\(pathSegment(tag))") : nil }
    /// M-VAVE's V15 where M-VAVE publish it (m-vave/fm1_open, Apache-2.0), at a pinned commit.
    static let stockV15 = URL(string: "https://raw.githubusercontent.com/m-vave/fm1_open/b178ac43c25f010c60a878056fb5331fe693fd62/sdk/firmware/FM-1_015.fwsc")!
    static let appRepository = URL(string: "https://github.com/debreczi/fm1firmwarehost")!

    /// Who asks: sent with the list, the package and the release requests (not with pictures).
    static let userAgent: String = {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "FM1Hub-iOS/\(version) (build \(build); +https://github.com/debreczi/fm1firmwarehost)"
    }()

    /// The credit line, shown wherever the list is shown; it links to `about`.
    static let credit = "Firmware list: FM-1 Hub · CC BY 4.0"

    /// A path segment with everything but letters, digits and -._~ percent-encoded (a tag can hold a slash or a +).
    static func pathSegment(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")) ?? s
    }
}

/// The filter groups.
struct KindGroup: Identifiable {
    let id: String
    let title: String
    let anyMatch: Bool
    let kinds: [(key: String, label: String)]
}

enum Kinds {
    static let groups: [KindGroup] = [
        KindGroup(id: "type", title: "Type", anyMatch: true, kinds: [
            ("synth", "Synths"), ("groove", "Grooveboxes"), ("drums", "Drums & samplers"), ("chords", "Chords"),
            ("tracker", "Trackers"), ("dev", "For devs"), ("other", "Other")]),
        KindGroup(id: "style", title: "Style", anyMatch: true, kinds: [("ambient", "Ambient & drone"), ("vintage", "Vintage")]),
    ]
    static let labels: [String: String] = ["synth": "synth", "groove": "groovebox", "drums": "drums · sampler", "chords": "chords",
                                           "tracker": "tracker", "dev": "for developers", "other": "other", "ambient": "ambient · drone", "vintage": "vintage"]
    static let icons: [String: String] = ["synth": "pianokeys", "groove": "square.grid.3x3.fill", "drums": "circle.grid.2x2.fill", "chords": "music.note.list",
                                          "tracker": "list.number", "dev": "chevron.left.forwardslash.chevron.right", "other": "sparkles", "ambient": "cloud.fill", "vintage": "hourglass"]
    static func label(_ k: String) -> String { labels[k] ?? k }
    static func icon(_ k: String) -> String { icons[k] ?? "tag" }
}

enum SortOrder: String, CaseIterable, Identifiable {
    case newest, added, name, stars
    var id: String { rawValue }
    var label: String {
        switch self {
        case .newest: return "Newest release"
        case .added: return "Recently added"
        case .name: return "Name"
        case .stars: return "GitHub stars"
        }
    }
}
