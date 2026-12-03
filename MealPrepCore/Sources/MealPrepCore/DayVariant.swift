import Foundation

/// One instruction within a meal's prep, tagged by which "station" it runs on
/// (oven / stovetop / rice cooker / no-cook) so Cook Mode can merge several
/// meals into one parallelized flow — "while the chicken bakes, boil the rice".
/// `isPassive` marks hands-off time (baking, simmering) vs active attention.
public struct CookStep: Codable, Equatable, Sendable {
    public let text: String
    public let minutes: Int
    public let method: CookMethod
    public let isPassive: Bool

    public init(text: String, minutes: Int, method: CookMethod, isPassive: Bool = false) {
        self.text = text
        self.minutes = minutes
        self.method = method
        self.isPassive = isPassive
    }

    private enum CodingKeys: String, CodingKey { case text, minutes, method, isPassive }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        text = try c.decode(String.self, forKey: .text)
        minutes = try c.decode(Int.self, forKey: .minutes)
        method = try c.decode(CookMethod.self, forKey: .method)
        isPassive = try c.decodeIfPresent(Bool.self, forKey: .isPassive) ?? false
    }
}

/// A trainer-approved whole-meal alternative (e.g. "5 hard-boiled eggs & veg"
/// instead of the cottage-cheese breakfast, or pasta instead of potatoes).
/// Offered first by the substitution flow, ahead of computed suggestions.
public struct MealAlternative: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let lines: [RecipeLine]

    public init(id: String, name: String, lines: [RecipeLine]) {
        self.id = id; self.name = name; self.lines = lines
    }
}

/// One meal inside a trainer day-variant. Grams are RAW "Her" weights (the
/// trainer's rule: all quantities raw unless stated).
///
/// Production flags:
/// - `batchSafe`: cooked ahead in a rolling 2-day session (dinners, cooked
///   fresh every other evening in a double batch).
/// - `freezerSafe`: cooked in the weekend freezer session in multi-day
///   quantities and stored frozen (lunches, freezable breakfasts). Takes
///   precedence over `batchSafe` for session assignment.
/// - `freshOnly`: assembled in <10 min (breakfasts, snacks) — part of the
///   every-2-days prep checklist instead of a cook flow.
public struct MealTemplate: Codable, Identifiable, Equatable, Sendable {
    public let id: String          // e.g. "v1-m2"
    public let name: String
    public let mealType: MealType
    public let lines: [RecipeLine]
    public let batchSafe: Bool
    public let freshOnly: Bool
    public let freezerSafe: Bool
    /// Structured, timed steps for Cook Mode. Empty for meals that don't need
    /// a cook flow (fresh-only assembly meals typically skip this).
    public let cookSteps: [CookStep]
    /// Short practical note shown with the meal ("avocado added fresh").
    public let prepNote: String?
    public let alternatives: [MealAlternative]

    private enum CodingKeys: String, CodingKey {
        case id, name, mealType, lines, batchSafe, freshOnly, freezerSafe, cookSteps, prepNote, alternatives
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        mealType = try c.decode(MealType.self, forKey: .mealType)
        lines = try c.decode([RecipeLine].self, forKey: .lines)
        batchSafe = try c.decodeIfPresent(Bool.self, forKey: .batchSafe) ?? false
        freshOnly = try c.decodeIfPresent(Bool.self, forKey: .freshOnly) ?? false
        freezerSafe = try c.decodeIfPresent(Bool.self, forKey: .freezerSafe) ?? false
        cookSteps = try c.decodeIfPresent([CookStep].self, forKey: .cookSteps) ?? []
        prepNote = try c.decodeIfPresent(String.self, forKey: .prepNote)
        alternatives = try c.decodeIfPresent([MealAlternative].self, forKey: .alternatives) ?? []
    }

    public init(id: String, name: String, mealType: MealType, lines: [RecipeLine],
                batchSafe: Bool = false, freshOnly: Bool = false, freezerSafe: Bool = false,
                cookSteps: [CookStep] = [], prepNote: String? = nil,
                alternatives: [MealAlternative] = []) {
        self.id = id; self.name = name; self.mealType = mealType; self.lines = lines
        self.batchSafe = batchSafe; self.freshOnly = freshOnly; self.freezerSafe = freezerSafe
        self.cookSteps = cookSteps; self.prepNote = prepNote; self.alternatives = alternatives
    }

    /// Same meal with different lines (used when applying an alternative).
    public func with(lines newLines: [RecipeLine]) -> MealTemplate {
        MealTemplate(id: id, name: name, mealType: mealType, lines: newLines, batchSafe: batchSafe,
                     freshOnly: freshOnly, freezerSafe: freezerSafe, cookSteps: cookSteps,
                     prepNote: prepNote, alternatives: alternatives)
    }
}

/// A full day (4+ meals) from the trainer's plan. Variants are day-level units —
/// meals may be reordered/combined WITHIN a variant, but never mixed across
/// variants (trainer rule 2). Retiring a variant sets `isActive = false` rather
/// than deleting it, so the rotation stops using it while history (and any
/// already-cooked record referencing it) stays intact.
///
/// `weeklyFrequency` is how many days per week the rotation should use this
/// variant (V4 ×3, V2 ×2, …). 0 behaves like retired for rotation purposes.
public struct DayVariant: Codable, Identifiable, Equatable, Sendable {
    public let id: String          // "V1"…"V4", or a generated id for user-created ones
    public let name: String
    public let meals: [MealTemplate]
    public let isActive: Bool
    public let weeklyFrequency: Int

    private enum CodingKeys: String, CodingKey { case id, name, meals, isActive, weeklyFrequency }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        meals = try c.decode([MealTemplate].self, forKey: .meals)
        isActive = try c.decodeIfPresent(Bool.self, forKey: .isActive) ?? true
        weeklyFrequency = try c.decodeIfPresent(Int.self, forKey: .weeklyFrequency) ?? 1
    }

    public init(id: String, name: String, meals: [MealTemplate], isActive: Bool = true,
                weeklyFrequency: Int = 1) {
        self.id = id; self.name = name; self.meals = meals; self.isActive = isActive
        self.weeklyFrequency = weeklyFrequency
    }
}

/// In-memory catalogue + bundled-seed loader for the day-variants.
public struct VariantLibrary: Sendable {
    public let all: [DayVariant]
    private let byID: [String: DayVariant]

    public init(variants: [DayVariant]) {
        self.all = variants
        self.byID = Dictionary(uniqueKeysWithValues: variants.map { ($0.id, $0) })
    }

    public func variant(id: String) -> DayVariant? { byID[id] }
    public var count: Int { all.count }

    public enum LoadError: Error { case resourceNotFound, duplicateIDs([String]) }

    public static func load(from data: Data) throws -> VariantLibrary {
        let variants = try JSONDecoder().decode([DayVariant].self, from: data)
        let ids = variants.map(\.id)
        let dupes = Dictionary(grouping: ids, by: { $0 }).filter { $0.value.count > 1 }.keys
        guard dupes.isEmpty else { throw LoadError.duplicateIDs(Array(dupes)) }
        return VariantLibrary(variants: variants)
    }

    public static func loadBundled() throws -> VariantLibrary { try load(from: .module) }

    public static func load(from bundle: Bundle) throws -> VariantLibrary {
        guard let url = bundle.url(forResource: "variants", withExtension: "json") else {
            throw LoadError.resourceNotFound
        }
        return try load(from: Data(contentsOf: url))
    }
}
