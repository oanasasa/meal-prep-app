import Foundation

/// The morning meal-summary notification for one day.
public struct MorningSummaryContent: Equatable, Sendable {
    public let dayOffset: Int
    public let title: String
    public let body: String
}

/// A cook-session reminder, carrying the session id so the app can deep-link
/// straight into Cook Mode for it.
public struct CookSessionReminderPlan: Identifiable, Equatable, Sendable {
    public var id: String { session.id }
    public let session: CookSession
    public let title: String
    public let body: String
}

/// Daily afternoon snack nudge: eat the planned snack instead of sweets.
public struct SnackReminderPlan: Identifiable, Equatable, Sendable {
    public var id: String { "snack-\(dayOffset)" }
    public let dayOffset: Int
    public let title: String
    public let body: String
}

/// Pure computation of what meal-plan notifications a week implies. Actual
/// scheduling (UNUserNotificationCenter) lives in the app layer, mirroring how
/// Reminders/ReminderScheduler split for supplements.
public enum NotificationPlanBuilder {

    public static func morningSummaries(for week: VariantWeek) -> [MorningSummaryContent] {
        week.days.map { day in
            let mains = day.meals.filter { $0.meal.mealType == .lunch || $0.meal.mealType == .dinner }
            let parts = mains.map {
                "\($0.meal.mealType.displayName.lowercased()) = \($0.meal.name) (\(Int($0.herMacros.kcal.rounded())) kcal)"
            }
            let body = parts.isEmpty ? "No batch meals today — enjoy your rest day." : parts.joined(separator: ", ")
            return MorningSummaryContent(dayOffset: day.dayOffset,
                                         title: "Today · \(CookScheduler.weekdayName(forOffset: day.dayOffset))",
                                         body: body)
        }
    }

    /// One reminder per evening: tonight's dinner + tomorrow's prep.
    public static func cookSessionReminders(for week: VariantWeek) -> [CookSessionReminderPlan] {
        week.cookSessions.map { session in
            let dinner = week.meals(inSession: session.id)
                .first { $0.meal.mealType == .dinner && $0.dayOffset == session.cookDayOffset }
            var parts: [String] = []
            if let dinner { parts.append("Dinner: \(dinner.meal.name)") }
            if let tomorrow = session.prepDayOffsets.first {
                parts.append("then prep \(CookScheduler.weekdayName(forOffset: tomorrow))'s breakfast, lunch & snack")
            }
            return CookSessionReminderPlan(session: session, title: "Cook tonight",
                                           body: parts.joined(separator: " · ") + " — tap for Cook Mode.")
        }
    }

    /// Every day: point at that day's snack.
    public static func snackReminders(for week: VariantWeek) -> [SnackReminderPlan] {
        week.days.compactMap { day in
            guard let snack = day.meals.first(where: { $0.meal.mealType == .snack }) else { return nil }
            return SnackReminderPlan(
                dayOffset: day.dayOffset, title: "Snack time",
                body: "Have your snack now: \(snack.meal.name) (\(Int(snack.herMacros.kcal.rounded())) kcal) — no sweets!")
        }
    }

    public static func groceryNotificationBody(itemCount: Int) -> String {
        "Grocery list ready — \(itemCount) items."
    }
}
