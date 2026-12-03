import Testing
@testable import MealPrepCore

@Suite("Cook schedule")
struct ScheduleTests {

    @Test func oneEveningSessionPerDaySundayFirst() {
        let sessions = CookScheduler.sessions
        #expect(sessions.map(\.cookDayOffset) == [0, 1, 2, 3, 4, 5, 6])
        #expect(sessions.map(\.id) == (0...6).map { "day-\($0)" })
    }

    @Test func everyEveningPrepsTomorrow() {
        #expect(CookScheduler.sessions.map(\.prepDayOffsets) == [[1], [2], [3], [4], [5], [6], [0]])
        #expect(CookScheduler.sessions.allSatisfy { $0.coversDayOffsets.count == 2 })
    }

    @Test func sessionLookup() {
        #expect(CookScheduler.prepSession(forDayOffset: 4)?.id == "day-3")   // Thursday ← Wednesday evening
        #expect(CookScheduler.prepSession(forDayOffset: 0)?.id == "day-6")   // Sunday ← Saturday evening
        #expect(CookScheduler.session(cookedOn: 2)?.title == "Tuesday evening")
        #expect(CookScheduler.session(cookedOn: 2)?.budgetMinutes == 60)
    }

    @Test func weekdayNamesStartOnSunday() {
        #expect(CookScheduler.weekdayName(forOffset: 0) == "Sunday")
        #expect(CookScheduler.weekdayName(forOffset: 4) == "Thursday")
        #expect(CookScheduler.weekdayName(forOffset: -1) == "Saturday")
        #expect(CookScheduler.weekdayName(forOffset: 7) == "Sunday")
        #expect(CookScheduler.shortWeekdayName(forOffset: 2) == "Tue")
    }
}
