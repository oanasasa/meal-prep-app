import Foundation

/// One evening's cooking. Day offsets are relative to the week's SUNDAY
/// (Sunday = 0 … Saturday = 6).
///
/// Every evening is the same: cook tonight's dinner (eaten the same night) and
/// prep the NEXT day's breakfast, lunch and snack — so food is never more than
/// a day old and each session stays short. Saturday evening preps Sunday.
public struct CookSession: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    /// Evening the cooking happens (Sunday = 0 … Saturday = 6).
    public let cookDayOffset: Int
    /// Days whose breakfast/lunch/snack this evening preps (tomorrow).
    public let prepDayOffsets: [Int]

    public var isPrepDay: Bool { !prepDayOffsets.isEmpty }
    /// Every day this session cooks something for (tonight + tomorrow).
    public var coversDayOffsets: [Int] {
        prepDayOffsets.contains(cookDayOffset) ? prepDayOffsets : [cookDayOffset] + prepDayOffsets
    }
    /// Soft time budget Cook Mode compares the plan against.
    public var budgetMinutes: Int { 60 }

    public init(id: String, title: String, cookDayOffset: Int, prepDayOffsets: [Int]) {
        self.id = id
        self.title = title
        self.cookDayOffset = cookDayOffset
        self.prepDayOffsets = prepDayOffsets
    }
}

/// The daily cook schedule: every evening, tonight's dinner + tomorrow's prep.
public enum CookScheduler {

    public static func sessionID(forDayOffset day: Int) -> String { "day-\(day)" }

    /// The day after `day`, wrapping Saturday → Sunday.
    public static func nextDay(after day: Int) -> Int { (day + 1) % 7 }

    /// One session per evening, Sunday first.
    public static let sessions: [CookSession] = (0...6).map { day in
        CookSession(id: sessionID(forDayOffset: day),
                    title: "\(weekdayName(forOffset: day)) evening",
                    cookDayOffset: day, prepDayOffsets: [nextDay(after: day)])
    }

    /// The session cooked on a given day.
    public static func session(cookedOn day: Int) -> CookSession? {
        sessions.first { $0.cookDayOffset == day }
    }

    /// The evening session (the night before) that preps a day's breakfast,
    /// lunch and snack.
    public static func prepSession(forDayOffset day: Int) -> CookSession? {
        sessions.first { $0.prepDayOffsets.contains(day) }
    }

    /// Weekday name for a Sunday-relative offset (0 = Sunday … 6 = Saturday;
    /// wraps, so −1 = Saturday and 7 = Sunday).
    public static func weekdayName(forOffset offset: Int) -> String {
        let names = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
        return names[((offset % 7) + 7) % 7]
    }

    public static func shortWeekdayName(forOffset offset: Int) -> String {
        String(weekdayName(forOffset: offset).prefix(3))
    }

    /// Concrete date for an offset given the week's Sunday.
    public static func date(forOffset offset: Int, weekStart: Date,
                            calendar: Calendar = .current) -> Date {
        calendar.date(byAdding: .day, value: offset, to: weekStart) ?? weekStart
    }

    // MARK: - Legacy (recipe-library generator only)

    /// Old Monday-based rolling schedule, still used by `WeeklyPlanGenerator`
    /// (the generic recipe generator; the app plans from trainer variants).
    public static let tiredDayOffset = 6
    public static func legacySessions(gymThursday: Bool) -> [CookSession] {
        [
            CookSession(id: "sun-prep", title: "Sunday prep", cookDayOffset: -1, prepDayOffsets: [0, 1]),
            CookSession(id: "tue", title: "Tuesday", cookDayOffset: 1, prepDayOffsets: [2, 3]),
            gymThursday
                ? CookSession(id: "fri", title: "Friday", cookDayOffset: 4, prepDayOffsets: [4, 5])
                : CookSession(id: "thu", title: "Thursday", cookDayOffset: 3, prepDayOffsets: [4, 5])
        ]
    }
}
