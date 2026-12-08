import SwiftUI

/// Which flash chips a firmware works on, as a chip on its card. M-VAVE's own runs on both; a package tested on both
/// chips says so; one with no chip check found in it is flagged.
struct ChipSupportChip: View {
    let support: ChipSupport
    var filled = false

    var body: some View {
        switch support {
        case .new, .official: Chip(text: "newer FM-1s too", icon: "checkmark", tint: Theme.ok, filled: filled)
        case .old: Chip(text: "first FM-1s only", icon: "exclamationmark.triangle", tint: Theme.warn, filled: filled)
        case .any: Chip(text: "Both chips", icon: "checkmark", tint: Theme.ok, filled: filled)
        case .unknown: Chip(text: "No chip check", icon: "exclamationmark.triangle", tint: Theme.warn, filled: filled)
        }
    }

    /// The Flash chip line of a firmware's facts, in words.
    static func fact(_ support: ChipSupport) -> String? {
        switch support {
        case .new: return "Every FM-1, the newer chip too"
        case .old: return "The first FM-1s only"
        case .unknown: return "No chip check in this firmware"
        case .official: return "Every FM-1 (M-VAVE's own)"
        case .any: return "Tested on both chips"
        }
    }
}

/// One firmware as a card: its screen, the facts that matter, the Install key.
struct FirmwareCard: View {
    @Environment(DeviceController.self) private var device
    @Environment(CatalogStore.self) private var catalog
    let firmware: Firmware
    let installCount: Int
    let onInstall: () -> Void

    var body: some View {
        let c = Look.colour(for: firmware.id)
        let _ = catalog.revoked   // the withdrawn state below follows the list
        let cached = PackageStore.shared.isCached(firmware)
        let shared = firmware.isShared
        let onDevice = device.isRunning(firmware)
        VStack(alignment: .leading, spacing: 0) {
            NavigationLink(value: firmware) {
                VStack(alignment: .leading, spacing: 10) {
                    ZStack(alignment: .topTrailing) {
                        HubImage(url: shared ? firmware.imageURL : nil, tint: c, wide: Look.wide.contains(firmware.id))
                            .frame(height: Look.wide.contains(firmware.id) ? 150 : 120).frame(maxWidth: .infinity).clipped()
                        HStack(spacing: 6) {
                            if onDevice { Chip(text: "on your FM-1", icon: "checkmark", tint: Theme.ok, filled: true) }
                            if firmware.beta && !firmware.isDevOnly { Chip(text: "beta", tint: Theme.warn, filled: true) }
                            if cached { Chip(text: "offline", icon: "arrow.down.circle", tint: .white) }
                        }
                        .padding(10)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(firmware.name).font(.system(size: 20, weight: .bold, design: .rounded))
                            Text(firmware.version).font(.system(size: 14, weight: .medium, design: .rounded)).foregroundStyle(c)
                            Spacer()
                            Text("by \(firmware.author)").font(.system(size: 13, design: .rounded)).foregroundStyle(Theme.textDim).lineLimit(1)
                        }
                        HStack(spacing: 6) {
                            ForEach(firmware.allKinds, id: \.self) { k in Chip(text: Kinds.label(k), icon: Kinds.icon(k), tint: k == "vintage" ? Theme.warm : c) }
                            if let h = firmware.hid, !h.kinds.isEmpty { Chip(text: "USB \(h.kinds.joined(separator: "/"))", icon: "keyboard", tint: Theme.warn) }
                            ChipSupportChip(support: device.chipSupport(sha256: firmware.sha256, product: firmware.product))
                        }
                        if shared { Text(firmware.what).font(.system(size: 14)).foregroundStyle(.white.opacity(0.82)).lineLimit(3).multilineTextAlignment(.leading) }
                        HStack(spacing: 10) {
                            if let s = firmware.stars { Label(s.formatted(), systemImage: "star") }
                            if let d = firmware.date { Label(d.dayText, systemImage: "calendar") }
                            Text(firmware.sizeText)
                            if installCount > 0 { Label("\(installCount)× by you", systemImage: "iphone") }
                        }
                        .font(.system(size: 12, design: .rounded)).foregroundStyle(Theme.textFaint).lineLimit(1)
                    }
                    .padding(.horizontal, 14)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            HStack(spacing: 10) {
                if let why = firmware.withdrawnReason {
                    Text(why).font(.system(size: 13, design: .rounded)).foregroundStyle(Theme.warn).frame(maxWidth: .infinity)
                } else if firmware.needsOwnInstaller, let u = firmware.install.flatMap(URL.init) {
                    Link(destination: u) { Label("Install with its own installer", systemImage: "arrow.up.right.square") }
                        .buttonStyle(SecondaryButtonStyle())
                } else if !shared || (!firmware.hasMakerDownload && !cached) {
                    // the app downloads packages only from their makers' GitHub releases, and not those their makers keep from sharing
                    if let u = firmware.makerPage {
                        Link(destination: u) { Label("Get it from its maker", systemImage: "arrow.up.right.square") }
                            .buttonStyle(SecondaryButtonStyle())
                    } else {
                        Text("No GitHub release to install from").font(.system(size: 13, design: .rounded)).foregroundStyle(Theme.textFaint)
                            .frame(maxWidth: .infinity)
                    }
                } else {
                    Button(action: onInstall) { Label(onDevice ? "Install again" : "Install", systemImage: "bolt.fill") }
                        .buttonStyle(PrimaryButtonStyle(tint: c)).disabled(device.isBusy)
                }
                NavigationLink(value: firmware) { Image(systemName: "info.circle") }
                    .buttonStyle(IconButtonStyle())
                    .accessibilityLabel("Details")
            }
            .padding(14)
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        .card(tint: c)
    }
}
