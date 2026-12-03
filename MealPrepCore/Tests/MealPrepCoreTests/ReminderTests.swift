import Testing
@testable import MealPrepCore

@Suite("Supplement & hydration reminders")
struct ReminderTests {

    @Test func supplementScheduleIsComplete() {
        let ids = Set(Reminders.supplements.map(\.id))
        #expect(ids == ["multivitamin", "top-minerals", "krill-oil", "creatine", "magnesium"])
    }

    @Test func breakfastSupplementsShareASlot() {
        let breakfast = Reminders.supplements.filter { $0.id == "multivitamin" || $0.id == "top-minerals" }
        for s in breakfast {
            #expect(s.cadence == .daily(TimeOfDay(7, 30)))
        }
    }

    @Test func creatineIsDailyNoGymDays() {
        let creatine = Reminders.supplements.first { $0.id == "creatine" }!
        #expect(Reminders.time(for: creatine) == TimeOfDay(9, 0))
    }

    @Test func hydrationDefaults() {
        #expect(Reminders.hydrationGoalMilliliters == 3000)
        #expect(Reminders.hydrationTimes.count == 3)
        #expect(Reminders.hydrationTimes.first == TimeOfDay(10, 0))
    }
}
