import Testing
@testable import MealPrepCore

@Suite("Supplement routine")
struct ReminderTests {

    @Test func morningStack() {
        #expect(Reminders.supplements(in: .morning).map(\.id) == ["creatine", "berberine", "aloe-vera", "inofem-duo"])
    }

    @Test func afterLunchStackNeedsCarbs() {
        let ids = Reminders.supplements(in: .afterLunch).map(\.id)
        #expect(ids == ["omega-3", "dha"])
        #expect(Reminders.notificationBody(for: .afterLunch).contains("carb"))
    }

    @Test func oneNotificationPerSlotListingEverything() {
        let body = Reminders.notificationBody(for: .morning)
        for supp in Reminders.supplements(in: .morning) { #expect(body.contains(supp.name)) }
        #expect(SupplementSlot.allCases.count == 2)
    }

    @Test func afterLunchMentionsTodaysLunch() {
        let body = Reminders.notificationBody(for: .afterLunch, lunchName: "Beef bolognese pasta")
        #expect(body.contains("Beef bolognese pasta"))
    }

    @Test func defaultTimes() {
        #expect(SupplementSlot.morning.defaultTime == TimeOfDay(8, 0))
        #expect(SupplementSlot.afterLunch.defaultTime == TimeOfDay(13, 30))
    }
}
