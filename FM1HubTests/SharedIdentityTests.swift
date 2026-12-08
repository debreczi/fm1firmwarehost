import XCTest
@testable import FM1Hub

/// Over twenty firmwares report FM-1_900. A backup must never take the first package with that identity for the firmware
/// that was on the device, so what can name one firmware among them is pinned down here.
@MainActor
final class SharedIdentityTests: XCTestCase {
    private static func entry(_ id: String, _ name: String, _ version: String, _ product: String, sha: String = "", installs: Int = 0, ident: String = #"FM-1_\\d{3,8}"#, install: String = "") -> String {
        #"{"id":"\#(id)","name":"\#(name)","version":"\#(version)","pkg":"fw/\#(id).fwsc","product":"\#(product)","size":1,"sha256":"\#(sha)","installs":\#(installs),"ident":"\#(ident)","install":"\#(install)"}"#
    }

    private func catalog(extra: [String] = []) -> CatalogStore {
        let list = [
            Self.entry("hortator", "Hortator", "0.26.0", "FM-1_900", installs: 50),
            Self.entry("hortator-bt", "Hortator (Bluetooth)", "0.26.0", "FM-1_900", installs: 40),
            Self.entry("sloop", "SLOOP", "2.8.4", "FM-1_900", installs: 10),
            Self.entry("floyd", "SLOOP Floyd FM", "2.4", "FM-1_924"),
            // as in the list: a range of its own, which Golana's package falls in
            Self.entry("felucca", "Felucca", "1.8.0", "FM-1_918", ident: #"FM-1_91\\d"#),
            Self.entry("golana", "Golana", "2.0", "FM-1_913", ident: #"FM-1_91\\d"#)
        ] + extra
        let c = CatalogStore()
        XCTAssertTrue(c.apply(Data(#"{"firmwares":[\#(list.joined(separator: ","))]}"#.utf8)))
        return c
    }

    // MARK: Who it is

    func testAnIdentityAloneNamesNoneOfThoseSharingIt() {
        let w = catalog().whoIs("FM-1_900")
        XCTAssertNil(w?.firmware)
        XCTAssertEqual(w?.exact, false)
        XCTAssertEqual(catalog().firmwares(reporting: "FM-1_900").count, 3)
    }

    func testTheFirmwaresOwnNameAndVersionNameIt() {
        let w = catalog().whoIs("FM-1_900", named: "SLOOP 2.8.4")
        XCTAssertEqual(w?.firmware?.id, "sloop")
        XCTAssertEqual(w?.exact, true)
        XCTAssertEqual(catalog().whoIs("FM-1_900", named: "sloop 2.8.4 ")?.firmware?.id, "sloop", "firmwares write their names their own way: CLIPPER 1.3")
    }

    func testAnythingLessNamesNone() {
        for said in ["SLOOP", "2.8.4", "DRUM-DEV", "", "SLOOP Floyd FM 2.4", "SLOOP beta"] {
            XCTAssertNil(catalog().whoIs("FM-1_900", named: said)?.firmware, said)
        }
        XCTAssertNil(catalog().whoIs("FM-1_900", named: nil)?.firmware)
    }

    // MARK: A family range says as much as a package

    private func withSkiff() -> CatalogStore {
        catalog(extra: [
            Self.entry("matryoshka", "Matryoshka", "1.0", "FM-1_714"),
            Self.entry("skiff", "Skiff", "1.4", "FM-1_719", ident: #"FM-1_7(1[0-4]|2\\d)"#)
        ])
    }

    func testAnIdentityInAnotherFirmwaresRangeNamesItsOwnerButProvesNothing() {
        let c = withSkiff()
        XCTAssertEqual(Set(c.firmwares(reporting: "FM-1_714").map(\.id)), ["matryoshka", "skiff"], "both are offered in the list")
        XCTAssertFalse(c.identityIsAmbiguous("FM-1_714"), "a firmware with an identity of its own needs no choosing")
        XCTAssertEqual(c.whoIs("FM-1_714")?.firmware?.id, "matryoshka")
        XCTAssertEqual(c.whoIs("FM-1_714")?.exact, true)

        var s = aBackup(identity: "FM-1_714", name: "Matryoshka")
        s.packageFile = "package.fwsc"
        s.packageExact = true
        XCTAssertTrue(c.packageIsUnconfirmed(in: s), "but its backup says it can't be sure")
        s.packageConfirmed = true
        XCTAssertFalse(c.packageIsUnconfirmed(in: s))
    }

    func testAFirmwareAloneOnItsNumberStaysItselfWhateverNameItKept() {
        // what their source defines: built on Felucca or X0X, with that name still in place
        let c = catalog(extra: [
            Self.entry("rainbow", "Rainbow Mode", "1.1", "FM-1_911"),
            Self.entry("x0x", "X0X", "1.0", "FM-1_9010100", ident: #"FM-1_90\\d{5}"#),
            Self.entry("tribe", "TRIBE", "0.3", "FM-1_9000300")
        ])
        let cases = [("FM-1_911", "FELUCCA v1.1.5", "rainbow"), ("FM-1_913", "FELUCCA v1.3", "golana"), ("FM-1_9000300", "X0X 0.3-beta", "tribe")]
        for (number, words, owner) in cases {
            let w = c.whoIs(number, named: EditorInfo.ownName(of: words))
            XCTAssertEqual(w?.firmware?.id, owner, words)
            XCTAssertEqual(w?.exact, true, words)
        }
        XCTAssertEqual(withSkiff().whoIs("FM-1_714", named: "Skiff 1.4")?.firmware?.id, "matryoshka", "the list knows only one owner of this number")
    }

    func testTheListsNameAndVersionOnAnotherNumberNameNothing() {
        // Felucca 1.8.0 reports FM-1_918: a firmware on another number saying so is not it
        XCTAssertEqual(catalog().whoIs("FM-1_913", named: "Felucca 1.8.0")?.firmware?.id, "golana")
        XCTAssertEqual(catalog().whoIs("FM-1_916", named: "Felucca 1.8.0")?.exact, false, "at most another version of it")
    }

    func testARangeSeveralShareWithNoOwnerIsAmbiguous() {
        let c = catalog(extra: [
            Self.entry("fomni", "FoMni", "1.0", "FM-1_8000601", ident: #"FM-1_800\\d{4}"#),
            Self.entry("fimba", "FiMBA", "1.0", "FM-1_8000400", ident: #"FM-1_800\\d{4}"#)
        ])
        XCTAssertTrue(c.identityIsAmbiguous("FM-1_8000014"))
        XCTAssertNil(c.whoIs("FM-1_8000014")?.firmware)
        XCTAssertFalse(c.identityIsAmbiguous("FM-1_8000601"), "the list's own version of one of them")
        XCTAssertEqual(c.whoIs("FM-1_8000601")?.firmware?.id, "fomni")
    }

    func testFeluccaNamesItself() {
        let c = catalog()
        let said = EditorInfo.ownName(of: "FELUCCA v1.8.0")
        XCTAssertEqual(c.whoIs("FM-1_918", named: said)?.firmware?.id, "felucca")
        XCTAssertEqual(Firmware.named(said, among: c.firmwares(reporting: "FM-1_918"))?.id, "felucca")
    }

    func testAFamilyRangeAloneStillNamesItsFirmwareAsAnotherVersion() {
        let w = withSkiff().whoIs("FM-1_720")
        XCTAssertEqual(w?.firmware?.id, "skiff")
        XCTAssertEqual(w?.exact, false)
        XCTAssertFalse(withSkiff().identityIsAmbiguous("FM-1_720"))
    }

    func testTheCatchAllPatternNamesNothing() {
        XCTAssertTrue(catalog().firmwares(reporting: "FM-1_555").isEmpty)
        XCTAssertFalse(catalog().identityIsAmbiguous("FM-1_555"))
    }

    // MARK: Official-looking numbers, and no catalogue

    func testAnOfficialLookingNumberACustomFirmwareUsesIsAmbiguous() {
        let c = catalog(extra: [Self.entry("bubba", "Bubba", "1.0", "FM-1_003")])
        XCTAssertTrue(c.identityIsAmbiguous("FM-1_003"))
        XCTAssertNil(c.whoIs("FM-1_003")?.firmware)
        XCTAssertEqual(c.whoIs("FM-1_003")?.exact, false)
        XCTAssertEqual(c.whoIs("FM-1_003", named: "Bubba 1.0")?.firmware?.id, "bubba")
        XCTAssertFalse(c.identityIsAmbiguous("FM-1_016"), "no custom firmware uses this one")
        XCTAssertEqual(c.whoIs("FM-1_016")?.exact, true)
        XCTAssertEqual(c.whoIs("FM-1_016")?.isStock, true)
    }

    func testWithoutACatalogueNoIdentityCanBeTrusted() {
        let c = CatalogStore()
        XCTAssertTrue(c.apply(Data(#"{"firmwares":[]}"#.utf8)))
        XCTAssertTrue(c.identityIsAmbiguous("FM-1_900"))
        XCTAssertTrue(c.identityIsAmbiguous("FM-1_918"))
        XCTAssertFalse(c.identityIsAmbiguous("FM-1_016"), "M-VAVE's own numbers need no catalogue")
    }

    func testItsNameWithAnotherVersionNamesItAsAnotherVersion() {
        let w = catalog().whoIs("FM-1_900", named: "SLOOP 2.8.3")
        XCTAssertEqual(w?.firmware?.id, "sloop")
        XCTAssertEqual(w?.exact, false, "so the list's 2.8.4 is not taken for it")
        let floyd = catalog().whoIs("FM-1_924", named: "SLOOP Floyd FM 2.3")
        XCTAssertEqual(floyd?.firmware?.id, "floyd")
        XCTAssertEqual(floyd?.exact, false, "a firmware alone on its number can still say it is not the list's version")
    }

    func testFirmwaresThatKeptFeluccasNameAreNotTakenForAnotherOfTheirNumber() {
        // Tuna, Flyfish, Sill and others define v1.6.1 and report FM-1_900; Felucca 8 Patterns is on that number
        let c = catalog(extra: [Self.entry("felucca8", "Felucca 8 Patterns", "1.6.1", "FM-1_900")])
        let said = EditorInfo.ownName(of: "FELUCCA v1.6.1")
        XCTAssertNil(c.whoIs("FM-1_900", named: said)?.firmware)
        XCTAssertEqual(c.whoIs("FM-1_916", named: said)?.firmware?.id, "felucca", "on Felucca's own range it is Felucca")
        XCTAssertEqual(c.whoIs("FM-1_916", named: said)?.exact, false)
    }

    /// What the list's real packages say, on the numbers they really report.
    func testRealFirmwaresOnASharedNumberAreNotNamedAfterAnother() {
        let c = catalog(extra: [
            Self.entry("waveloop", "WaveLoop FM-1", "1.0.5.2-midi23", "FM-1_910"),
            Self.entry("dungeontracker", "Dungeon Tracker", "1.0.0", "FM-1_910"),
            Self.entry("sloopdx", "sloopDX", "4.0", "FM-1_940", ident: #"FM-1_93[0-689]|FM-1_940"#),
            Self.entry("x0x", "X0X", "1.1.0", "FM-1_9010100", ident: #"FM-1_90\\d{5}"#)
        ])
        for words in ["FELUCCA v1.0.5.2-midi23", "FELUCCA v1.0"] {
            XCTAssertNil(c.whoIs("FM-1_910", named: EditorInfo.ownName(of: words))?.firmware, "\(words): Felucca's range covers the number, but others have it")
        }
        let dx = c.whoIs("FM-1_940", named: EditorInfo.ownName(of: "FELUCCA sloopDX 4.0 BETA"))
        XCTAssertEqual(dx?.firmware?.id, "sloopdx")
        XCTAssertEqual(dx?.exact, true, "its release build is the list's 4.0")
        XCTAssertEqual(c.whoIs("FM-1_9010100", named: EditorInfo.ownName(of: "X0X 1.1.0 BETA"))?.exact, true)
    }

    func testAFirmwareSayingARangeFirmwaresNameIsNotPutFirstWhereOthersOwnTheNumber() {
        let c = catalog(extra: [Self.entry("waveloop", "WaveLoop FM-1", "1.0.5.2-midi23", "FM-1_910", installs: 1), Self.entry("maku", "MAKU", "1.0", "FM-1_910", installs: 2)])
        let list = Firmware.likeliestFirst(c.firmwares(reporting: "FM-1_910"), identity: "FM-1_910", reported: "Felucca 1.0.5.2-midi23", lastInstalled: nil)
        XCTAssertEqual(list.first?.id, "maku", "the most installed, not Felucca")
    }

    func testTheRescueModeIsNotCalledOfficial() {
        XCTAssertEqual(catalog().whoIs("FM-1_000")?.name, "the USB rescue mode (FM-1_000)")
    }

    func testAVBeforeTheVersionIsNotPartOfIt() {
        let c = catalog(extra: [Self.entry("caravel", "Caravel", "0.7.2", "FM-1_999"), Self.entry("sharer", "Sharer", "v1.2", "FM-1_900")])
        let older = c.whoIs("FM-1_999", named: EditorInfo.ownName(of: "CARAVEL v0.7.1"))
        XCTAssertEqual(older?.firmware?.id, "caravel")
        XCTAssertEqual(older?.exact, false, "so the list's 0.7.2 is not taken for it")
        XCTAssertEqual(older?.firmware?.versionSaid(in: "CARAVEL v0.7.1"), "0.7.1")
        XCTAssertEqual(c.whoIs("FM-1_999", named: "CARAVEL v0.7.2")?.exact, true)
        XCTAssertEqual(c.whoIs("FM-1_900", named: "SHARER 1.2")?.firmware?.id, "sharer", "the list can write it either way too")
        XCTAssertEqual(c.whoIs("FM-1_900", named: "SHARER 1.2")?.exact, true)
    }

    func testWhatTheListAddsAfterADashIsNotInTheFirmwaresWords() {
        let c = catalog(extra: [Self.entry("mycelium", "MYCELIUM", "1.0-test", "FM-1_900")])
        let w = c.whoIs("FM-1_900", named: "MYCELIUM 1.0")
        XCTAssertEqual(w?.firmware?.id, "mycelium")
        XCTAssertEqual(w?.exact, true)
        XCTAssertEqual(c.whoIs("FM-1_900", named: "MYCELIUM 1.0-other")?.exact, false)
        XCTAssertEqual(c.whoIs("FM-1_900", named: "MYCELIUM 1")?.exact, false, "1 is not 1.0")

        // a dash in the firmware's name is another matter
        let dashed = catalog(extra: [Self.entry("mc1", "MC-1", "1.2.0", "FM-1_900"), Self.entry("minitone", "Mini-Tone", "1.0.5", "FM-1_900")])
        XCTAssertNil(dashed.whoIs("FM-1_900", named: "MC")?.firmware, "a fork saying only MC is not the list's MC-1")
        XCTAssertNil(dashed.whoIs("FM-1_900", named: "Mini")?.firmware)
        XCTAssertEqual(dashed.whoIs("FM-1_900", named: "MC-1 1.2.0")?.exact, true)

        // the list can write the version with its v
        let jiant = catalog(extra: [Self.entry("jiant", "JIANT FM", "V10.9-f46764d", "FM-1_909"), Self.entry("salt", "Salt", "1", "FM-1_909")])
        XCTAssertEqual(jiant.whoIs("FM-1_909", named: "JIANT FM 10.9")?.exact, true)
    }

    func testAFirmwareWhoseNameWasCutIsTheOwnerOfItsNumberAsOnMain() {
        let c = catalog(extra: [Self.entry("choralroot", "ChoralRoot", "0.26.1", "FM-1_920")])
        let said = EditorInfo.wholeName(of: "FELUCCA ChoralRoot 0.26.")
        XCTAssertNil(said)
        XCTAssertEqual(c.whoIs("FM-1_920", named: said)?.exact, true, "not another version")
    }

    func testTheVersionAFirmwareSays() throws {
        let sloop = try XCTUnwrap(catalog().firmware(id: "sloop"))
        XCTAssertEqual(sloop.versionSaid(in: "SLOOP 2.8.3"), "2.8.3")
        XCTAssertEqual(sloop.versionSaid(in: "sloop 3.0"), "3.0")
        XCTAssertNil(sloop.versionSaid(in: "SLOOP"))
        XCTAssertNil(sloop.versionSaid(in: "SLOOP Floyd FM 2.4"))
        XCTAssertNil(sloop.versionSaid(in: "CLIPPER 1.3"))
        XCTAssertNil(sloop.versionSaid(in: nil))
    }

    func testOnlyTheFirmwaresOwnNameAndVersionConfirmAChoice() throws {
        let sloop = try XCTUnwrap(catalog().firmware(id: "sloop"))
        XCTAssertTrue(sloop.isNamed(by: "SLOOP 2.8.4", identity: "FM-1_900"), "the list was out of reach when the backup was made")
        XCTAssertFalse(sloop.isNamed(by: "SLOOP 2.8.3", identity: "FM-1_900"))
        XCTAssertFalse(sloop.isNamed(by: nil, identity: "FM-1_900"))
        XCTAssertFalse(sloop.isNamed(by: "SLOOP 2.8.4", identity: "FM-1_924"))
    }

    func testAFirmwareCanNotBeNamedOutsideTheIdentityItReports() {
        XCTAssertNil(catalog().whoIs("FM-1_900", named: "Felucca 1.8.0")?.firmware)
    }

    func testTwoEntriesWithTheSameNameAndVersionNameNeither() {
        let c = catalog(extra: [Self.entry("sloop2", "SLOOP", "2.8.4", "FM-1_900")])
        XCTAssertNil(c.whoIs("FM-1_900", named: "SLOOP 2.8.4")?.firmware)
    }

    func testAnIdentityOfItsOwnStillNamesItsFirmware() {
        let w = catalog().whoIs("FM-1_918", named: "whatever it says")
        XCTAssertEqual(w?.firmware?.id, "felucca")
        XCTAssertEqual(w?.exact, true)
    }

    // MARK: The list to choose from

    func testTheLikeliestComeFirst() {
        let all = catalog().firmwares(reporting: "FM-1_900")
        XCTAssertEqual(Firmware.likeliestFirst(all, identity: "FM-1_900", reported: nil, lastInstalled: nil).map(\.id), ["hortator", "hortator-bt", "sloop"], "the most installed first")
        XCTAssertEqual(Firmware.likeliestFirst(all, identity: "FM-1_900", reported: nil, lastInstalled: "hortator-bt").first?.id, "hortator-bt")
        XCTAssertEqual(Firmware.likeliestFirst(all, identity: "FM-1_900", reported: "SLOOP 2.4.1", lastInstalled: "hortator-bt").first?.id, "sloop", "what it calls itself counts for more")
    }

    // MARK: What the screens claim

    func testAFirmwareSharingItsIdentityIsNotShownAsRunningOnThatAlone() throws {
        // seedDemo connects "the firmware called felucca", whatever identity the catalogue gives it
        let shared = CatalogStore()
        let both = [Self.entry("felucca", "Felucca", "1.8.0", "FM-1_900"), Self.entry("sloop", "SLOOP", "2.8.4", "FM-1_900")].joined(separator: ",")
        XCTAssertTrue(shared.apply(Data(#"{"firmwares":[\#(both)]}"#.utf8)))
        try withController(shared) { device, _ in
            XCTAssertFalse(device.isRunning(try XCTUnwrap(shared.firmware(id: "felucca"))), "nothing is connected yet")
            device.seedDemo()
            XCTAssertFalse(device.isRunning(try XCTUnwrap(shared.firmware(id: "felucca"))), "the identity can't say")
            XCTAssertFalse(device.isRunning(try XCTUnwrap(shared.firmware(id: "sloop"))))
        }
        let c = catalog()
        try withController(c) { device, _ in
            device.seedDemo()
            XCTAssertTrue(device.isRunning(try XCTUnwrap(c.firmware(id: "felucca"))), "an identity of its own can")
            XCTAssertFalse(device.isRunning(try XCTUnwrap(c.firmware(id: "golana"))))
        }
    }

    func testWhatTheListSaysNowDecidesAboutAnInstaller() {
        var s = aBackup(identity: "FM-1_46001200", name: "FIZZ")
        s.firmwareId = "fizz"
        s.ownInstaller = "https://example.com/old"
        let listed = catalog(extra: [Self.entry("fizz", "FIZZ", "1.0", "FM-1_46001200", install: "https://example.com/new")])
        XCTAssertEqual(listed.ownInstaller(of: s), "https://example.com/new")
        let packageIsEnoughNow = catalog(extra: [Self.entry("fizz", "FIZZ", "1.0", "FM-1_46001200")])
        XCTAssertNil(packageIsEnoughNow.ownInstaller(of: s))
        XCTAssertEqual(catalog().ownInstaller(of: s), "https://example.com/old", "the list lacks it: the backup still knows")
    }

    func testAPackageWithoutACatalogueIsNamedOnceThereIsOne() throws {
        let data = FWSCPackageTests.makePackage(product: "FM-1_924", payload: 1024)
        let none = CatalogStore()
        XCTAssertTrue(none.apply(Data(#"{"firmwares":[]}"#.utf8)))
        try withController(none) { device, library in
            let s = aBackup(identity: "FM-1_924", name: "FM-1_924")
            library.add(s)
            try attach(data, to: s, device: device)
            XCTAssertEqual(library.snapshots.first?.firmwareName, "FM-1_924", "not \"another firmware\" for good")
            XCTAssertEqual(library.snapshots.first?.packageExact, false)
        }
    }

    func testABackupRemembersThatItsPackageNeedsItsOwnInstaller() throws {
        let data = FWSCPackageTests.makePackage(product: "FM-1_46001200", payload: 1024)
        let sha = try FWSCPackage(data: data).sha256
        let c = catalog(extra: [Self.entry("fizz", "FIZZ", "1.0", "FM-1_46001200", sha: sha, install: "https://example.com/install")])
        try withController(c) { device, library in
            let s = aBackup(identity: "FM-1_46001200", name: "FIZZ")
            library.add(s)
            try attach(data, to: s, device: device)
            XCTAssertEqual(library.snapshots.first?.ownInstaller, "https://example.com/install", "whatever becomes of the catalogue")
        }
    }

    func testAFirmwareWithItsOwnInstallerCanNotBeChosen() throws {
        let c = catalog(extra: [Self.entry("fmdj", "FMDj", "1.0", "FM-1_900", install: "https://example.com/install")])
        try withController(c) { device, library in
            let s = aBackup(identity: "FM-1_900")
            library.add(s)
            device.attachFirmware(try XCTUnwrap(c.firmware(id: "fmdj")), to: s)
            XCTAssertNil(device.job, "the package alone is not all of it")
        }
    }

    func testAPackageIsUnconfirmedUnlessTheDeviceNamedIt() {
        let c = catalog()
        var s = aBackup(identity: "FM-1_900")
        XCTAssertFalse(c.packageIsUnconfirmed(in: s), "there is no package yet")
        s.packageFile = "package.fwsc"
        s.packageExact = true
        XCTAssertTrue(c.packageIsUnconfirmed(in: s), "a record from before these fields, or a guess, is not to be believed")
        s.packageConfirmed = true
        XCTAssertFalse(c.packageIsUnconfirmed(in: s))

        var own = aBackup(identity: "FM-1_924", name: "SLOOP Floyd FM")
        own.packageFile = "package.fwsc"
        own.packageExact = true
        XCTAssertFalse(c.packageIsUnconfirmed(in: own))
        own.packageExact = false
        own.version = "2.4"
        XCTAssertFalse(c.packageIsUnconfirmed(in: own), "the list's other version of a firmware it does know")
        own.version = nil
        XCTAssertTrue(c.packageIsUnconfirmed(in: own), "found by its number alone")

        var official = aBackup(identity: "FM-1_016", name: "Official firmware")
        official.packageFile = "package.fwsc"
        official.packageExact = true
        official.version = "V16"
        XCTAssertFalse(c.packageIsUnconfirmed(in: official), "no other firmware has M-VAVE's own number")
    }

    // MARK: Flash chips

    /// The catalogue decides a package's chips only when it says something: a listed package it has gone silent on
    /// keeps what the list said of it before, so "the first FM-1s only" is never lost that way.
    func testASilentListKeepsTheListsEarlierWord() {
        let sha = "silent-\(UUID().uuidString.lowercased())"
        let said = CatalogStore()
        XCTAssertTrue(said.apply(Data(#"{"firmwares":[{"id":"x","name":"X","pkg":"fw/x.fwsc","product":"FM-1_950","sha256":"\#(sha)","chip":"old"}]}"#.utf8)))
        let silent = CatalogStore()
        XCTAssertTrue(silent.apply(Data(#"{"firmwares":[{"id":"x","name":"X","pkg":"fw/x.fwsc","product":"FM-1_950","sha256":"\#(sha)"}]}"#.utf8)))
        withController(silent) { device, _ in
            XCTAssertEqual(device.chipSupport(sha256: sha, product: "FM-1_950"), .old)
            XCTAssertEqual(device.chipSupport(sha256: "", product: "FM-1_950"), .unknown, "no hash, no word")
        }
    }

    /// A list read from the phone's cache can be older than the list's last word: it never writes the app's record
    /// of that word, and its "safe" never overrules a later "the first FM-1s only".
    func testAnOlderCachedListCanNotUndoTheListsLaterOld() {
        let sha = "stale-\(UUID().uuidString.lowercased())"
        let now = CatalogStore()
        XCTAssertTrue(now.apply(Data(#"{"firmwares":[{"id":"x","name":"X","pkg":"fw/x.fwsc","product":"FM-1_950","sha256":"\#(sha)","chip":"old"}]}"#.utf8)))
        let cached = CatalogStore()
        XCTAssertTrue(cached.apply(Data(#"{"firmwares":[{"id":"x","name":"X","pkg":"fw/x.fwsc","product":"FM-1_950","sha256":"\#(sha)","chip":"new"}]}"#.utf8), fresh: false))
        XCTAssertEqual(PackageStore.shared.seenChip(sha), .old, "a cached catalogue's \"safe\" is never written back")
        let dropped = "dropped-\(UUID().uuidString.lowercased())"
        let olderCache = CatalogStore()
        XCTAssertTrue(olderCache.apply(Data(#"{"firmwares":[{"id":"y","name":"Y","pkg":"fw/y.fwsc","product":"FM-1_951","sha256":"\#(dropped)","chip":"old"}]}"#.utf8), fresh: false))
        XCTAssertEqual(PackageStore.shared.seenChip(dropped), .old, "a cached catalogue may still add the first FM-1s only")
        withController(cached) { device, _ in
            XCTAssertEqual(device.chipSupport(sha256: sha, product: "FM-1_950"), .old)
        }
    }

    // MARK: What a package file says

    private func withController(_ catalog: CatalogStore, _ body: (DeviceController, LibraryStore) throws -> Void) rethrows {
        let folder = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("FM1HubSharedIdentity-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = LibraryStore(folder: folder)
        try body(DeviceController(catalog: catalog, library: library, settings: AppSettings()), library)
    }

    /// Attaches a package from a file, as the Backups tab does, and takes the file and its cached copy away after.
    private func attach(_ data: Data, to s: Snapshot, device: DeviceController) throws {
        let pkg = try FWSCPackage(data: data)
        let file = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("\(UUID().uuidString).fwsc")
        try data.write(to: file)
        defer {
            try? FileManager.default.removeItem(at: file)
            if let kept = try? PackageStore.shared.keep(pkg) { try? FileManager.default.removeItem(at: kept) }
        }
        XCTAssertNil(device.attachPackage(to: s, fileURL: file))
    }

    private func aBackup(identity: String, name: String = "one of 3 firmwares that report FM-1_900") -> Snapshot {
        Snapshot(name: "A backup", identity: identity, firmwareId: nil, firmwareName: name, version: nil, product: nil, packageFile: nil,
                 packageSHA256: nil, packageSize: nil, packageExact: false, archiveFile: nil, archiveBytes: nil, archiveObjects: nil)
    }

    func testAPackageOfASharedIdentityIsNotTakenForTheFirstFirmwareOrForExact() throws {
        let data = FWSCPackageTests.makePackage(product: "FM-1_900", payload: 1024)
        try withController(catalog()) { device, library in
            let s = aBackup(identity: "FM-1_900")
            library.add(s)
            try attach(data, to: s, device: device)
            let saved = try XCTUnwrap(library.snapshots.first)
            XCTAssertTrue(saved.hasPackage)
            XCTAssertFalse(saved.packageExact, "the identity says nothing about which firmware it is")
            XCTAssertNil(saved.packageConfirmed)
            XCTAssertNil(saved.firmwareId)
            XCTAssertNotEqual(saved.firmwareName, "Hortator", "not the first with that identity")
        }
    }

    func testAPickedFileDropsTheVersionOfWhatItReplaces() throws {
        let data = FWSCPackageTests.makePackage(product: "FM-1_924", payload: 1024)
        try withController(catalog()) { device, library in
            var s = aBackup(identity: "FM-1_924", name: "SLOOP Floyd FM")
            s.version = "2.4"
            s.firmwareId = "floyd"
            library.add(s)
            try attach(data, to: s, device: device)
            XCTAssertNil(library.snapshots.first?.version, "it is not the list's 2.4: its hash says so")
        }
    }

    func testAFirmwareThatSaidAnotherVersionIsNotExact() throws {
        let data = FWSCPackageTests.makePackage(product: "FM-1_924", payload: 1024)
        try withController(catalog()) { device, library in
            var s = aBackup(identity: "FM-1_924", name: "SLOOP Floyd FM")
            s.reportedName = "SLOOP Floyd FM 2.3"
            library.add(s)
            try attach(data, to: s, device: device)
            XCTAssertEqual(library.snapshots.first?.packageExact, false, "the list says 2.4 and the device said 2.3")
        }
    }

    func testAFirmwaresNameInASentence() {
        let c = catalog()
        XCTAssertEqual(c.firmwareName(of: aBackup(identity: "FM-1_900")), "the firmware of backup “A backup”", "it also goes into History and the Resume card")
        var named = aBackup(identity: "FM-1_900", name: "SLOOP")
        named.firmwareId = "sloop"
        XCTAssertEqual(c.firmwareName(of: named), "SLOOP")
        XCTAssertEqual(c.firmwareName(of: aBackup(identity: "FM-1_924", name: "SLOOP Floyd FM")), "SLOOP Floyd FM")
    }

    func testAPackageClearsTheAppsNoteButNeverTheUsers() throws {
        let data = FWSCPackageTests.makePackage(product: "FM-1_900", payload: 1024)
        try withController(catalog()) { device, library in
            var s = aBackup(identity: "FM-1_900")
            s.packageNote = "the app's word on why there is no package"
            s.notes = "my own note"
            library.add(s)
            try attach(data, to: s, device: device)
            XCTAssertNil(library.snapshots.first?.packageNote, "there is a package now")
            XCTAssertEqual(library.snapshots.first?.notes, "my own note")
        }
    }

    func testAPackageClearsTheNoteOlderVersionsLeftInTheNotes() throws {
        let data = FWSCPackageTests.makePackage(product: "FM-1_900", payload: 1024)
        try withController(catalog()) { device, library in
            var s = aBackup(identity: "FM-1_900")
            s.notes = "No package found for FM-1_900: not in the list"
            library.add(s)
            try attach(data, to: s, device: device)
            XCTAssertEqual(library.snapshots.first?.notes, "")
        }
    }

    func testACustomFirmwareOnAnOfficialLookingNumberIsNotCalledOfficial() throws {
        let data = FWSCPackageTests.makePackage(product: "FM-1_003", payload: 1024)
        let sha = try FWSCPackage(data: data).sha256
        let known = catalog(extra: [Self.entry("bubba", "Bubba", "1.0", "FM-1_003", sha: sha)])
        try withController(known) { device, library in
            let s = aBackup(identity: "FM-1_003")
            library.add(s)
            try attach(data, to: s, device: device)
            let saved = try XCTUnwrap(library.snapshots.first)
            XCTAssertEqual(saved.firmwareName, "Bubba")
            XCTAssertEqual(saved.firmwareId, "bubba")
        }
        let unknownBuild = catalog(extra: [Self.entry("bubba", "Bubba", "1.0", "FM-1_003")])
        try withController(unknownBuild) { device, library in
            let s = aBackup(identity: "FM-1_003")
            library.add(s)
            try attach(data, to: s, device: device)
            XCTAssertNotEqual(library.snapshots.first?.firmwareName, "Official firmware")
            XCTAssertEqual(library.snapshots.first?.packageExact, false)
        }
    }


    func testABackupRecoveredWithoutAnIdentityTakesAnyPackage() throws {
        let data = FWSCPackageTests.makePackage(product: "FM-1_900", payload: 1024)
        try withController(catalog()) { device, library in
            let s = aBackup(identity: "SLOOP 2.8.4", name: "SLOOP 2.8.4")
            library.add(s)
            try attach(data, to: s, device: device)
            let saved = try XCTUnwrap(library.snapshots.first)
            XCTAssertTrue(saved.hasPackage)
            XCTAssertFalse(saved.packageExact)
            XCTAssertEqual(saved.firmwareName, "SLOOP 2.8.4", "not the first firmware with the package's identity")
        }
    }

    func testAPackageTheCatalogueKnowsByItsHashIsNamedButNotConfirmed() throws {
        let data = FWSCPackageTests.makePackage(product: "FM-1_900", payload: 1024)
        let sha = try FWSCPackage(data: data).sha256
        try withController(catalog(extra: [Self.entry("clipper", "Clipper", "1.3", "FM-1_900", sha: sha)])) { device, library in
            let s = aBackup(identity: "FM-1_900")
            library.add(s)
            try attach(data, to: s, device: device)
            let saved = try XCTUnwrap(library.snapshots.first)
            XCTAssertEqual(saved.firmwareId, "clipper")
            XCTAssertEqual(saved.version, "1.3")
            XCTAssertFalse(saved.packageExact, "that this file is Clipper does not make Clipper what was on the device")
            XCTAssertNil(saved.packageConfirmed)
        }
    }

    func testAPackageOfAnIdentityOfItsOwnIsExact() throws {
        let data = FWSCPackageTests.makePackage(product: "FM-1_924", payload: 1024)
        try withController(catalog()) { device, library in
            let s = aBackup(identity: "FM-1_924", name: "SLOOP Floyd FM")
            library.add(s)
            try attach(data, to: s, device: device)
            let saved = try XCTUnwrap(library.snapshots.first)
            XCTAssertTrue(saved.packageExact)
            XCTAssertEqual(saved.firmwareName, "SLOOP Floyd FM")
        }
    }

    func testAPackageOfAnotherIdentityIsRefused() throws {
        let data = FWSCPackageTests.makePackage(product: "FM-1_918", payload: 1024)
        let file = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("\(UUID().uuidString).fwsc")
        try data.write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        try withController(catalog()) { device, library in
            let s = aBackup(identity: "FM-1_900")
            library.add(s)
            XCTAssertNotNil(device.attachPackage(to: s, fileURL: file))
            XCTAssertEqual(library.snapshots.first?.hasPackage, false)
        }
    }

    func testChoosingAFirmwareOfAnotherIdentityDoesNothing() throws {
        let c = catalog()
        try withController(c) { device, library in
            let s = aBackup(identity: "FM-1_900")
            library.add(s)
            device.attachFirmware(try XCTUnwrap(c.firmware(id: "felucca")), to: s)
            XCTAssertNil(device.job, "no job starts for a firmware that does not report this identity")
        }
    }
}
