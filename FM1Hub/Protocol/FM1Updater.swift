// SPDX-License-Identifier: GPL-3.0-only
// Ported from the FM-1 Firmware Hub installer (Copyright (C) 2026 Leo Kuroshita (@kurogedelic), Hügelton Instruments).

import Foundation
import CoreMIDI

/// A found device: its link and what it said it is.
struct FM1Device {
    let link: MIDILink
    let identity: FM1Identity
    let portName: String
    /// Its flash chip's JEDEC ID, when the running firmware reported it.
    var flashID: UInt32? = nil
    /// Its identity came from the full identity request: whole, never a three-digit short form.
    var fullIdentity = false
    /// The MIDI source it answered on.
    var endpoint: MIDIEndpointRef = 0
}

/// The steps of an install, for the progress view.
enum InstallStep: Equatable {
    case start(String)      // the device's identity
    case verify(Int)        // step 1: reads served
    case loader             // waiting for the update loader
    case write(Int)         // step 2: reads served
    case reboot
    case done(String)

    var title: String {
        switch self {
        case .start: return "Starting"
        case .verify: return "Checking the package"
        case .loader: return "Starting the update loader"
        case .write: return "Writing"
        case .reboot: return "Restarting"
        case .done: return "Done"
        }
    }

    /// 0...1 over the reads of a package (step 1, then step 2), as the installers count them.
    var fraction: Double {
        let total = Double(FM1Protocol.step1Reads + FM1Protocol.step2Reads)
        switch self {
        case .start: return 0
        case .verify(let n): return min(Double(n), Double(FM1Protocol.step1Reads)) / total
        case .loader: return Double(FM1Protocol.step1Reads) / total
        case .write(let n): return (Double(FM1Protocol.step1Reads) + min(Double(n), Double(FM1Protocol.step2Reads))) / total
        case .reboot: return 0.98
        case .done: return 1
        }
    }
}

struct ServeResult {
    let served: Int
    let finished: Bool
    let lost: Bool
}

/// Finds FM-1s on the USB MIDI ports and runs the two-step update.
final class FM1Updater {
    let engine: MIDIEngine
    /// Port names the user said are their FM-1 (a firmware that names its port after itself).
    var chosenPorts: Set<String> = []
    /// Probe every MIDI port, not only the names the app knows.
    var probeAll = false
    /// Identities of firmwares built on M-VAVE's own code: they are sent only the plain identity request, as M-VAVE's are.
    var plainOnly: Set<String> = []
    /// The port and flash chip report of the device that came back after an install or a resume.
    private(set) var cameBack: (port: String, flashID: UInt32?, endpoint: MIDIEndpointRef)?
    var log: (String) -> Void = { _ in }
    private var cancelled = false

    init(engine: MIDIEngine = .shared) {
        self.engine = engine
    }

    func cancel() { cancelled = true }

    private func sleep(ms: Int) async {
        try? await Task.sleep(nanoseconds: UInt64(ms) * 1_000_000)
    }

    private func mayProbe(_ name: String) -> Bool {
        probeAll || FM1Protocol.mayProbe(name) || chosenPorts.contains(name)
    }

    /// The plain identity request, then, with `askFull`, the full one where it may be known (see
    /// `FM1Protocol.asksFullIdentity`). A device that does not answer the full one keeps its plain answer. A search for
    /// an update loader doesn't ask: a loader never knows it, and what a firmware it passes over answered is lost anyway.
    func handshake(_ link: MIDILink, tries: Int = 3, askFull: Bool = true) async -> FM1Hello? {
        link.drain()
        var reply: FM1Hello?
        tryLoop: for _ in 0..<tries {
            guard link.send(FM1Protocol.handshakeQuery) else { return nil }
            let end = Date().addingTimeInterval(1.0)
            while Date() < end {
                guard let p = await link.read(timeout: end.timeIntervalSinceNow) else { break }
                if let h = FM1Protocol.parseHello(p) { reply = h; break tryLoop }
            }
        }
        guard let plain = reply else { return nil }
        guard askFull, !plainOnly.contains(plain.identity.text), FM1Protocol.asksFullIdentity(after: plain.identity) else { return plain }
        link.drain()   // an answer to a repeated plain request is not the full one
        guard link.send(FM1Protocol.fullHandshakeQuery) else { return plain }
        let end = Date().addingTimeInterval(0.5)
        while Date() < end {
            guard let p = await link.read(timeout: end.timeIntervalSinceNow) else { break }
            guard let full = FM1Protocol.parseHello(p) else { continue }
            // a reply that says no more than the plain one may be a late copy of it: the full one can still come
            if full.identity.text != plain.identity.text || full.flashID != nil { return FM1Protocol.merge(plain: plain, full: full) }
        }
        return plain
    }

