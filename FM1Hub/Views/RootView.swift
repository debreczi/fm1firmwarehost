import SwiftUI

struct RootView: View {
    @Environment(DeviceController.self) private var device
    @Environment(CatalogStore.self) private var catalog
    @Environment(AppSettings.self) private var settings
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        @Bindable var device = device
        @Bindable var settings = settings
        TabView(selection: $settings.tab) {
            FirmwareListView()
                .tabItem { Label("Firmwares", systemImage: "square.grid.2x2.fill") }
                .tag(0)
            DeviceView()
                .tabItem { Label("FM-1", systemImage: "cable.connector") }
                .tag(1)
            BackupsView()
                .tabItem { Label("Backups", systemImage: "externaldrive.fill") }
                .tag(2)
            HistoryView()
                .tabItem { Label("History", systemImage: "clock.arrow.circlepath") }
                .tag(3)
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape.fill") }
                .tag(4)
        }
        .fullScreenCover(isPresented: Binding(get: { !self.settings.disclaimerAccepted }, set: { _ in })) {
            DisclaimerView()
        }
        .sheet(isPresented: $device.showJobSheet) {
            JobSheet()
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .interactiveDismissDisabled(device.isBusy)
        }
        .task { await catalog.refresh() }
        .onChange(of: scenePhase) { _, phase in
            // back after hours or days: M-VAVE's firmware, and the firmware list when it is older than 6 hours
            if phase == .active { device.refreshOfficial(); Task { await catalog.refresh() } }
        }
    }
}
