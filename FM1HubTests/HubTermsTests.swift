import XCTest
@testable import FM1Hub

/// The Firmware Hub's terms for apps (thefirmwarehub.com/kb/#catalog): packages from the makers' releases, the list read
/// at most once a day, a User-Agent that names the app, and the credit.
final class HubTermsTests: XCTestCase {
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
        XCTAssertEqual(HubAPI.gitHubRelease(repo: "zvenson/dxsloop", tag: "v4.0.2").absoluteString,
                       "https://api.github.com/repos/zvenson/dxsloop/releases/tags/v4.0.2")
    }

    func testNothingFromTheHub() throws {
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
        XCTAssertEqual(HubAPI.pathSegment("v2.3-hub.1"), "v2.3-hub.1")
        XCTAssertEqual(HubAPI.pathSegment("v1+build/x"), "v1%2Bbuild%2Fx")
    }

    func testV15ComesFromMVAVEsRepository() {
        XCTAssertEqual(HubAPI.stockV15.host, "raw.githubusercontent.com")
        XCTAssertTrue(HubAPI.stockV15.path.hasPrefix("/m-vave/fm1_open/"))
        XCTAssertTrue(HubAPI.stockV15.path.hasSuffix("/FM-1_015.fwsc"))
    }

    func testTheAssetSurvivesTheCatalogueCache() throws {
        let f = try firmware(#","asset":"707958195 2026-11-04T02:36:31Z""#)
        let back = try JSONDecoder().decode(Firmware.self, from: JSONEncoder().encode(f))
        XCTAssertEqual(back.asset, f.asset)
    }

    // MARK: Once a day

    func testTheListIsReadOnceADay() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertEqual(CatalogSchedule.next(after: .ok, now: now, haveList: true), now.addingTimeInterval(86_400))
        XCTAssertEqual(CatalogSchedule.next(after: .ok, now: now, haveList: false), now.addingTimeInterval(86_400))
        XCTAssertEqual(CatalogSchedule.next(after: .failed, now: now, haveList: true), now.addingTimeInterval(3600))
        XCTAssertEqual(CatalogSchedule.next(after: .failed, now: now, haveList: false), now.addingTimeInterval(300))
    }

    func testAnErrorFromTheHubWaitsAnHour() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertEqual(CatalogSchedule.next(after: .unavailable, now: now, haveList: false), now.addingTimeInterval(3600))
        XCTAssertEqual(CatalogSchedule.next(after: .unavailable, now: now, haveList: true), now.addingTimeInterval(3600))
        XCTAssertTrue(CatalogSchedule.neverSent(URLError(.notConnectedToInternet)))
        XCTAssertTrue(CatalogSchedule.neverSent(URLError(.cannotFindHost)))
        XCTAssertFalse(CatalogSchedule.neverSent(URLError(.timedOut)), "the hub may have served it")
        XCTAssertFalse(CatalogSchedule.neverSent(URLError(.networkConnectionLost)))
        XCTAssertFalse(CatalogSchedule.neverSent(CocoaError(.fileReadUnknown)))
        XCTAssertTrue(HubAPI.isHub(URL(string: "https://thefirmwarehub.com/catalog.json")))
        XCTAssertTrue(HubAPI.isHub(URL(string: "https://www.thefirmwarehub.com/catalog.json")))
        XCTAssertFalse(HubAPI.isHub(URL(string: "https://login.hotel-wifi.example/")))
        XCTAssertFalse(HubAPI.isHub(URL(string: "https://notthefirmwarehub.com/")))
        XCTAssertFalse(HubAPI.isHub(nil))
    }

    func testTheHubSaysWhenToComeBack() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertEqual(CatalogSchedule.next(after: .limited(nil), now: now, haveList: true), now.addingTimeInterval(86_400))
        XCTAssertEqual(CatalogSchedule.next(after: .limited(7200), now: now, haveList: false), now.addingTimeInterval(7200))
        XCTAssertEqual(CatalogSchedule.next(after: .limited(10), now: now, haveList: false), now.addingTimeInterval(3600), "not sooner than an hour")
        XCTAssertEqual(CatalogSchedule.next(after: .limited(9_999_999), now: now, haveList: true), now.addingTimeInterval(2 * 86_400), "not later than two days")
    }

    func testWhenItIsDue() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertTrue(CatalogSchedule.isDue(nil, now: now), "never read")
        XCTAssertTrue(CatalogSchedule.isDue(now, now: now))
        XCTAssertTrue(CatalogSchedule.isDue(now.addingTimeInterval(-1), now: now))
        XCTAssertFalse(CatalogSchedule.isDue(now.addingTimeInterval(1), now: now))
        XCTAssertFalse(CatalogSchedule.isDue(now.addingTimeInterval(2 * 86_400), now: now))
        XCTAssertTrue(CatalogSchedule.isDue(now.addingTimeInterval(2 * 86_400 + 60), now: now), "the clock was set back")
    }

    func testRetryAfter() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)   // Fri, 15 Jan 2027 08:00:00 GMT
        XCTAssertEqual(CatalogSchedule.retryAfter("120", now: now), 120)
        XCTAssertEqual(CatalogSchedule.retryAfter(" 0 ", now: now), 0)
        XCTAssertNil(CatalogSchedule.retryAfter("-5", now: now))
        XCTAssertNil(CatalogSchedule.retryAfter("soon", now: now))
        XCTAssertNil(CatalogSchedule.retryAfter(nil, now: now))
        XCTAssertNil(CatalogSchedule.retryAfter("", now: now))
        XCTAssertEqual(CatalogSchedule.retryAfter("Fri, 15 Jan 2027 10:00:00 GMT", now: now), 7200)
        XCTAssertEqual(CatalogSchedule.retryAfter("Thu, 14 Jan 2027 10:00:00 GMT", now: now), 0, "already past")
    }

    // MARK: Who asks, and the credit

    func testTheUserAgentNamesTheApp() {
        XCTAssertTrue(HubAPI.userAgent.hasPrefix("FM1Hub-iOS/"))
        XCTAssertTrue(HubAPI.userAgent.contains("https://github.com/debreczi/fm1firmwarehost"))
    }

    func testTheCredit() {
        XCTAssertEqual(HubAPI.credit, "Firmware list: The Firmware Hub – thefirmwarehub.com")
        XCTAssertEqual(HubAPI.site.absoluteString, "https://thefirmwarehub.com/")
        XCTAssertEqual(HubAPI.listLicence.absoluteString, "https://creativecommons.org/licenses/by/4.0/")
        XCTAssertTrue(HubAPI.listChanges.hasPrefix("Changes:"))
    }

    func testHTTPProblems() {
        XCTAssertTrue(PackageStore.httpProblem(403, what: "X").contains("Try again in an hour"))
        XCTAssertTrue(PackageStore.httpProblem(429, what: "X").contains("Try again in an hour"))
        XCTAssertEqual(PackageStore.httpProblem(500, what: "X"), "X (HTTP 500).")
        XCTAssertTrue(PackageStore.httpProblem(0, what: "X").contains("connection"))
    }
}
