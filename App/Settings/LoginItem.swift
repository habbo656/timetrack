import Foundation
import ServiceManagement

/// Launch at login (spec #5, story 33) through the system login item service: registers the app itself.
@MainActor
enum LoginItem {
    /// Whether the user has to allow Timetrack in System Settings › General › Login Items first.
    static var needsApproval: Bool {
        SMAppService.mainApp.status == .requiresApproval
    }

    /// Whether the app is registered and starts at login.
    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    /// Registers or unregisters the app. Once registered, a login item the user switched off in System Settings
    /// (`requiresApproval`) is left alone, so the app never fights the user's choice there.
    static func apply(_ launchesAtLogin: Bool) {
        let service = SMAppService.mainApp
        do {
            switch (launchesAtLogin, service.status) {
            case (true, .notRegistered), (true, .notFound): try service.register()
            case (false, .enabled), (false, .requiresApproval): try service.unregister()
            default: break
            }
        } catch {
            NSLog("Timetrack: cannot change the login item: \(error)")
        }
    }

    static func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
