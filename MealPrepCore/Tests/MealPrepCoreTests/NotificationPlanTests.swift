import Testing
@testable import MealPrepCore

@Suite("Notification plan builder")
struct NotificationPlanTests {

    func makeWeek() throws -> VariantWeek {
        let db = try IngredientDatabase.loadBundled()
        let lib = try VariantLibrary.loadBundled()
        let port = VariantPortioner(calculator: PortionCalculator(database: db))
        let planner = VariantRotationPlanner(library: lib, portioner: port)
        return try planner.plan(startIndex: 0)
    }

    @Test func oneMorningSummaryPerDayMentioningLunchAndDinner() throws {
        let summaries = NotificationPlanBuilder.morningSummaries(for: try makeWeek())
        #expect(summaries.count == 7)
        let monday = try #require(summaries.first { $0.dayOffset == 0 })
        #expect(monday.body.contains("lunch"))
        #expect(monday.body.contains("dinner"))
        #expect(monday.body.contains("kcal"))
    }

    @Test func oneCookReminderPerDayWithDeepLinkID() throws {
        let week = try makeWeek()
        let reminders = NotificationPlanBuilder.cookSessionReminders(for: week)
        #expect(reminders.count == 7)   // dinner every night
        #expect(Set(reminders.map(\.id)) == Set(week.cookSessions.map(\.id)))
        for r in reminders { #expect(r.body.contains("Cook Mode")) }
        #expect(reminders.allSatisfy { $0.title == "Cook tonight" })
        let monday = try #require(reminders.first { $0.id == "day-1" })
        #expect(monday.body.contains("Turkey with potatoes"))
        #expect(monday.body.contains("Tuesday's breakfast, lunch & snack"))
    }

    @Test func dailySnackReminderPointsAtThatDaysSnack() throws {
        let reminders = NotificationPlanBuilder.snackReminders(for: try makeWeek())
        #expect(reminders.count == 7)
        let sunday = try #require(reminders.first { $0.dayOffset == 0 })
        #expect(sunday.body.contains("Protein berry yogurt"))   // V4 snack
    }

    @Test func groceryBodyIncludesItemCount() {
        #expect(NotificationPlanBuilder.groceryNotificationBody(itemCount: 23) == "Grocery list ready — 23 items.")
    }
}
