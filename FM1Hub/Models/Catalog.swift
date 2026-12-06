import Foundation

/// One firmware of the hub's catalogue (catalog.json "firmwares").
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
    /// The GitHub id of the release file the hub took the package from, then its date: "707958195 2026-11-04T02:36:31Z".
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
    /// Which flash chips it works on, as the hub reads it from the package: "new", "any" or "old".
    let chip: String?

    struct HID: Codable, Hashable {
        let keyboard: Bool?
        let mouse: Bool?
        var kinds: [String] { [(keyboard == true ? "keyboard" : nil), (mouse == true ? "mouse" : nil)].compactMap { $0 } }
    }

    enum CodingKeys: String, CodingKey {
        case id, name, author, version, what, kind, ambient, vintage, beta, pkg, product, size, sha256, ident, repo, site, source,
             release, asset, editor, play, cheat, talk, install, loader, lic, tag, date, added, published, stars, installs, hid, chip
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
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
        sha256 = try c.decodeIfPresent(String.self, forKey: .sha256) ?? ""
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
    }

    /// Which flash chips this package works on. The hub's catalogue lists only each firmware's newest version, so this
    /// is for this very package (by its SHA-256), not for other versions of the firmware.
    var chipSupport: ChipSupport { ChipSupport(catalogValue: chip) }

    /// The kinds a filter can tick: the type(s), plus "ambient" and "vintage" when they hold.
    var allKinds: [String] { kinds + (ambient ? ["ambient"] : []) + (vintage ? ["vintage"] : []) }
    var isDevOnly: Bool { allKinds == ["dev"] }
    /// Installed by its own installer, not by the hub's protocol (the package alone is not all of it).
    var needsOwnInstaller: Bool { install != nil && !(install ?? "").isEmpty }
    /// Written by M-VAVE's own loader (a firmware built on the official V15).
    var usesStockLoader: Bool { loader == "mvave" }
    var imageURL: URL { HubAPI.url("img/\(id).png") }

    /// Where the app downloads this package, in the order it tries them: from its maker's GitHub release, never from
    /// the hub, whose terms for apps ask that (thefirmwarehub.com/kb/#catalog). A full download link first, as GitHub's
    /// API allows only 60 requests an hour from one network; then the release file by its id; then the release's .fwsc
    /// of the listed size. The SHA-256 the hub lists is checked whatever the source.
    var makerDownloads: [MakerDownload] {
        var out: [MakerDownload] = []
        if let u = URL(string: pkg), u.scheme == "https", u.host?.lowercased() == "github.com", u.path.contains("/releases/download/") {
            out.append(.direct(u))
        }
        let page = Firmware.gitHubRelease(release)
        if let id = assetID, let r = page?.repo ?? repo, Firmware.isRepoName(r) {
            out.append(.asset(HubAPI.gitHubAsset(repo: r, id: id)))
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

    /// "owner/name", as GitHub allows it.
    static func isRepoName(_ s: String) -> Bool {
        s.range(of: "^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$", options: .regularExpression) != nil && !s.contains("..")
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
    var licenseText: String { lic ?? "GPL-3.0" }
    /// The number after "FM-1_", as text.
    var productDigits: Substring { product.split(separator: "_").last ?? "" }
    var searchText: String { [name, author, what, version, kinds.joined(separator: " "), product].joined(separator: " ").lowercased() }

    /// The "ident" pattern of a firmware that says nothing about the identities it reports.
    static let anyIdentity = "FM-1_\\d{3,8}"

    /// The firmware a device's own words name, among those sharing its identity. Only name and version together count:
    /// a firmware built on another can keep that one's name with its own base version ("SLOOP 2.4.1"). What the hub adds
    /// after a dash is not in the firmware's words: the hub's MYCELIUM 1.0-test says "MYCELIUM 1.0".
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

/// M-VAVE's official V15 as the hub lists it (catalog.json "stock"). The app downloads it from M-VAVE's own repository
/// (`HubAPI.stockV15`), and accepts only the exact file.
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

/// Where a catalogue package comes from (`Firmware.makerDownload`).
enum MakerDownload: Equatable {
    /// The release file the hub names by its GitHub id.
    case asset(URL)
    /// A file on a GitHub release, named in full by the catalogue.
    case direct(URL)
    /// A GitHub release the catalogue names by its tag only: the package is its .fwsc of the listed size and SHA-256.
    case release(repo: String, tag: String)
    /// No GitHub release the app can read: its maker's page has it.
    case none
}

struct Creator: Codable, Hashable {
    let login: String?
    let avatar: String?
    let youtube: String?
}

struct Catalog: Codable {
    let updated: String?
    let firmwares: [Firmware]
    let stock: StockFirmware?
    let creators: [String: Creator]?
}

enum HubAPI {
    static let base = URL(string: "https://thefirmwarehub.com/")!
    static let catalog = URL(string: "https://thefirmwarehub.com/catalog.json")!

    /// Did this answer come from the hub, and not from a page the network put in between?
    static func isHub(_ url: URL?) -> Bool {
        guard let h = url?.host?.lowercased() else { return false }
        return h == "thefirmwarehub.com" || h.hasSuffix(".thefirmwarehub.com")
    }
    static let site = URL(string: "https://thefirmwarehub.com/")!
    static let knowledgeBase = URL(string: "https://thefirmwarehub.com/kb/")!
    static let creatorsPage = URL(string: "https://thefirmwarehub.com/creators/")!
    static let submit = URL(string: "https://thefirmwarehub.com/submit/")!
    /// Getting a stuck FM-1 back from a computer, and how to read its flash chip there.
    static let rescue = URL(string: "https://thefirmwarehub.com/tools/rescue/")!
    static let stockDownload = URL(string: "https://www.m-vave.com/download")!
    /// M-VAVE's current official FM-1 firmware, the file behind "PC Firmware > FM-1" on m-vave.com/download.
    static let officialLatest = URL(string: "https://yms-file-store.oss-cn-hongkong.aliyuncs.com/software/firmware/FM-1.fwsc")!
    static let officialNotes = URL(string: "https://yms-file-store.oss-cn-hongkong.aliyuncs.com/software/releaseNote/firmware/FM-1.txt")!
    static func releases(repo: String, count: Int = 4) -> URL { URL(string: "https://api.github.com/repos/\(repo)/releases?per_page=\(count)")! }
    /// A release file by its id; asked with Accept: application/octet-stream, GitHub sends the file itself.
    static func gitHubAsset(repo: String, id: String) -> URL { URL(string: "https://api.github.com/repos/\(repo)/releases/assets/\(id)")! }
    static func gitHubRelease(repo: String, tag: String) -> URL { URL(string: "https://api.github.com/repos/\(repo)/releases/tags/\(pathSegment(tag))")! }
    /// M-VAVE's V15 where M-VAVE publish it (m-vave/fm1_open, Apache-2.0), at the commit the hub names as its source.
    static let stockV15 = URL(string: "https://raw.githubusercontent.com/m-vave/fm1_open/b178ac43c25f010c60a878056fb5331fe693fd62/sdk/firmware/FM-1_015.fwsc")!
    static let appRepository = URL(string: "https://github.com/debreczi/fm1firmwarehost")!

    /// Who asks: sent with the list, the package and the release requests (not with pictures). The hub's terms ask apps
    /// to say who they are.
    static let userAgent: String = {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "FM1Hub-iOS/\(version) (build \(build); +https://github.com/debreczi/fm1firmwarehost)"
    }()

    /// The credit The Firmware Hub asks for wherever its list is shown, its licence, and what this app changes.
    static let credit = "Firmware list: The Firmware Hub – thefirmwarehub.com"
    static let listLicence = URL(string: "https://creativecommons.org/licenses/by/4.0/")!
    static let listChanges = "Changes: this app's own layout, search, filters and safety labels."

    /// A path segment with everything but letters, digits and -._~ percent-encoded (a tag can hold a slash or a +).
    static func pathSegment(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")) ?? s
    }

    static func url(_ path: String) -> URL {
        if let u = URL(string: path), u.scheme != nil { return u }
        let p = path.hasPrefix("/") ? String(path.dropFirst()) : path
        return URL(string: p, relativeTo: base)?.absoluteURL ?? base
    }
}

/// The filter groups, as the hub lays them out.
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
    case installs, newest, added, name, stars
    var id: String { rawValue }
    var label: String {
        switch self {
        case .installs: return "Most installed"
        case .newest: return "Newest release"
        case .added: return "Recently added"
        case .name: return "Name"
        case .stars: return "GitHub stars"
        }
    }
}
