import Foundation
import UserNotifications

/// Local review reminders. Nothing leaves the device.
enum ReviewReminder {
    static let identifier = "zmf.daily-review"

    static func requestAuthorization() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound])) ?? false
    }

    /// Schedules (or replaces) a daily reminder with the current due count and forgotten words.
    static func schedule(hour: Int, dueCount: Int, forgottenCount: Int, languageName: String) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        let content = UNMutableNotificationContent()
        content.title = "Time for your language training"
        if dueCount > 0 {
            content.body = "\(dueCount) review\(dueCount == 1 ? "" : "s") due" +
                (forgottenCount > 0 ? ", including \(forgottenCount) word\(forgottenCount == 1 ? "" : "s") you're starting to forget" : "") +
                ". Keep your \(languageName) memory strong."
        } else {
            content.body = "A few minutes of \(languageName) keeps your streak alive."
        }
        content.sound = .default
        var comps = DateComponents()
        comps.hour = hour
        comps.minute = 0
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
        try? await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
    }

    static func cancel() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [identifier])
    }
}
