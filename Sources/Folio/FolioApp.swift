import SwiftUI

@main
struct FolioApp: App {
    @State private var model = AppModel(folder: .applicationSupportDirectory.appending(path: "Folio", directoryHint: .isDirectory))
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .preferredColorScheme(.light)
                .onOpenURL { url in
                    Task { await model.add([url]) }
                }
                .onChange(of: phase) { _, new in
                    if new != .active { model.save() }
                }
        }
    }
}
