import Foundation
import UserNotifications
import MealPrepCore

/// Schedules the meal-plan notifications: the weekly shopping list, a daily
/// "time to cook" reminder (deep-linking to that day's Cook Mode), morning
/// meal summaries and the daily snack reminder. Pure MealPrepCore functions
/// compute the content; this turns it into weekly-repeating local
/// notifications and only ever touches its own "meal-" identifiers.
enum MealNotificationScheduler {

    /// Shopping happens once a week, the day before the Sunday prep.
    static let shoppingDayOffset = 6   // Saturday

    static func reschedule(model: AppModel, plan: TrainerPlanEntity) async {
        guard let week = model.variantWeek(for: plan) else { return }
        let center = UNUserNotificationCenter.current()
        // Clears this scheduler's old reminders too (thaw, pre-gym, nudges).
        await removePending(prefix: "meal-", center: center)

        // Weekly shopping list.
        let itemCount = model.groceryItems(for: plan).count
        var groceryDC = DateComponents(hour: plan.groceryHour, minute: plan.groceryMinute)
        groceryDC.weekday = weekday(fromOffset: shoppingDayOffset)
        ReminderScheduler.add(id: "meal-grocery", title: "Shopping list ready",
                             body: NotificationPlanBuilder.groceryNotificationBody(itemCount: itemCount),
                             dateComponents: groceryDC, center: center, userInfo: ["route": "grocery"])

        // Morning meal summary, every day.
        for summary in NotificationPlanBuilder.morningSummaries(for: week) {
            var dc = DateComponents(hour: plan.morningSummaryHour, minute: plan.morningSummaryMinute)
            dc.weekday = weekday(fromOffset: summary.dayOffset)
            ReminderScheduler.add(id: "meal-morning-\(summary.dayOffset)", title: summary.title,
                                 body: summary.body, dateComponents: dc, center: center)
        }

        // Daily cooking reminder → that day's Cook Mode.
        for reminder in NotificationPlanBuilder.cookSessionReminders(for: week) {
            var dc = DateComponents(hour: plan.cookHour, minute: plan.cookMinute)
            dc.weekday = weekday(fromOffset: reminder.session.cookDayOffset)
            ReminderScheduler.add(id: "meal-cook-\(reminder.session.id)", title: reminder.title,
                                 body: reminder.body, dateComponents: dc, center: center,
                                 userInfo: ["route": "cookMode", "sessionID": reminder.session.id])
        }

        // Daily snack: eat the planned snack instead of sweets.
        if plan.preGymSnackEnabled {
            for r in NotificationPlanBuilder.snackReminders(for: week) {
                var dc = DateComponents(hour: plan.snackHour, minute: plan.snackMinute)
                dc.weekday = weekday(fromOffset: r.dayOffset)
                ReminderScheduler.add(id: "meal-snack-\(r.dayOffset)", title: r.title,
                                     body: r.body, dateComponents: dc, center: center)
            }
        }
    }

    /// Once today's cooking is marked done, drop this week's remaining
    /// reminder for it (it repeats again next week).
    static func cancelCookReminder(for sessionID: String) {
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ["meal-cook-\(sessionID)"])
    }
}
