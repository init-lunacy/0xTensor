import AppKit
import UserNotifications

/// A single owner per observer; notification copy is deliberately fixed and content-free.
@MainActor final class PresenceNotifications: NSObject, UNUserNotificationCenterDelegate {
    private var center: UNUserNotificationCenter? {
        guard Bundle.main.bundleURL.pathExtension == "app" else { return nil }
        return UNUserNotificationCenter.current()
    }
    private var attempted: Set<UUID> = []
    private var identifiers: [String] = []
    var locked = false
    var sessionActive = true
    var reopen: (() -> Void)?

    func connect(reopen: @escaping () -> Void) {
        self.reopen = reopen
        center?.delegate = self
    }
    func privacyChanged(locked: Bool, sessionActive: Bool) {
        self.locked = locked
        self.sessionActive = sessionActive
        if locked || !sessionActive {
            center?.removePendingNotificationRequests(withIdentifiers: identifiers)
            center?.removeDeliveredNotifications(withIdentifiers: identifiers)
        }
    }
    func complete(_ event: PresenceActivity) async {
        guard attempted.insert(event.id).inserted, let center else { return }
        let optedIn = UserDefaults.standard.bool(forKey: event.category.notificationKey)
        let settings = await center.notificationSettings()
        // Recheck privacy and foreground state after the authorization await.
        guard
            PresenceNotificationPolicy.shouldDeliver(
                outcome: event.outcome, optedIn: optedIn,
                appActive: NSApp.isActive, locked: locked, sessionActive: sessionActive,
                authorized: settings.authorizationStatus == .authorized
            ), UserDefaults.standard.bool(forKey: event.category.notificationKey)
        else { return }
        let content = UNMutableNotificationContent()
        content.title = "0xTensor"
        content.body = event.label + ". Open 0xTensor to continue."
        content.threadIdentifier = "0xTensor.activity"
        let id = "presence." + event.id.uuidString
        identifiers.append(id)
        try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
        if locked || !sessionActive {
            center.removePendingNotificationRequests(withIdentifiers: [id])
            center.removeDeliveredNotifications(withIdentifiers: [id])
        }
    }
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier else { return }
        await MainActor.run { self.reopen?() }
    }
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions { [] }

    static func requestAuthorization() async -> String {
        guard Bundle.main.bundleURL.pathExtension == "app" else {
            return "Notification permission is available in the installed app."
        }
        let center = UNUserNotificationCenter.current()
        do {
            let allowed = try await center.requestAuthorization(options: [.alert])
            return allowed
                ? "Notifications allowed. Choose the activities below."
                : "Notifications are off. Allow 0xTensor in System Settings → Notifications."
        } catch { return "Notifications are unavailable. Check System Settings → Notifications." }
    }
}