    /// Every in/out pair whose name may be an FM-1 that answers the handshake. The caller closes the link.
    /// `excluding`: MIDI devices never to take (another unit's, during an update).
    func find(_ filter: (FM1Identity) -> Bool, askFull: Bool = true, excluding: Set<MIDIDeviceRef> = []) async -> FM1Device? {
        for src in engine.sources() {
            if !mayProbe(src.name) { continue }
            if !excluding.isEmpty, excluding.contains(engine.device(of: src.endpoint)) { continue }
            guard let dest = engine.destination(for: src.endpoint, named: src.name) else { continue }
            guard let link = engine.open(source: src.endpoint, destination: dest, name: src.name) else { continue }
            if let h = await handshake(link, tries: 2, askFull: askFull), filter(h.identity) {
                log("found \(h.identity.text) on \(src.name)" + (h.flashID.map { ", flash \(FlashChip.hex($0))" } ?? ""))
                return FM1Device(link: link, identity: h.identity, portName: src.name, flashID: h.identity.isLoader ? nil : h.flashID,   // a loader never reports it
                                 fullIdentity: h.full, endpoint: src.endpoint)
            }
            link.close()
            await sleep(ms: 100)
        }
        return nil
    }

    /// The MIDI inputs the installer skipped (another name): the UI offers them as "this is my FM-1".
    func others() -> [String] {
        var seen = Set<String>()
        return engine.sources().map(\.name).filter { !$0.isEmpty && !mayProbe($0) && seen.insert($0).inserted }
    }

    /// Another FM-1 that answers besides this one, on another MIDI device: the app writes to one FM-1 at a time, so
    /// nothing is written while one does. Ports of the same USB device are the same FM-1, and gear of another model
    /// that answers the request is not an FM-1.
    func anotherFM1(than dev: FM1Device) async -> (identity: FM1Identity, port: String)? {
        let mine = engine.device(of: dev.endpoint)
        for src in engine.sources() where src.endpoint != dev.endpoint && mayProbe(src.name) {
            let d = engine.device(of: src.endpoint)
            if d != 0 && d == mine { continue }
            guard let dest = engine.destination(for: src.endpoint, named: src.name),
                  let link = engine.open(source: src.endpoint, destination: dest, name: src.name) else { continue }
            let h = await handshake(link, tries: 2, askFull: false)
            link.close()
            if let h, h.identity.modelWithoutLoader.lowercased() == dev.identity.modelWithoutLoader.lowercased() {
                log("another FM-1 answers: \(h.identity.text) on \(src.name)")
                return (h.identity, src.name)
            }
        }
        return nil
    }

    /// The MIDI inputs there are, for the "not found" message.
    func seen() -> String {
        let names = engine.sources().map { $0.name.isEmpty ? "?" : $0.name }
        return names.isEmpty ? " (MIDI: none)" : " (MIDI: \(names.joined(separator: ", ")))"
    }

    func waitFor(_ filter: @escaping (FM1Identity) -> Bool, ms: Int, askFull: Bool = true,
                 excluding: Set<MIDIDeviceRef> = []) async -> FM1Device? {
        let end = Date().addingTimeInterval(Double(ms) / 1000)
        while Date() < end {
            if cancelled { return nil }
            if let dev = await find(filter, askFull: askFull, excluding: excluding) { return dev }
            await sleep(ms: 1000)
        }
        return nil
    }

    /// Serves read requests until the device asks for one of the finish addresses; stops early when the port
    /// disappears (lost) instead of waiting out idleMs.
    func serve(_ link: MIDILink, image: [UInt8], finish: UInt32, idleMs: Int, onProgress: (Int) -> Void) async throws -> ServeResult {
        var served = 0
        var last = Date()
        while true {
            if cancelled { throw FM1Error.cancelled }
            guard let pkt = await link.read(timeout: 1.0) else {
                if link.lost { return ServeResult(served: served, finished: false, lost: true) }
                if Date().timeIntervalSince(last) * 1000 > Double(idleMs) { return ServeResult(served: served, finished: false, lost: false) }
                continue
            }
            guard let r = FM1Protocol.parseRequest(pkt) else { continue }
            last = Date()
            if r.address == FM1Protocol.finishStep1 || r.address == FM1Protocol.finishStep2 {
                link.send(FM1Protocol.successResponse(address: r.address))
                if r.address == finish { return ServeResult(served: served, finished: true, lost: false) }
                continue
            }
            let addr = Int(r.address)
            if r.length > FM1Protocol.maxData || addr + r.length > image.count {
                throw FM1Error.badRequest(String(format: "Bad request %X+%d", r.address, r.length))
            }
            await sleep(ms: 10)
            let chunk = Array(image[addr..<(addr + r.length)])
            if !link.send(FM1Protocol.response(address: r.address, data: chunk, flags: r.flags)) {
                return ServeResult(served: served, finished: false, lost: true)
            }
            served += 1
            onProgress(served)
        }
    }

