import CryptoKit
import XCTest
@testable import FM1Hub

/// The signed firmware list: its signature, envelope and entries, where packages come from, and when the list is read.
@MainActor
final class FirmwareListTests: XCTestCase {
    private func firmware(_ fields: String, pkg: String = "fw/x-1.0.fwsc") throws -> Firmware {
        let json = #"{"firmwares":[{"id":"x","name":"X","pkg":"\#(pkg)","product":"FM-1_900","sha256":"ab","size":610000\#(fields)}]}"#
        return try XCTUnwrap(JSONDecoder().decode(Catalog.self, from: Data(json.utf8)).firmwares.first)
    }

    // MARK: Where packages come from

    func testAnAssetIsFetchedFromTheReleasesRepository() throws {
        let f = try firmware(#","repo":"someone/fork","release":"https://github.com/isod89/sloop-fm1/releases/tag/v2.8.5","asset":"707958195 2026-11-04T02:36:31Z""#)
        XCTAssertEqual(f.makerDownload, .asset(URL(string: "https://api.github.com/repos/isod89/sloop-fm1/releases/assets/707958195")!),
                       "the release page names the repository that holds the file")
        XCTAssertTrue(f.hasMakerDownload)
    }

    func testAnAssetWithoutAReleasePageUsesTheRepository() throws {
        let f = try firmware(#","repo":"deadactive/hortator","asset":"707434606 2026-11-03T23:10:21Z""#)
        XCTAssertEqual(f.makerDownload, .asset(URL(string: "https://api.github.com/repos/deadactive/hortator/releases/assets/707434606")!))
    }

    func testABrokenAssetIdIsNotUsed() throws {
        for asset in ["", " 2026-11-04", "12a4 2026", "１２３ 2026", "123456789012345678901 x"] {
            let f = try firmware(#","repo":"a/b","asset":"\#(asset)""#)
            XCTAssertNil(f.assetID, asset)
            XCTAssertEqual(f.makerDownload, .none, asset)
        }
    }

    func testAFullGitHubDownloadLinkIsUsedAsItIs() throws {
        let f = try firmware("", pkg: "https://github.com/Disorientator/fm2000/releases/download/v1.2.0/fm-2000-1.2.0.fwsc")
        XCTAssertEqual(f.pkg, "https://github.com/Disorientator/fm2000/releases/download/v1.2.0/fm-2000-1.2.0.fwsc")
        XCTAssertEqual(f.makerDownload, .direct(URL(string: "https://github.com/Disorientator/fm2000/releases/download/v1.2.0/fm-2000-1.2.0.fwsc")!))
        let elsewhere = try firmware("", pkg: "https://example.com/releases/download/v1/x.fwsc")
        XCTAssertEqual(elsewhere.makerDownload, .none, "only GitHub releases")
        let plain = try firmware("", pkg: "http://github.com/a/b/releases/download/v1/x.fwsc")
        XCTAssertEqual(plain.makerDownload, .none, "only over HTTPS")
        let notARelease = try firmware("", pkg: "https://github.com/a/b/blob/main/releases/download/x.fwsc")
        XCTAssertEqual(notARelease.makerDownload, .none, "only a release download")
    }

    func testEverySourceInTheOrderTheAppTriesThem() throws {
        let f = try firmware(#","repo":"isod89/sloop-fm1","release":"https://github.com/isod89/sloop-fm1/releases/tag/v2.8.5","asset":"707958195 2026-11-04T02:36:31Z""#,
                             pkg: "https://github.com/isod89/sloop-fm1/releases/download/v2.8.5/sloop-2.8.5.fwsc")
        XCTAssertEqual(f.makerDownloads, [
            .direct(URL(string: "https://github.com/isod89/sloop-fm1/releases/download/v2.8.5/sloop-2.8.5.fwsc")!),
            .asset(URL(string: "https://api.github.com/repos/isod89/sloop-fm1/releases/assets/707958195")!),
            .release(repo: "isod89/sloop-fm1", tag: "v2.8.5"),
        ], "a full link first: it costs none of GitHub's 60 API requests an hour")
        XCTAssertEqual(f.makerDownload, f.makerDownloads.first)
        XCTAssertEqual(f.repoURL, URL(string: "https://github.com/isod89/sloop-fm1"))
        XCTAssertNil(try firmware(#","repo":"a/b/c""#).repoURL)
    }

    func testAReleaseNamedByItsTagOnly() throws {
        let f = try firmware(#","repo":"zvenson/dxsloop","release":"https://github.com/zvenson/dxsloop/releases/tag/v4.0.2""#)
        XCTAssertEqual(f.makerDownload, .release(repo: "zvenson/dxsloop", tag: "v4.0.2"))
        XCTAssertEqual(ListAPI.gitHubRelease(repo: "zvenson/dxsloop", tag: "v4.0.2")?.absoluteString,
                       "https://api.github.com/repos/zvenson/dxsloop/releases/tags/v4.0.2")
    }

    func testNoGitHubReleaseMeansNoDownload() throws {
        let web = try firmware(#","repo":"zvenson/zp12","release":"https://zp12.designburgapps.com","site":"https://zp12.designburgapps.com""#)
        XCTAssertEqual(web.makerDownload, .none, "a web page is no release the app can read")
        XCTAssertFalse(web.hasMakerDownload)
        XCTAssertEqual(web.makerPage, URL(string: "https://zp12.designburgapps.com"))
        let bare = try firmware(#","repo":"genkigenki/Vector37""#)
        XCTAssertEqual(bare.makerDownload, .none)
        XCTAssertEqual(bare.makerPage, URL(string: "https://github.com/genkigenki/Vector37"))
        let nothing = try firmware("")
        XCTAssertNil(nothing.makerPage)
    }

    func testTheMakersOwnInstallerComesFirst() throws {
        let f = try firmware(#","install":"https://keremimo.github.io/melodee/","release":"https://github.com/keremimo/melodee/releases/tag/v1.6.1","repo":"keremimo/melodee""#)
        XCTAssertEqual(f.makerPage, URL(string: "https://keremimo.github.io/melodee/"))
    }

    func testReleasePages() {
        XCTAssertEqual(Firmware.gitHubRelease("https://github.com/a/b/releases/tag/v1.0")?.repo, "a/b")
        XCTAssertEqual(Firmware.gitHubRelease("https://github.com/a/b/releases/tag/v1.0")?.tag, "v1.0")
        XCTAssertEqual(Firmware.gitHubRelease("https://github.com/a/b/releases/tag/drum%2Fv1")?.tag, "drum/v1")
        XCTAssertNil(Firmware.gitHubRelease("https://github.com/a/b/releases")?.tag)
        XCTAssertNil(Firmware.gitHubRelease("https://github.com/a/b/tree/main"))
        XCTAssertNil(Firmware.gitHubRelease("https://example.com/a/b/releases/tag/v1"))
        XCTAssertNil(Firmware.gitHubRelease("http://github.com/a/b/releases/tag/v1"))
        XCTAssertNil(Firmware.gitHubRelease(nil))
        XCTAssertTrue(Firmware.isRepoName("isod89/sloop-fm1"))
        XCTAssertTrue(Firmware.isRepoName("Guizmoh/K-WASUB_Firmware_for_FM1"))
        XCTAssertFalse(Firmware.isRepoName("a/b/c"))
        XCTAssertFalse(Firmware.isRepoName("../b"))
        XCTAssertFalse(Firmware.isRepoName("a b/c"))
        XCTAssertEqual(ListAPI.pathSegment("v2.3-rc.1"), "v2.3-rc.1")
        XCTAssertEqual(ListAPI.pathSegment("v1+build/x"), "v1%2Bbuild%2Fx")
    }

    func testV15ComesFromMVAVEsRepository() {
        XCTAssertEqual(ListAPI.stockV15.host, "raw.githubusercontent.com")
        XCTAssertTrue(ListAPI.stockV15.path.hasPrefix("/m-vave/fm1_open/"))
        XCTAssertTrue(ListAPI.stockV15.path.hasSuffix("/FM-1_015.fwsc"))
    }

    func testTheAssetSurvivesTheCache() throws {
        let f = try firmware(#","asset":"707958195 2026-11-04T02:36:31Z""#)
        let back = try JSONDecoder().decode(Firmware.self, from: JSONEncoder().encode(f))
        XCTAssertEqual(back.asset, f.asset)
    }

    // MARK: Signature

    private let key = Curve25519.Signing.PrivateKey()
    private var pub: String { key.publicKey.rawRepresentation.base64EncodedString() }

    /// `firmwares` defaults to one good entry.
    private func json(format: Int = 1, seq: Int = 5, firmwares: String? = nil, extra: String = "") -> String {
        #"{"format":\#(format),"seq":\#(seq),"generated":"2026-12-12T03:15:00Z","licence":"CC BY 4.0","credit":"c","firmwares":[\#(firmwares ?? entry)]\#(extra)}"#
    }

    private func signed(_ json: String, with k: Curve25519.Signing.PrivateKey? = nil) throws -> Data {
        let body = Data(json.utf8)
        let signature = try (k ?? key).signature(for: body)
        return Data((signature.base64EncodedString() + "\n").utf8) + body
    }

    private static let hex = String(repeating: "ab", count: 32)
    private static let hex2 = String(repeating: "cd", count: 32)

    private let entry = #"{"id":"a--b","name":"B","pkg":"https://github.com/a/b/releases/download/v1/b.fwsc","product":"FM-1_900","size":610000,"sha256":"\#(FirmwareListTests.hex)"}"#

    private func failure(_ file: Data, keys: [String], highestSeq: Int = 0) -> ListFile.Failure? {
        do { _ = try ListFile.read(file, keys: keys, highestSeq: highestSeq); return nil }
        catch { return error as? ListFile.Failure }
    }

    func testTheShippedKeyIsARawEd25519Key() throws {
        for k in ListFile.publicKeys {
            let raw = try XCTUnwrap(Data(base64Encoded: k))
            XCTAssertEqual(raw.count, 32)
            XCTAssertNoThrow(try Curve25519.Signing.PublicKey(rawRepresentation: raw))
        }
        XCTAssertTrue(ListFile.publicKeys.contains("1PKPTF7YISifEEsBB701yFsqTv21w7rrZhXJA5u9b5Q="))
    }

    func testAValidSignatureIsAccepted() throws {
        let list = try ListFile.read(try signed(json(firmwares: entry)), keys: [pub])
        XCTAssertEqual(list.seq, 5)
        XCTAssertEqual(list.firmwares.map(\.id), ["a--b"])
        XCTAssertEqual(list.licence, "CC BY 4.0")
        XCTAssertEqual(list.generated, "2026-12-12T03:15:00Z")
    }

    func testAnyListedKeyCounts() throws {
        let other = Curve25519.Signing.PrivateKey().publicKey.rawRepresentation.base64EncodedString()
        XCTAssertNil(failure(try signed(json()), keys: [other, pub]))
        XCTAssertNil(failure(try signed(json()), keys: [pub, "not a key"]), "a key that can't be read is skipped")
    }

    func testAChangedByteIsRejected() throws {
        var file = try signed(json(firmwares: entry))
        file[file.count - 3] ^= 0x01
        XCTAssertEqual(failure(file, keys: [pub]), .badSignature)
        var head = try signed(json(firmwares: entry))
        head[0] = head[0] == UInt8(ascii: "A") ? UInt8(ascii: "B") : UInt8(ascii: "A")
        XCTAssertNotNil(failure(head, keys: [pub]), "a changed signature line")
    }

    func testAnotherKeyIsRejected() throws {
        let file = try signed(json(), with: Curve25519.Signing.PrivateKey())
        XCTAssertEqual(failure(file, keys: [pub]), .badSignature)
        XCTAssertEqual(failure(try signed(json()), keys: []), .badSignature, "no key, no list")
    }

    func testAFileWithoutASignatureLineIsRejected() throws {
        XCTAssertEqual(failure(Data(json().utf8), keys: [pub]), .malformed, "no newline")
        XCTAssertEqual(failure(Data("garbage".utf8), keys: [pub]), .malformed)
        XCTAssertEqual(failure(Data(), keys: [pub]), .malformed)
        XCTAssertEqual(failure(Data("!!!\n{}".utf8), keys: [pub]), .malformed, "not base64")
        let short = Data(repeating: 1, count: 10).base64EncodedString()
        XCTAssertEqual(failure(Data("\(short)\n\(json())".utf8), keys: [pub]), .malformed, "not 64 bytes")
    }

    func testAJSONThatIsNotAListIsRejected() throws {
        XCTAssertEqual(failure(try signed("[1,2]"), keys: [pub]), .unreadable)
        XCTAssertEqual(failure(try signed(#"{"format":1,"seq":1}"#), keys: [pub]), .unreadable, "no firmwares")
    }

    // MARK: Envelope

    func testALowerSeqIsRefused() throws {
        let file = try signed(json(seq: 5))
        XCTAssertEqual(failure(file, keys: [pub], highestSeq: 6), .older)
        XCTAssertNil(failure(file, keys: [pub], highestSeq: 5), "the same file again")
        XCTAssertNil(failure(file, keys: [pub], highestSeq: 4))
    }

    func testAnUnknownFormatIsIgnored() throws {
        XCTAssertEqual(failure(try signed(json(format: 2)), keys: [pub]), .unsupportedFormat)
        XCTAssertEqual(failure(try signed(#"{"format":2,"firmwares":"another shape"}"#), keys: [pub]), .unsupportedFormat)
    }

    func testTheStoreKeepsItsLastGoodList() throws {
        UserDefaults.standard.removeObject(forKey: CatalogStore.seqKey)
        defer {
            UserDefaults.standard.removeObject(forKey: CatalogStore.seqKey)
            UserDefaults.standard.removeObject(forKey: CatalogStore.revokedKey)
            PackageStore.shared.noteUnshared(repos: [], hashes: [])
            PackageStore.shared.noteWithdrawn([])
            UserDefaults.standard.removeObject(forKey: "chipBySHA256")
            UserDefaults.standard.removeObject(forKey: "stockLoaderSHA256s")
        }
        let store = CatalogStore()
        UserDefaults.standard.removeObject(forKey: CatalogStore.seqKey)   // after init, which may load a cached list
        XCTAssertTrue(store.accept(try signed(json(seq: 10)), keys: [pub]))
        XCTAssertEqual(store.firmwares.map(\.id), ["a--b"])
        XCTAssertEqual(UserDefaults.standard.integer(forKey: CatalogStore.seqKey), 0, "kept only once its file is on the phone")
        store.rememberSeq()
        XCTAssertEqual(UserDefaults.standard.integer(forKey: CatalogStore.seqKey), 10)

        XCTAssertFalse(store.accept(try signed(json(seq: 9)), keys: [pub]), "lower seq")
        XCTAssertEqual(store.firmwares.count, 1)
        XCTAssertNotNil(store.error)
        XCTAssertFalse(store.accept(try signed(json(format: 7, seq: 11)), keys: [pub]), "unknown format")
        XCTAssertEqual(store.firmwares.count, 1)
        XCTAssertFalse(store.accept(try signed(json(seq: 12), with: Curve25519.Signing.PrivateKey()), keys: [pub]), "wrong key")
        XCTAssertEqual(store.firmwares.count, 1)
        XCTAssertEqual(UserDefaults.standard.integer(forKey: CatalogStore.seqKey), 10)

        XCTAssertFalse(store.accept(try signed(json(seq: 11, firmwares: "")), keys: [pub]), "signed, but empty")
        XCTAssertEqual(store.firmwares.count, 1)
        XCTAssertTrue(store.accept(try signed(json(seq: 11, firmwares: #"{"id":"c--d","name":"D","pkg":"p","product":"FM-1_901","sha256":"\#(FirmwareListTests.hex2)"}"#)), keys: [pub]))
        XCTAssertEqual(store.firmwares.map(\.id), ["c--d"], "a firmware that is not in the list is not shown")
    }

    func testAnEmptyListIsRefused() throws {
        XCTAssertEqual(failure(try signed(json(firmwares: "")), keys: [pub]), .empty)
        XCTAssertEqual(failure(try signed(json(firmwares: #"{"id":"x","name":"X","product":"","pkg":"p"}"#)), keys: [pub]), .noneUsable, "entries, but none usable")
    }

    func testAnEntryWithoutAWellFormedHashIsSkipped() throws {
        let h = FirmwareListTests.hex
        func e(_ id: String, _ sha: String) -> String { #"{"id":"\#(id)","name":"N","pkg":"p","product":"FM-1_900","sha256":"\#(sha)"}"# }
        let list = try ListFile.read(try signed(json(firmwares: [e("a", ""), e("b", "ab"), e("c", h.uppercased()), e("d", h + "0"), e("ok", h)].joined(separator: ","))), keys: [pub])
        XCTAssertEqual(list.usable.map(\.id), ["c", "ok"], "an upper-case hash is read as lower case")
        XCTAssertEqual(list.usable.last?.sha256, h)
        XCTAssertEqual(failure(try signed(json(firmwares: e("a", "ab"))), keys: [pub]), .noneUsable)
    }

    func testTheTextsSayWhatWentWrong() {
        XCTAssertTrue(ListFile.Failure.badSignature.text.contains("verified"))
        XCTAssertTrue(ListFile.Failure.unreadable.text.contains("read"))
        XCTAssertFalse(ListFile.Failure.unreadable.text.contains("verified"))
    }

    func testAnEmptyListStillWithdrawsWhatItSays() throws {
        UserDefaults.standard.removeObject(forKey: CatalogStore.seqKey)
        defer { UserDefaults.standard.removeObject(forKey: CatalogStore.seqKey); UserDefaults.standard.removeObject(forKey: CatalogStore.revokedKey); PackageStore.shared.noteWithdrawn([]) }
        let store = CatalogStore()
        UserDefaults.standard.removeObject(forKey: CatalogStore.seqKey)
        XCTAssertTrue(store.accept(try signed(json(seq: 3)), keys: [pub]))
        let file = try signed(json(seq: 4, firmwares: "", extra: #","revoked":[{"sha256":"\#(FirmwareListTests.hex)","reason":"chip"}]"#), with: key)
        XCTAssertFalse(store.accept(file, keys: [pub]))
        XCTAssertEqual(store.firmwares.count, 1, "the last good list stays")
        XCTAssertNotNil(PackageStore.shared.withdrawnReason(FirmwareListTests.hex))
    }

    func testAPackageThatIsNotSharedIsNotLookedFor() throws {
        defer { PackageStore.shared.noteUnshared(repos: [], hashes: []) }
        let store = CatalogStore()
        // distinct hashes: an entry with the hash of a not-shared one is itself not shared
        func e(_ id: String, _ hash: String, _ share: String) -> String {
            #"{"id":"\#(id)","name":"\#(id)","pkg":"p","product":"FM-1_900","sha256":"\#(hash)","repo":"o/\#(id)"\#(share)}"#
        }
        XCTAssertTrue(store.apply(Data(json(firmwares: e("one", FirmwareListTests.hex, "") + "," + e("two", FirmwareListTests.hex2, #","share":false"#)).utf8)))
        XCTAssertEqual(store.familyCandidates(for: "FM-1_900").map(\.id), ["one"])
    }

    func testTheFirstValidEntryOfAnIdStays() throws {
        let h = FirmwareListTests.hex
        let bad = #"{"id":"a--b","name":"Bad","pkg":"p","product":"FM-1_900","sha256":"zz"}"#
        let good = #"{"id":"a--b","name":"Good","pkg":"p","product":"FM-1_900","sha256":"\#(h)"}"#
        let other = #"{"id":"a--b","name":"Later","pkg":"p","product":"FM-1_900","sha256":"\#(FirmwareListTests.hex2)"}"#
        let list = try ListFile.read(try signed(json(firmwares: [bad, good, other].joined(separator: ","))), keys: [pub])
        XCTAssertEqual(list.usable.map(\.name), ["Good"])
    }

    func testWithdrawnPackagesAreKeptAcrossLaunchesAndCanBeLifted() throws {
        let h = FirmwareListTests.hex, h2 = FirmwareListTests.hex2
        func revoking(_ items: String...) -> String {
            let parts = items.map { "{\"sha256\":\"" + $0 + "\",\"reason\":\"chip\"}" }
            return ",\"revoked\":[" + parts.joined(separator: ",") + "]"
        }
        let store = CatalogStore()
        func clean() {
            UserDefaults.standard.removeObject(forKey: CatalogStore.seqKey)
            UserDefaults.standard.removeObject(forKey: CatalogStore.revokedKey)
            PackageStore.shared.noteWithdrawn([])
        }
        clean()
        defer { clean() }
        XCTAssertTrue(store.accept(try signed(json(seq: 1, extra: revoking(h))), keys: [pub]))
        XCTAssertNotNil(PackageStore.shared.withdrawnReason(h))
        // a list accepted in full makes its own revoked the set: h is lifted, h2 is withdrawn
        XCTAssertTrue(store.accept(try signed(json(seq: 2, extra: revoking(h2))), keys: [pub]))
        XCTAssertNil(PackageStore.shared.withdrawnReason(h))
        XCTAssertNotNil(PackageStore.shared.withdrawnReason(h2))
        // a signed list with nothing usable, and no revocations, lifts nothing
        XCTAssertFalse(store.accept(try signed(json(seq: 3, firmwares: "", extra: #","revoked":[]"#)), keys: [pub]))
        XCTAssertNotNil(PackageStore.shared.withdrawnReason(h2))
        // and one that revokes more only adds
        XCTAssertFalse(store.accept(try signed(json(seq: 4, firmwares: "", extra: revoking(h))), keys: [pub]))
        XCTAssertNotNil(PackageStore.shared.withdrawnReason(h))
        XCTAssertNotNil(PackageStore.shared.withdrawnReason(h2))
        // after a relaunch
        PackageStore.shared.noteWithdrawn([])
        _ = CatalogStore()
        XCTAssertNotNil(PackageStore.shared.withdrawnReason(h))
        XCTAssertNotNil(PackageStore.shared.withdrawnReason(h2))
    }

    func testAnIdThatIsNotAFileNameIsSkipped() throws {
        let h = FirmwareListTests.hex
        func e(_ id: String) -> String { #"{"id":"\#(id)","name":"N","pkg":"p","product":"FM-1_900","sha256":"\#(h)"}"# }
        let ids = ["../x", "a/b", "a\\b", "ok\\n", ".hidden", "..", "a..b", "Upper", "", "-x", "ok", "o.k_1-2"]
        let list = try ListFile.read(try signed(json(firmwares: ids.map(e).joined(separator: ","))), keys: [pub])
        XCTAssertEqual(list.usable.map(\.id), ["ok", "o.k_1-2"])
        XCTAssertFalse(Firmware.isSafeID("ok\n"))
        XCTAssertFalse(Firmware.isRepoName("a/b\n"))
        XCTAssertTrue(Firmware.isRepoName("a/b"))
        // the file name builder is safe on its own
        let f = try firmware("")
        let odd = try JSONDecoder().decode(Firmware.self, from: Data(#"{"id":"x","name":"N","version":"../v 1"}"#.utf8))
        XCTAssertFalse(PackageStore.shared.fileName(for: odd).contains("/"))
        XCTAssertFalse(PackageStore.shared.localURL(for: f).deletingLastPathComponent().path.isEmpty)
    }

    func testAPackageOnThePhoneThatIsNotSharedIsStillTheUsersCopy() throws {
        defer { PackageStore.shared.noteWithdrawn([]) }
        let pkg = try FWSCPackage(data: FWSCPackageTests.makePackage(product: "FM-1_978"))
        let f = try JSONDecoder().decode(Firmware.self, from: Data(#"{"id":"t--978","name":"T","version":"1","product":"FM-1_978","pkg":"p","share":false,"sha256":"\#(pkg.sha256)"}"#.utf8))
        let file = PackageStore.shared.localURL(for: f)
        try Data(pkg.bytes).write(to: file, options: .atomic)
        defer { try? FileManager.default.removeItem(at: file) }
        XCTAssertFalse(f.share)
        XCTAssertEqual(PackageStore.shared.cachedPackage(for: f)?.sha256, pkg.sha256)
        PackageStore.shared.noteWithdrawn([Revoked(sha256: pkg.sha256, reason: nil)])
        XCTAssertNil(PackageStore.shared.cachedPackage(for: f), "withdrawn stays refused")
    }

    func testRepositoriesWithAnUnsharedEntryAreNotSearched() throws {
        defer { PackageStore.shared.noteUnshared(repos: []) }
        let store = CatalogStore()
        func e(_ id: String, _ share: String) -> String {
            #"{"id":"\#(id)","name":"\#(id)","pkg":"p","product":"FM-1_900","sha256":"\#(FirmwareListTests.hex)","repo":"Owner/Repo"\#(share)}"#
        }
        XCTAssertTrue(store.apply(Data(json(firmwares: e("one", "") + "," + e("two", #","share":false"#)).utf8)))
        XCTAssertTrue(PackageStore.shared.isUnsharedRepo("owner/repo"))
        XCTAssertFalse(PackageStore.shared.isUnsharedRepo("other/repo"))
    }

    func testUnsharedRepositoriesAndHashesCoverEveryDecodedEntry() throws {
        defer { PackageStore.shared.noteUnshared(repos: [], hashes: []) }
        let store = CatalogStore()
        // no "repo" field: the repository is the one of its release page; a bad hash removes it from the list, not from the set
        let e = #"{"id":"x","name":"X","pkg":"p","product":"FM-1_900","sha256":"nothex","share":false,"release":"https://github.com/Own/Fw/releases/tag/v1"}"#
        XCTAssertTrue(store.apply(Data(json(firmwares: e).utf8)))
        XCTAssertTrue(PackageStore.shared.isUnsharedRepo("own/fw"))
        XCTAssertTrue(PackageStore.shared.isUnsharedHash("NOTHEX"))
        XCTAssertFalse(PackageStore.shared.isUnsharedHash(FirmwareListTests.hex))
    }

    func testAnOlderListIsRefusedInTheSameSessionWithoutACacheWrite() throws {
        UserDefaults.standard.removeObject(forKey: CatalogStore.seqKey)
        defer { UserDefaults.standard.removeObject(forKey: CatalogStore.seqKey) }
        defer { PackageStore.shared.noteUnshared(repos: [], hashes: []); PackageStore.shared.noteWithdrawn([]) }
        let store = CatalogStore(loadingCache: false)   // a cached list on this machine cannot set the seq
        XCTAssertTrue(store.accept(try signed(json(seq: 10)), keys: [pub]))
        XCTAssertEqual(UserDefaults.standard.integer(forKey: CatalogStore.seqKey), 0, "never written")
        XCTAssertFalse(store.accept(try signed(json(seq: 9)), keys: [pub]), "older than the one accepted this session")
        XCTAssertTrue(store.accept(try signed(json(seq: 10)), keys: [pub]))
    }

    func testTheSharingTextPointsNowhere() throws {
        let f = try firmware(#","share":false,"release":"https://github.com/o/r/releases/tag/v1""#)
        XCTAssertTrue(f.notSharedText.contains("not offered for sharing"))
        XCTAssertFalse(f.notSharedText.contains("maker"), "an error text has no link beside it")
    }

    func testASharedEntryWithAnUnsharedHashIsRefused() async throws {
        defer { PackageStore.shared.noteUnshared(repos: [], hashes: []) }
        let shared = try firmware("")
        PackageStore.shared.noteUnshared(repos: [], hashes: [shared.sha256.uppercased()])
        do {
            _ = try await PackageStore.shared.package(for: shared)
            XCTFail("a package another entry lists as not shared must be refused")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("not offered for sharing"), error.localizedDescription)
        }
    }

    func testIsSharedChecksTheEntryAndTheHash() throws {
        defer { PackageStore.shared.noteUnshared(repos: [], hashes: []) }
        let shared = try firmware("")
        let unshared = try firmware(#","share":false"#)
        XCTAssertTrue(shared.isShared)
        XCTAssertFalse(unshared.isShared)
        PackageStore.shared.noteUnshared(repos: [], hashes: [shared.sha256])
        XCTAssertFalse(shared.isShared, "another entry lists the same package as not shared")
        XCTAssertTrue(shared.makerDownloads.isEmpty)
    }

    func testABackupFindsItsFirmwareByHashWhenTheIdChanged() throws {
        defer { PackageStore.shared.noteUnshared(repos: [], hashes: []) }
        let store = CatalogStore(loadingCache: false)
        func e(_ id: String, _ product: String, _ hash: String) -> String {
            #"{"id":"\#(id)","name":"\#(id)","pkg":"p","product":"\#(product)","sha256":"\#(hash)"}"#
        }
        XCTAssertTrue(store.apply(Data(json(firmwares: e("owner--a", "FM-1_900", FirmwareListTests.hex) + "," + e("owner--b", "FM-1_901", FirmwareListTests.hex2)).utf8)))
        XCTAssertEqual(store.firmware(id: "felucca", sha256: FirmwareListTests.hex.uppercased(), product: nil)?.id, "owner--a", "by hash")
        XCTAssertEqual(store.firmware(id: "felucca", sha256: nil, product: "FM-1_901")?.id, "owner--b", "by the only entry of the product")
        XCTAssertNil(store.firmware(id: "felucca", sha256: nil, product: "FM-1_999"))
        XCTAssertEqual(store.firmware(id: "owner--b", sha256: FirmwareListTests.hex, product: nil)?.id, "owner--b", "the id first")
    }

    func testEveryRepositoryAnEntryPointsAtIsUnshared() throws {
        defer { PackageStore.shared.noteUnshared(repos: [], hashes: []) }
        let store = CatalogStore(loadingCache: false)
        let fork = #"{"id":"a","name":"A","pkg":"p","product":"FM-1_900","sha256":"\#(FirmwareListTests.hex)","share":false,"repo":"Some/Fork","release":"https://github.com/Orig/Repo/releases/tag/v1"}"#
        let onlyPkg = #"{"id":"b","name":"B","pkg":"https://github.com/Third/Pkg/releases/download/v2/x.fwsc","product":"FM-1_901","sha256":"\#(FirmwareListTests.hex2)","share":false}"#
        XCTAssertTrue(store.apply(Data(json(firmwares: fork + "," + onlyPkg).utf8)))
        for r in ["some/fork", "ORIG/repo", "third/pkg"] { XCTAssertTrue(PackageStore.shared.isUnsharedRepo(r), r) }
        XCTAssertFalse(PackageStore.shared.isUnsharedRepo("other/repo"))
    }

    func testAMalformedEntryIsSkipped() throws {
        let bad = [#"{"id":"n","name":null,"pkg":"p","product":"FM-1_900"}"#, #"{"name":"no id","pkg":"p","product":"FM-1_900"}"#,
                   #"{"id":3,"name":"X","pkg":"p","product":"FM-1_900"}"#, "7", "null"]
        let list = try ListFile.read(try signed(json(firmwares: (bad + [entry]).joined(separator: ","))), keys: [pub])
        XCTAssertEqual(list.listed.map(\.id), ["a--b"])
    }

    func testAWithdrawnPackageIsNotUsable() async throws {
        defer { PackageStore.shared.noteWithdrawn([]) }
        PackageStore.shared.noteWithdrawn([Revoked(sha256: "AB", reason: "chip")])
        let f = try firmware("")
        XCTAssertNotNil(f.withdrawnReason)
        XCTAssertTrue(try XCTUnwrap(f.withdrawnReason).contains("flash chip"))
        do {
            _ = try await PackageStore.shared.package(for: f)
            XCTFail("downloaded")
        } catch FM1Error.package {
        } catch {
            XCTFail("\(error)")
        }
        PackageStore.shared.noteWithdrawn([])
        XCTAssertNil(f.withdrawnReason)
    }

    func testTheLicenceIsAsListed() throws {
        XCTAssertEqual(try firmware(#","lic":"MIT""#).licenseText, "MIT")
        XCTAssertEqual(try firmware(#","lic":"none""#).licenseText, "No licence stated")
        XCTAssertEqual(try firmware("").licenseText, "No licence stated")
    }

    func testAShareFlagThatIsNotABoolMeansNotShared() throws {
        XCTAssertFalse(try firmware(#","share":"false""#).share)
        XCTAssertFalse(try firmware(#","share":0"#).share)
        XCTAssertFalse(try firmware(#","share":"yes""#).share)
        XCTAssertTrue(try firmware(#","share":true"#).share)
        XCTAssertFalse(try firmware(#","share":null"#).share, "present, and not a Bool")
        XCTAssertEqual(try firmware(#","share":"no","repo":"a/b""#, pkg: "https://github.com/a/b/releases/download/v1/x.fwsc").makerDownloads, [])
    }

    func testAMalformedRevokedItemRefusesTheList() throws {
        let h = FirmwareListTests.hex
        for bad in [#"{"reason":"chip"}"#, "7", "null", #"{"sha256":null}"#, #"{"sha256":"AB"}"#, #"{"sha256":"sha256:\#(h)"}"#, #"{"sha256":" \#(h)"}"#] {
            let extra = #","revoked":[{"sha256":"\#(h)"},\#(bad)]"#
            XCTAssertEqual(failure(try signed(json(extra: extra)), keys: [pub]), .unreadable, bad)
        }
    }

    func testRevokedItemsAreDecoded() throws {
        let h = FirmwareListTests.hex
        let extra = #","revoked":[{"sha256":"\#(h)","reason":"chip"},{"sha256":"\#(h.uppercased())"}]"#
        let list = try ListFile.read(try signed(json(extra: extra)), keys: [pub])
        XCTAssertEqual(list.revoked, [Revoked(sha256: h, reason: "chip"), Revoked(sha256: h, reason: nil)], "an upper-case hash is stored in lower case")
        XCTAssertEqual(failure(try signed(json(extra: #","revoked":"oops""#)), keys: [pub]), .unreadable, "present but not a list")
        XCTAssertEqual(failure(try signed(json(extra: #","revoked":{"sha256":"AB"}"#)), keys: [pub]), .unreadable)
        XCTAssertEqual(failure(try signed(json(extra: #","revoked":null"#)), keys: [pub]), .unreadable, "present, and not a list")
        let odd = try ListFile.read(try signed(json(extra: #","revoked":[{"sha256":"\#(h)","reason":5},{"sha256":"\#(FirmwareListTests.hex2)","reason":["x"]}]"#)), keys: [pub])
        XCTAssertEqual(odd.revoked?.map(\.sha256), [h, FirmwareListTests.hex2], "a reason that is not a string does not skip the item")
        XCTAssertEqual(odd.revoked?.compactMap(\.reason), [])
    }

    func testEqualIdsKeepTheFirst() throws {
        let one = #"{"id":"a--b","name":"First","pkg":"p","product":"FM-1_900","sha256":"\#(FirmwareListTests.hex)"}"#
        let two = #"{"id":"a--b","name":"Second","pkg":"p","product":"FM-1_900","sha256":"\#(FirmwareListTests.hex2)"}"#
        let list = try ListFile.read(try signed(json(firmwares: one + "," + two)), keys: [pub])
        XCTAssertEqual(list.listed.map(\.name), ["First"])
    }

    func testAutomaticReadsBackOffAfterAFailedRead() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let old = now.addingTimeInterval(-86_400)
        func may(force: Bool = false, list: Bool = true, fetched: Date? = nil, failed: Date? = nil) -> Bool {
            ListRefresh.mayRead(force: force, haveList: list, fetchedAt: fetched, failedAt: failed, now: now)
        }
        XCTAssertTrue(may(fetched: old), "stale copy")
        XCTAssertFalse(may(fetched: now), "current copy")
        XCTAssertFalse(may(fetched: old, failed: now.addingTimeInterval(-60)), "failed a minute ago")
        XCTAssertFalse(may(list: false, failed: now.addingTimeInterval(-60)), "no list and no network: no repeated reads")
        XCTAssertTrue(may(fetched: old, failed: now.addingTimeInterval(-15 * 60)), "after 15 minutes")
        XCTAssertTrue(may(force: true, fetched: now, failed: now), "pull to refresh reads at once")
        XCTAssertTrue(may(list: false), "no list, no failure")
        XCTAssertTrue(may(fetched: old, failed: now.addingTimeInterval(60)), "the clock was set back")
    }

    func testAFilePickedByTheUserIsKeptEvenIfNotSharedButNotIfWithdrawn() throws {
        defer { PackageStore.shared.noteWithdrawn([]) }
        let pkg = try FWSCPackage(data: FWSCPackageTests.makePackage(product: "FM-1_977"))
        // the app's rule is not to offer or save a package that is not shared; the user's own copy is theirs
        let kept = try PackageStore.shared.keep(pkg)
        defer { try? FileManager.default.removeItem(at: kept) }
        XCTAssertNotNil(PackageStore.shared.localPackage(product: "FM-1_977", sha256: pkg.sha256))
        // withdrawn: not kept, and a copy already on the phone is not used
        PackageStore.shared.noteWithdrawn([Revoked(sha256: pkg.sha256.uppercased(), reason: nil)])
        XCTAssertThrowsError(try PackageStore.shared.keep(pkg))
        XCTAssertNil(PackageStore.shared.localPackage(product: "FM-1_977", sha256: pkg.sha256))
        XCTAssertNil(PackageStore.shared.localPackage(product: "FM-1_977"))
    }

    func testRevokedPackagesAreDecoded() throws {
        let list = try ListFile.read(try signed(json(extra: #","revoked":[{"sha256":"\#(FirmwareListTests.hex)","reason":"chip"}],"something":"new""#)), keys: [pub])
        XCTAssertEqual(list.revoked, [Revoked(sha256: FirmwareListTests.hex, reason: "chip")])
        let none = try ListFile.read(try signed(json()), keys: [pub])
        XCTAssertNil(none.revoked)
    }

    // MARK: Entries

    func testAnEntryWithOnlyTheFilledKeysDecodes() throws {
        let only = #"{"id":"owner--repo","name":"Repo","author":"owner","version":"v1.2","what":"","kind":["other"],"beta":false,"pkg":"https://github.com/owner/repo/releases/download/v1.2/r.fwsc","asset":"https://github.com/owner/repo/releases/download/v1.2/r.fwsc","product":"FM-1_901","size":610000,"sha256":"\#(FirmwareListTests.hex)","chip":"any","repo":"owner/repo","release":"https://github.com/owner/repo/releases/tag/v1.2","tag":"v1.2","date":"2026-12-01T10:00:00Z","added":"2026-12-02T10:00:00Z","lic":"MIT","stars":3}"#
        let list = try ListFile.read(try signed(json(firmwares: only)), keys: [pub])
        let f = try XCTUnwrap(list.firmwares.first)
        XCTAssertEqual(f.id, "owner--repo")
        XCTAssertEqual(f.kinds, ["other"])
        XCTAssertEqual(f.chip, "any")
        XCTAssertEqual(f.stars, 3)
        XCTAssertTrue(f.share)
        for missing in [f.ident, f.source, f.editor, f.play, f.cheat, f.talk, f.install, f.published, f.img] { XCTAssertNil(missing) }
        XCTAssertNil(f.installs)
        XCTAssertNil(f.hid)
        XCTAssertNil(list.stock)
        XCTAssertNil(list.updated)
        XCTAssertFalse(f.needsOwnInstaller)
        XCTAssertTrue(f.hasMakerDownload)
        XCTAssertNil(f.imageURL)
        let store = CatalogStore()
        XCTAssertTrue(store.apply(Data(json(firmwares: only).utf8)))
        XCTAssertEqual(store.firmwares.count, 1)
    }

    func testAnEntryThatMayNotBeSharedHasNoDownload() throws {
        let f = try firmware(#","share":false,"repo":"a/b","release":"https://github.com/a/b/releases/tag/v1","asset":"707958195 2026-11-04T02:36:31Z""#,
                             pkg: "https://github.com/a/b/releases/download/v1/x.fwsc")
        XCTAssertFalse(f.share)
        XCTAssertEqual(f.makerDownloads, [])
        XCTAssertEqual(f.makerDownload, .none)
        XCTAssertFalse(f.hasMakerDownload)
        XCTAssertEqual(f.makerPage, URL(string: "https://github.com/a/b/releases/tag/v1"), "its maker's release page")
        let back = try JSONDecoder().decode(Firmware.self, from: JSONEncoder().encode(f))
        XCTAssertFalse(back.share, "kept in the cache")
        XCTAssertTrue(try firmware("").share, "absent means shared")
    }

    func testAnEntryThatMayNotBeSharedIsNotDownloaded() async throws {
        let f = try firmware(#","share":false,"repo":"a/b""#, pkg: "https://github.com/a/b/releases/download/v1/x.fwsc")
        do {
            _ = try await PackageStore.shared.package(for: f)
            XCTFail("downloaded")
        } catch FM1Error.package {
        } catch {
            XCTFail("\(error)")
        }
    }

    func testThePictureIsResolvedAgainstTheListsFolder() throws {
        XCTAssertEqual(try firmware(#","img":"img/a--b.webp""#).imageURL?.absoluteString, "https://torindrax.com/FM1Hub/list/v1/img/a--b.webp")
        XCTAssertNil(try firmware("").imageURL, "no picture: the placeholder")
        XCTAssertNil(try firmware(#","img":"""#).imageURL)
        XCTAssertNil(try firmware(#","img":"https://example.com/x.webp""#).imageURL, "only the list's own host")
        XCTAssertNil(try firmware(#","img":"http://torindrax.com/FM1Hub/list/v1/img/x.webp""#).imageURL, "only over HTTPS")
        for bad in ["../x.webp", "img/../../x.webp", "/other.png", "//torindrax.com/a.png", "img/a%2F..%2Fb.webp",
                    "img/./x.webp", "img//x.webp", "https://torindrax.com:8443/FM1Hub/list/v1/img/x.webp", "img/x.webp?a=1", "img/"] {
            XCTAssertNil(try firmware(#","img":"\#(bad)""#).imageURL, bad)
        }
        XCTAssertNotNil(try firmware(#","img":"img/sub/x.webp""#).imageURL)
    }

    // MARK: When the list is read

    func testTheListIsReadWhenItsCopyIsOlderThanSixHours() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertTrue(ListRefresh.isStale(nil, now: now), "no copy")
        XCTAssertFalse(ListRefresh.isStale(now, now: now))
        XCTAssertFalse(ListRefresh.isStale(now.addingTimeInterval(-6 * 3600 + 1), now: now))
        XCTAssertTrue(ListRefresh.isStale(now.addingTimeInterval(-6 * 3600), now: now))
        XCTAssertTrue(ListRefresh.isStale(now.addingTimeInterval(-86_400), now: now))
        XCTAssertTrue(ListRefresh.isStale(now.addingTimeInterval(60), now: now), "the clock was set back")
    }

    // MARK: Who asks, and the credit

    func testTheUserAgentNamesTheApp() {
        XCTAssertTrue(ListAPI.userAgent.hasPrefix("FM1Hub-iOS/"))
        XCTAssertTrue(ListAPI.userAgent.contains("https://github.com/debreczi/fm1firmwarehost"))
    }

    func testTheListAndItsPages() {
        XCTAssertEqual(ListAPI.list.absoluteString, "https://torindrax.com/FM1Hub/list/v1/firmwares.signed")
        XCTAssertEqual(ListAPI.about.absoluteString, "https://torindrax.com/FM1Hub/about/")
        XCTAssertEqual(ListAPI.rescue.absoluteString, "https://torindrax.com/FM1Hub/rescue/")
        XCTAssertEqual(ListAPI.credit, "Firmware list: FM-1 Hub · CC BY 4.0")
    }

    func testHTTPProblems() {
        XCTAssertTrue(PackageStore.httpProblem(403, what: "X").contains("Try again in an hour"))
        XCTAssertTrue(PackageStore.httpProblem(429, what: "X").contains("Try again in an hour"))
        XCTAssertEqual(PackageStore.httpProblem(500, what: "X"), "X (HTTP 500).")
        XCTAssertTrue(PackageStore.httpProblem(0, what: "X").contains("connection"))
    }
}
