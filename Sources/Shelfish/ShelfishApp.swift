import SwiftUI
import SwiftData

@main
struct ShelfishApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings {
            PreferencesView()
                .modelContainer(SharedContainer.container)
        }
    }
}

/// Single source of truth for the SwiftData container.
/// Used both by the AppDelegate (for the status item popover) and the Settings scene.
enum SharedContainer {
    static let container: ModelContainer = {
        // The Settings scene reads `container` during App.body evaluation,
        // which fires *before* applicationDidFinishLaunching — so the directory
        // must be created here, not in AppDelegate.
        ShelfFiles.bootstrap()
        let schema = Schema([StashedItem.self])
        let config = ModelConfiguration(schema: schema, url: ShelfFiles.storeURL)
        do {
            return try ModelContainer(for: schema, configurations: [config])
        } catch {
            // Schema can't be migrated (e.g. an old store from a previous
            // build). The shelf is by design temporary, so nuking it on
            // schema mismatch is acceptable — better than refusing to launch.
            NSLog("Shelfish: store load failed (%@), recreating from scratch", "\(error)")
            let basePath = ShelfFiles.storeURL.path
            for suffix in ["", "-wal", "-shm"] {
                try? FileManager.default.removeItem(atPath: basePath + suffix)
            }
            do {
                return try ModelContainer(for: schema, configurations: [config])
            } catch {
                fatalError("Could not create ModelContainer even after reset: \(error)")
            }
        }
    }()
}