    /// Called at the point of no return: the device this attempt found has been checked, and the next thing that
    /// happens is a write. The identity handed over is that device's own, so a caller recording what it is about to
    /// do records something it has just seen rather than something it remembers. Throwing aborts the attempt with
    /// nothing written. The device comes with its flash chip's ID when it reported one.
    typealias BeforeWriting = @MainActor (FM1Device) throws -> Void

    /// Full install: running firmware -> loader -> new firmware. Returns the identity the device reports after.
    func install(image: [UInt8], product: String, beforeWriting: BeforeWriting = { _ in },
                 onStep: @escaping (InstallStep) -> Void) async throws -> String {
        guard let dev = await find({ !$0.isLoader }) else {
            if cancelled { throw FM1Error.cancelled }
            throw FM1Error.notFound("FM-1 not found (USB cable, and no other app using it?)" + seen())
        }
        let model = product.split(separator: "_").first.map(String.init) ?? product
        if dev.identity.model != model {
            dev.link.close()
            throw FM1Error.model("The device is \(dev.identity.text), the package is for \(product).")
        }
        if let other = await anotherFM1(than: dev) {
            dev.link.close()
            throw FM1Error.several("Another FM-1 answers too (\(other.identity.text) on \(other.port)): nothing was written. Connect one FM-1 at a time; if that is this same FM-1 over Bluetooth or through another app, disconnect it there.")
        }
        if cancelled {
            dev.link.close()
            throw FM1Error.cancelled
        }
        do {
            try await beforeWriting(dev)
        } catch {
            dev.link.close()
            throw error
        }
        // the MIDI devices here now besides this FM-1: an FM-1 on one of them is another unit, never taken for this
        // one's update loader or for this one coming back
        let mine = engine.device(of: dev.endpoint)
        let present = Set(engine.sources().map { engine.device(of: $0.endpoint) }).subtracting([mine, 0])
        onStep(.start(dev.identity.text))
        dev.link.send(FM1Protocol.upgrade)
        await sleep(ms: 2000)
        let s1: ServeResult
        do {
            s1 = try await serve(dev.link, image: image, finish: FM1Protocol.finishStep1, idleMs: 8000) { onStep(.verify($0)) }
        } catch {
            dev.link.close()
            throw error
        }
        dev.link.close()   // before the FM-1 restarts as the loader
        if !s1.finished {
            let what = s1.lost ? "was disconnected" : "stopped"
            let msg = "The device \(what) after \(s1.served) requests: nothing was written."
            if s1.lost { throw FM1Error.lost(msg) }
            // the running firmware never started the update: how a newer FM-1 on a first-FM-1 firmware looks
            throw s1.served == 0 ? FM1Error.noRequests(msg) : FM1Error.stopped(msg)
        }
        onStep(.loader)
        await sleep(ms: 3000)
        guard let ota = await waitFor({ $0.isLoader }, ms: 30000, askFull: false, excluding: present) else {
            if cancelled { throw FM1Error.cancelled }
            let now = await find({ _ in true }, askFull: false)
            now?.link.close()
            let why = "step 1: \(s1.served) reads; " + (now != nil ? "the FM-1 restarted as \(now!.identity.text), not in update mode" : "no FM-1 answers")
            if now != nil {
                throw FM1Error.noLoader("The update loader did not appear (\(why))\(seen()). Hold OCT− while switching on to start it in update mode, then press Install again.")
            }
            throw FM1Error.noLoader("The update loader did not appear (\(why))\(seen()). Replug the USB cable and press Install again: the device stays in update mode until it is finished.")
        }
        if ota.identity.modelWithoutLoader.lowercased() != model.lowercased() {
            ota.link.close()
            throw FM1Error.stopped("An update loader for another model answered (\(ota.identity.text)), the package is for \(product): the update stopped before writing.")
        }
        let s2 = try await write(ota, image: image, onStep: onStep)
        if !s2.finished {
            let what = s2.lost ? "was disconnected" : "stopped"
            let msg = "The loader \(what) after \(s2.served) requests. Replug and press Install again to resume."
            throw s2.lost ? FM1Error.lost(msg) : FM1Error.stopped(msg)
        }
        onStep(.reboot)
        await sleep(ms: 3000)
        guard let back = await waitFor({ !$0.isLoader }, ms: 40000, excluding: present) else {
            throw FM1Error.noReturn("The device did not come back: power-cycle it.")
        }
        back.link.close()
        cameBack = (back.portName, back.flashID, back.endpoint)
        if !FM1Identity.answers(back.identity.text, for: product, full: back.fullIdentity) {
            throw FM1Error.mismatch("Installed, but the device reports \(back.identity.text).")
        }
        onStep(.done(back.identity.text))
        return back.identity.text
    }

