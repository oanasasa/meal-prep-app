import Foundation

/// A wall-clock time, calendar-agnostic (used to build daily notification triggers).
public struct TimeOfDay: Codable, Equatable, Sendable {
    public let hour: Int
    public let minute: Int
    public init(_ hour: Int, _ minute: Int) { self.hour = hour; self.minute = minute }
}

/// When in the day a supplement is taken. Each slot is ONE notification that
/// lists everything in it.
public enum SupplementSlot: String, CaseIterable, Sendable {
    /// First thing in the morning.
    case morning
    /// Right after lunch — needs a carb-heavy meal.
    case afterLunch

    public var title: String {
        switch self {
        case .morning: "Morning supplements"
        case .afterLunch: "After-lunch supplements"
        }
    }

    public var defaultTime: TimeOfDay {
        switch self {
        case .morning: TimeOfDay(8, 0)
        case .afterLunch: TimeOfDay(13, 30)
        }
    }
}

public struct SupplementReminder: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let note: String
    public let slot: SupplementSlot
}

/// Her daily supplement routine: a morning stack, and omega-3 + DHA after a
/// carb-heavy lunch. Times are defaults; she can change them in the Plan tab.
public enum Reminders {
    public static let supplements: [SupplementReminder] = [
        SupplementReminder(id: "creatine", name: "Creatine",
                           note: "~5 g with water.", slot: .morning),
        SupplementReminder(id: "berberine", name: "Berberine",
                           note: "Morning dose.", slot: .morning),
        SupplementReminder(id: "aloe-vera", name: "Aloe vera drink",
                           note: "One glass.", slot: .morning),
        SupplementReminder(id: "inofem-duo", name: "Inofem Duo",
                           note: "Mixed into warm water — against bloating, for hormonal balance.",
                           slot: .morning),
        SupplementReminder(id: "omega-3", name: "Omega-3",
                           note: "Right after lunch, with the carbs.", slot: .afterLunch),
        SupplementReminder(id: "dha", name: "DHA",
                           note: "Right after lunch, with the carbs.", slot: .afterLunch)
    ]

    public static func supplements(in slot: SupplementSlot) -> [SupplementReminder] {
        supplements.filter { $0.slot == slot }
    }

    /// The single notification for a slot: "Creatine, Berberine, Aloe vera…".
    public static func notificationBody(for slot: SupplementSlot, lunchName: String? = nil) -> String {
        let names = supplements(in: slot).map(\.name)
        let list = ListFormatter.localizedString(byJoining: names)
        switch slot {
        case .morning:
            return "\(list). Inofem Duo goes into warm water."
        case .afterLunch:
            if let lunchName { return "\(list) — take them now, after your lunch (\(lunchName))." }
            return "\(list) — take them now, after your carb-heavy lunch."
        }
    }

    // MARK: Hydration (on-screen tracker only, no notifications)
    public static let hydrationGoalMilliliters = 3000
}
