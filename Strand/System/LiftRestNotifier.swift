import Foundation
import UserNotifications

/// The notification that says a rest is over, for a session run without a strap on or with the phone locked.
///
/// Handed to the system when the rest starts, so it arrives on time whether or not NOOP is still running, and
/// taken back when the rest changes or ends early.
enum LiftRestNotifier {
    static let requestId = "lift-rest-over"

    /// Ask when the option is switched on, so the system dialog appears then and not in the middle of a set.
    /// `completion` runs on the main queue with whether notifications are allowed.
    static func requestAuthorization(_ completion: @escaping (Bool) -> Void) {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
            DispatchQueue.main.async { completion(granted) }
        }
    }

    /// Schedule `alert`, replacing the previous one; nil only takes the previous one back.
    static func schedule(_ alert: LiftSessionController.RestAlert?) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [requestId])
        center.removeDeliveredNotifications(withIdentifiers: [requestId])
        guard let alert, LiftSessionPrefs.restAlert() else { return }
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Rest over")
        content.body = alert.next
        content.sound = .default
        let delay = Date(timeIntervalSince1970: TimeInterval(alert.endsAt)).timeIntervalSinceNow
        guard delay > 0 else { return }
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false)
        center.add(UNNotificationRequest(identifier: requestId, content: content, trigger: trigger))
    }
}