    /// Step 2 with the loader found by find()/waitFor().
    func write(_ ota: FM1Device, image: [UInt8], onStep: @escaping (InstallStep) -> Void) async throws -> ServeResult {
        ota.link.send(FM1Protocol.upgrade)
        await sleep(ms: 2000)
        defer { ota.link.close() }
        return try await serve(ota.link, image: image, finish: FM1Protocol.finishStep2, idleMs: 180000) { onStep(.write($0)) }
    }

    /// How far a resume got. The caller needs to tell `noLoader` from `interrupted`: the first means not a byte was
    /// sent and the device was never touched, the second means the write had begun.
    enum ResumeOutcome: Equatable {
        case noLoader
        case interrupted
        case written(String)
    }

    /// Resume: the device is already in update mode (loader). `expectedProduct` is the identity the package carries
    /// and is always verified against the restarted device. `stockLoader` says whose loader may be resumed: by
    /// default only the standard one, because another firmware's loader may lay the image out differently; a package of
    /// the official family is written from the official loader, as M-UPGRADE would.
    func resume(image: [UInt8], expectedProduct: String, stockLoader: Bool, beforeWriting: BeforeWriting = { _ in },
                onStep: @escaping (InstallStep) -> Void) async throws -> ResumeOutcome {
        guard let ota = await find({ $0.isLoader }, askFull: false) else {
            if cancelled { throw FM1Error.cancelled }
            return .noLoader
        }
        if !ota.identity.isHubLoader && !stockLoader {
            ota.link.close()
            throw FM1Error.foreign("The FM-1 is in the update mode of another firmware (\(ota.identity.text)): finish that update with its own updater. If it is M-VAVE's update mode, Back to V15 can write M-VAVE's own firmware from it.")
        }
        let model = expectedProduct.split(separator: "_").first.map(String.init) ?? expectedProduct
        if ota.identity.modelWithoutLoader.lowercased() != model.lowercased() {
            ota.link.close()
            throw FM1Error.model("The device in update mode is \(ota.identity.text), the package is for \(expectedProduct): nothing was written.")
        }
        if let other = await anotherFM1(than: ota) {
            ota.link.close()
            throw FM1Error.several("Another FM-1 answers too (\(other.identity.text) on \(other.port)): nothing was written. Connect one FM-1 at a time; if that is this same FM-1 over Bluetooth or through another app, disconnect it there.")
        }
        if cancelled {
            ota.link.close()
            throw FM1Error.cancelled
        }
        do {
            try await beforeWriting(ota)
        } catch {
            ota.link.close()
            throw error
        }
        // the MIDI devices here now besides this FM-1: an FM-1 on one of them is another unit, never taken for this one
        let mine = engine.device(of: ota.endpoint)
        let present = Set(engine.sources().map { engine.device(of: $0.endpoint) }).subtracting([mine, 0])
        let s2 = try await write(ota, image: image, onStep: onStep)
        if !s2.finished { return .interrupted }
        // Every package, not only the official ones: a write counts as finished when the device comes back and says
        // what it is. Reporting success without asking would let a device still stuck in the loader look recovered.
        onStep(.reboot)
        await sleep(ms: 3000)
        guard let back = await waitFor({ !$0.isLoader }, ms: 40000, excluding: present) else {
            throw FM1Error.noReturn("The FM-1 did not come back after the write: power-cycle it.")
        }
        back.link.close()
        cameBack = (back.portName, back.flashID, back.endpoint)
        if !FM1Identity.answers(back.identity.text, for: expectedProduct, full: back.fullIdentity) {
            throw FM1Error.mismatch("Written, but the FM-1 reports \(back.identity.text).")
        }
        onStep(.done(back.identity.text))
        return .written(back.identity.text)
    }

    /// Is a loader waiting (an interrupted update)?
    func loaderPresent() async -> FM1Identity? {
        guard let ota = await find({ $0.isLoader }, askFull: false) else { return nil }
        ota.link.close()
        return ota.identity
    }
}
