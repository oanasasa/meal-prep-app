import Foundation

/// A variant meal placed on a specific day, with her computed macros and the
/// cook session that prepares it (nil = made fresh that day).
public struct PlannedVariantMeal: Identifiable, Equatable, Sendable {
    public let id: String
    public let dayOffset: Int
    public let variantID: String
    public let meal: MealTemplate
    public let herMacros: MacroVector
    public let cookSessionID: String?
}

public struct VariantDay: Identifiable, Equatable, Sendable {
    public var id: Int { dayOffset }
    public let dayOffset: Int          // 0 = Sunday … 6 = Saturday
    public let variantID: String
    public let meals: [PlannedVariantMeal]
}

public struct VariantWeek: Equatable, Sendable {
    /// The Sunday the week starts on.
    public let weekStart: Date
    public let days: [VariantDay]
    /// One session per day (Sunday first) — see `CookScheduler`.
    public let cookSessions: [CookSession]

    public func day(_ offset: Int) -> VariantDay? { days.first { $0.dayOffset == offset } }
    public func session(cookedOn offset: Int) -> CookSession? {
        cookSessions.first { $0.cookDayOffset == offset }
    }
    public func meals(inSession id: String) -> [PlannedVariantMeal] {
        days.flatMap(\.meals).filter { $0.cookSessionID == id }
    }
}

/// Assigns one trainer variant per day (Sunday … Saturday) from the ACTIVE
/// variants only (a retired variant is skipped, not deleted). Days are
/// distributed by each variant's `weeklyFrequency` (V4 ×3, V2 ×2, V1 ×1, V3 ×1
/// by default) using a smooth weighted round-robin, which spreads repeats out
/// as evenly as the weights allow.
///
/// Session assignment per meal:
/// - dinner → that evening's session (cooked fresh, eaten the same night).
/// - other cooked meals (lunches, French toast) → the previous evening's session.
/// - no-cook meals → the previous evening's breakfast/snack prep checklist.
public struct VariantRotationPlanner: Sendable {
    public let library: VariantLibrary
    public let portioner: VariantPortioner

    public init(library: VariantLibrary, portioner: VariantPortioner) {
        self.library = library
        self.portioner = portioner
    }

    /// - Parameter overrides: day offset → variant id, for days she switched to
    ///   a different variant ("I want to eat something else today"). Unknown
    ///   ids are ignored and the rotation's variant is used.
    public func plan(weekStart: Date = Date(), startIndex: Int = 0,
                     overrides: [Int: String] = [:]) throws -> VariantWeek {
        let sequence = Self.weightedSequence(library.all.filter(\.isActive))
        let sessions = CookScheduler.sessions
        guard !sequence.isEmpty else {
            return VariantWeek(weekStart: weekStart, days: [], cookSessions: sessions)
        }

        var days: [VariantDay] = []
        for day in 0...6 {
            let n = sequence.count
            let rotated = sequence[((startIndex + day) % n + n) % n]
            let variant = overrides[day].flatMap { library.variant(id: $0) } ?? rotated
            let prepSession = CookScheduler.prepSession(forDayOffset: day)

            let meals = try variant.meals.map { meal -> PlannedVariantMeal in
                let cookSessionID: String?
                if meal.mealType == .dinner {
                    cookSessionID = CookScheduler.sessionID(forDayOffset: day)
                } else if (meal.batchSafe || meal.freezerSafe) && !meal.freshOnly {
                    cookSessionID = prepSession?.id
                } else {
                    cookSessionID = nil
                }
                return PlannedVariantMeal(
                    id: "d\(day)-\(meal.id)",
                    dayOffset: day,
                    variantID: variant.id,
                    meal: meal,
                    herMacros: try portioner.macros(for: meal, multiplier: 1.0),
                    cookSessionID: cookSessionID
                )
            }
            days.append(VariantDay(dayOffset: day, variantID: variant.id, meals: meals))
        }

        return VariantWeek(weekStart: weekStart, days: days, cookSessions: sessions)
    }

    /// Smooth weighted round-robin over `weeklyFrequency`: returns one cycle
    /// (length = sum of frequencies) with each variant spread out as evenly as
    /// possible. Variants with frequency ≤ 0 are left out. If every frequency
    /// is ≤ 0 it falls back to one of each, so the plan is never empty while
    /// active variants exist.
    public static func weightedSequence(_ variants: [DayVariant]) -> [DayVariant] {
        let weighted = variants.filter { $0.weeklyFrequency > 0 }
        if weighted.isEmpty { return variants }
        let weights = weighted.map(\.weeklyFrequency)
        let total = weights.reduce(0, +)
        var current = Array(repeating: 0, count: weighted.count)
        var result: [DayVariant] = []
        for _ in 0..<total {
            for i in current.indices { current[i] += weights[i] }
            var best = 0
            for i in current.indices where current[i] > current[best] { best = i }
            current[best] -= total
            result.append(weighted[best])
        }
        return result
    }
}
