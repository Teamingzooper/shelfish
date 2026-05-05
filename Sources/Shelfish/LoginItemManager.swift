import Foundation
import ServiceManagement

/// Wraps `SMAppService.mainApp` so the rest of the app doesn't have to know
/// about ServiceManagement. Setting the toggle on registers Shelfish to
/// launch automatically at login; setting it off unregisters.
///
/// Notes:
/// - Requires the .app to live in /Applications/. From `swift run` the
///   register call will succeed but won't have any effect at next login.
/// - On first registration macOS may prompt the user (status briefly enters
///   `.requiresApproval`); we treat that as "on" optimistically.
@MainActor
enum LoginItemManager {

    static var isEnabled: Bool {
        switch SMAppService.mainApp.status {
        case .enabled, .requiresApproval: return true
        case .notFound, .notRegistered:   return false
        @unknown default:                  return false
        }
    }

    @discardableResult
    static func setEnabled(_ enabled: Bool) -> Bool {
        let service = SMAppService.mainApp
        do {
            if enabled {
                guard service.status != .enabled else { return true }
                try service.register()
            } else {
                guard service.status != .notRegistered else { return true }
                try service.unregister()
            }
            return true
        } catch {
            NSLog("Shelfish: SMAppService toggle (%@) failed: %@",
                  enabled ? "register" : "unregister", "\(error)")
            return false
        }
    }
}
