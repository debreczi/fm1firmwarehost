import SwiftUI

struct SettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(LibraryStore.self) private var library
    @Environment(CatalogStore.self) private var catalog
    @Environment(DeviceController.self) private var device
    @State private var cacheSize: Int64 = 0
    @State private var confirmClear = false

    var body: some View {
        @Bindable var settings = settings
        NavigationStack {
            List {
                Section {
                    Toggle(isOn: $settings.autoSnapshotBeforeInstall) {
                        Text("Back up before every install")
                        Text("When the running firmware answers Felucca's or SLOOP's backup protocol, its music, settings, projects and samples are saved before the new firmware goes on.").font(.footnote)
                    }
                } header: { Text("Installing") } footer: { Text("Every package that goes on the FM-1 is kept on this phone (about 0.6 MB each), so any firmware you installed can be put back without the network.") }

                Section {
                    Toggle(isOn: $settings.probeAllPorts) {
                        Text("Ask every MIDI port")
                        Text("Normally only ports named like an FM-1 are asked who they are. Turn this on if your firmware names its USB port after itself and the FM-1 is not found.").font(.footnote)
                    }
                    if !settings.chosenPorts.isEmpty {
                        ForEach(settings.chosenPorts, id: \.self) { p in
                            HStack { Text(p); Spacer(); Text("your FM-1").foregroundStyle(Theme.textFaint) }
                        }
                        .onDelete { idx in settings.chosenPorts.remove(atOffsets: idx) }
                    }
                } header: { Text("MIDI") } footer: { Text("Port names you marked as your FM-1. Swipe to forget one.") }

                Section {
                    NavigationLink { FlashChipsView() } label: { Text("Flash chips: what the app checks") }
                } header: { Text("Newer FM-1s") } footer: { Text("A firmware made for the first FM-1s only is never installed on an FM-1 that reports the newer flash chip. When the FM-1 doesn't report its chip, which is most of the time, a red warning comes before every firmware made for the first FM-1s only and every one the app can't place.") }

                Section {
                    LabeledContent("Packages", value: ByteCountFormatter.string(fromByteCount: cacheSize, countStyle: .file))
                    LabeledContent("Backups", value: ByteCountFormatter.string(fromByteCount: library.snapshotsSize(), countStyle: .file))
                    LabeledContent("Catalogue", value: catalog.updated ?? "–")
                    if let e = catalog.error { Text(e).font(.system(size: 13)).foregroundStyle(Theme.warn) }
                    TimelineView(.everyMinute) { _ in
                        LabeledContent("Next refresh", value: catalog.nextFetchText ?? "now")
                    }
                    Button("Delete the package cache", role: .destructive) { confirmClear = true }
                    TimelineView(.everyMinute) { _ in
                        Button("Refresh the catalogue") { Task { await catalog.refresh() } }
                            .disabled(catalog.loading || !catalog.isDue)
                    }
                } header: { Text("Storage") } footer: { Text("The app reads the hub's firmware list at most once a day, as The Firmware Hub asks. Backups are never deleted here: each has its own Delete button. Everything lives on this iPhone; nothing is sent anywhere, there is no account.") }

                Section {
                    LinkRow(icon: "exclamationmark.bubble", title: "Send feedback or report a problem", url: URL(string: "https://torindrax.com/Issues/fm-1-hub")!)
                    LinkRow(icon: "building.columns", title: "The Firmware Hub (the firmware list)", url: HubAPI.site)
                    LinkRow(icon: "book", title: "Knowledge base (install, rescue, backups)", url: HubAPI.knowledgeBase)
                    LinkRow(icon: "person.2", title: "Wall of creators", url: HubAPI.creatorsPage)
                    LinkRow(icon: "arrow.down.circle", title: "M-VAVE downloads (official firmware)", url: HubAPI.stockDownload)
                    LinkRow(icon: "chevron.left.forwardslash.chevron.right", title: "This app on GitHub", url: HubAPI.appRepository)
                } header: { Text("Links") }

                Section {
                    HubCredit()
                    Text("FM-1 Hub for iPhone is an independent app, not The Firmware Hub. It shows the hub's firmware list on your phone and installs firmwares over USB with the same update protocol the hub and M-VAVE's updater use. Each firmware from the hub's list comes from its maker's GitHub release and must match the SHA-256 the hub lists before anything is written. M-VAVE's V15 comes from M-VAVE's own repository on GitHub, their latest firmware from their download server.")
                    Text("Every firmware is its author's work and responsibility. Neither the hub nor this app reviews what a firmware does. Flashing can leave a device needing a rescue: read the knowledge base first and keep the official V15 at hand.")
                    Text("The update and backup protocol code in this app is a port of GPL-3.0 code by Leo Kuroshita (Hügelton Instruments) from the hub's installer and the Felucca web editor, and as carried on in the SLOOP web editor. The app is therefore distributed under the GPL-3.0 too.")
                    Text("FM-1 Hub for iPhone · Copyright (C) 2026 Janos Debreczi. This program comes with ABSOLUTELY NO WARRANTY. It is free software, and you are welcome to redistribute it under the GNU General Public License version 3; the licence and the complete source are in the repository linked above.")
                } header: { Text("About") } footer: { Text("Version \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0") (\(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?")) · not affiliated with M-VAVE or The Firmware Hub") }
                .font(.footnote)
                .foregroundStyle(Theme.textDim)
            }
            .scrollContentBackground(.hidden)
            .hubBackground()
            .navigationTitle("Settings")
            .onAppear { cacheSize = PackageStore.shared.cacheSize() }
            .confirmationDialog("Delete the downloaded packages?", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { PackageStore.shared.clearCache(); device.forgetOfficialAnswer(); cacheSize = PackageStore.shared.cacheSize() }
                Button("Cancel", role: .cancel) {}
            } message: { Text("Packages inside backups are kept. A firmware that is only in the cache can no longer be restored without the network.") }
        }
    }
}
