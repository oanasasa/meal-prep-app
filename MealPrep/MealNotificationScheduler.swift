import Foundation
import UserNotifications
import MealPrepCore

/// Schedules the meal-plan notifications: only the daily "cook tonight"
/// reminder (deep-linking to that evening's Cook Mode). Pure MealPrepCore
/// functions compute the content; this turns it into weekly-repeating local
/// notifications and only ever touches its own "meal-" identifiers. Removing
/// that prefix also clears the older shopping, morning-summary and snack
/// reminders.
enum MealNotificationScheduler {

    static func reschedule(model: AppModel, plan: TrainerPlanEntity) async {
        guard let week = model.variantWeek(for: plan) else { return }
        let center = UNUserNotificationCenter.current()
        await removePending(prefix: "meal-", center: center)

        for reminder in NotificationPlanBuilder.cookSessionReminders(for: week) {
            var dc = DateComponents(hour: plan.cookHour, minute: plan.cookMinute)
            dc.weekday = weekday(fromOffset: reminder.session.cookDayOffset)
            ReminderScheduler.add(id: "meal-cook-\(reminder.session.id)", title: reminder.title,
                                 body: reminder.body, dateComponents: dc, center: center,
                                 userInfo: ["route": "cookMode", "sessionID": reminder.session.id])
        }
        // Supplements name each day's lunch, so they follow the plan too.
        await ReminderScheduler.reschedule(plan: plan, week: week)
    }

    /// Once today's cooking is marked done, drop this week's remaining
    /// reminder for it (it repeats again next week).
    static func cancelCookReminder(for sessionID: String) {
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ["meal-cook-\(sessionID)"])
    }
}
