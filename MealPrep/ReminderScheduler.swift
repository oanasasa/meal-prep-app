import Foundation
import UserNotifications
import MealPrepCore

/// Schedules the trainer's supplement + hydration reminders as repeating local
/// notifications (no server). Supplements repeat every day at a fixed time;
/// hydration fires a few spaced times a day.
enum ReminderScheduler {

    static func requestAuthorization() async -> Bool {
        let center = UNUserNotificationCenter.current()
        return (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    /// Rebuild the whole schedule from scratch (call on launch). Only removes
    /// this scheduler's own identifiers ("supp-", "hydration-").
    static func reschedule(hydration: Bool = true) async {
        let center = UNUserNotificationCenter.current()
        await removePending(prefix: "supp-", center: center)
        await removePending(prefix: "hydration-", center: center)

        for supp in Reminders.supplements {
            let t = Reminders.time(for: supp)
            add(id: "supp-\(supp.id)", title: supp.name, body: supp.note,
                dateComponents: DateComponents(hour: t.hour, minute: t.minute), center: center)
        }

        if hydration {
            for (i, t) in Reminders.hydrationTimes.enumerated() {
                add(id: "hydration-\(i)", title: "Hydration 💧",
                    body: "Drink water — goal \(Reminders.hydrationGoalMilliliters / 1000) L today.",
                    dateComponents: DateComponents(hour: t.hour, minute: t.minute), center: center)
            }
        }
    }

    static func add(id: String, title: String, body: String,
                    dateComponents: DateComponents,
                    center: UNUserNotificationCenter, userInfo: [String: String] = [:]) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.userInfo = userInfo
        let trigger = UNCalendarNotificationTrigger(dateMatching: dateComponents, repeats: true)
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }
}

/// Calendar weekday (1 = Sunday … 7 = Saturday) from a Sunday-based plan
/// offset (0 = Sunday … 6 = Saturday; wraps). Shared by every scheduler.
func weekday(fromOffset offset: Int) -> Int {
    ((offset % 7) + 7) % 7 + 1
}

/// Removes every pending request whose identifier starts with `prefix` — so
/// reminders from older schedules (gym days, thaw, nudges) get cleaned up too.
func removePending(prefix: String, center: UNUserNotificationCenter) async {
    let ids = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
    center.removePendingNotificationRequests(withIdentifiers: ids)
}
