import Foundation
import UserNotifications
import MealPrepCore

/// Schedules the two daily supplement notifications as repeating local
/// notifications (no server): the morning stack, and omega-3 + DHA right after
/// lunch (which names that day's lunch, so it repeats per weekday).
enum ReminderScheduler {

    static func requestAuthorization() async -> Bool {
        let center = UNUserNotificationCenter.current()
        return (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    /// Rebuild the schedule from scratch. Also clears old reminders from
    /// earlier versions (one per supplement, hydration).
    static func reschedule(plan: TrainerPlanEntity, week: VariantWeek?) async {
        let center = UNUserNotificationCenter.current()
        await removePending(prefix: "supp-", center: center)
        await removePending(prefix: "hydration-", center: center)

        add(id: "supp-morning", title: SupplementSlot.morning.title,
            body: Reminders.notificationBody(for: .morning),
            dateComponents: DateComponents(hour: plan.morningSupplementHour, minute: plan.morningSupplementMinute),
            center: center)

        for offset in 0...6 {
            let lunch = week?.day(offset)?.meals.first { $0.meal.mealType == .lunch }?.meal.name
            var dc = DateComponents(hour: plan.lunchSupplementHour, minute: plan.lunchSupplementMinute)
            dc.weekday = weekday(fromOffset: offset)
            add(id: "supp-lunch-\(offset)", title: SupplementSlot.afterLunch.title,
                body: Reminders.notificationBody(for: .afterLunch, lunchName: lunch),
                dateComponents: dc, center: center)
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
