import Foundation
import UserNotifications

/// Shows the no-timer reminder (spec #5, stories 26–27; ticket #20) as a user notification with a "Start" action.
/// TimetrackCore decides when it is due; this only asks for permission, posts it and handles the answer.
@MainActor
final class ReminderNotifier: NSObject, UNUserNotificationCenterDelegate {
    nonisolated private static let category = "noTimerReminder"
    nonisolated private static let startAction = "start"

    /// Called when the user picks "Start" or clicks the notification.
    private let openInputLine: () -> Void

    init(openInputLine: @escaping () -> Void) {
        self.openInputLine = openInputLine
    }

    /// Registers the "Start" action and receives the answers; call at launch, so that an answer that launched the
    /// app is not lost.
    func start() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        let start = UNNotificationAction(identifier: Self.startAction,
                                         title: String(localized: "reminder.action.start", defaultValue: "Start"),
                                         options: [.foreground])
        center.setNotificationCategories([UNNotificationCategory(identifier: Self.category, actions: [start], intentIdentifiers: [])])
    }

    /// Asks the user once for permission to show notifications; later calls do nothing.
    func requestAuthorization() {
        Task { await askForAuthorization() }
    }

    /// The same, returning whether notifications are allowed.
    @discardableResult
    func askForAuthorization() async -> Bool {
        do {
            return try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        } catch {
            NSLog("Timetrack: cannot ask for notification permission: \(error)")
            return false
        }
    }

    /// What the user has answered so far, without asking.
    func permission() async -> IntroductionModel.Notifications {
        switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
        case .notDetermined: .notAsked
        case .denied: .denied
        default: .allowed
        }
    }

    /// Shows the reminder and removes earlier ones from Notification Center. Each has its own identifier: under a
    /// reused one, macOS may update the earlier notification silently, without a banner or sound.
    func post() {
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Nothing is being tracked")
        content.body = String(localized: "You are working without a running timer. Start an Activity so the time counts.")
        content.categoryIdentifier = Self.category
        content.sound = .default
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        let center = UNUserNotificationCenter.current()
        center.removeAllDeliveredNotifications() // the app posts no other notifications
        center.add(request) { error in
            if let error { NSLog("Timetrack: cannot show the reminder: \(error)") }
        }
    }

    // MARK: UNUserNotificationCenterDelegate

    /// A menu bar app always counts as frontmost; show the banner anyway.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification)
        async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let action = response.actionIdentifier
        guard action == Self.startAction || action == UNNotificationDefaultActionIdentifier else { return }
        await MainActor.run { openInputLine() }
    }
}
