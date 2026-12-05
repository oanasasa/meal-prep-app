import Foundation

/// One step, tagged with which meal it came from, ready to render in a merged
/// per-station column ("Oven", "Stovetop", "Rice cooker", "Assembly").
public struct CookStepInstance: Identifiable, Equatable, Sendable {
    public let id: String
    public let mealName: String
    public let step: CookStep
}

public struct StationPlan: Identifiable, Equatable, Sendable {
    public var id: CookMethod { method }
    public let method: CookMethod
    public let steps: [CookStepInstance]
    /// This station's own duration — all-passive steps overlap (max), any
    /// active step makes the station sequential (sum).
    public let stationMinutes: Int
}

/// Total raw grams of one ingredient to cook for the whole session (every
/// covered day × every profile).
public struct BatchIngredientAmount: Identifiable, Equatable, Sendable {
    public var id: String { ingredientID }
    public let ingredientID: String
    public let name: String
    public let totalRawGrams: Double
    public let unit: MeasureUnit
}

/// How much of each ingredient goes into ONE person's container for ONE meal
/// on ONE day — the actual portioning instruction ("Monday, Her, Chicken
/// pasta: 170g chicken, 90g pasta, 100g sauce…").
public struct ContainerPortion: Identifiable, Equatable, Sendable {
    public var id: String { "\(dayOffset)-\(profileID)-\(mealID)" }
    public let dayOffset: Int
    public let profileID: String
    public let profileName: String
    public let mealID: String
    public let mealName: String
    public let lines: [RecipeLine]
}

/// "Cook the total raw amount → after cooking, weigh the total and divide it
/// into N containers" — no per-portion weighing of raw meat. One guide per
/// meal template in the session (e.g. bolognese ×4 lunches).
public struct BatchCookGuide: Identifiable, Equatable, Sendable {
    public struct Ingredient: Identifiable, Equatable, Sendable {
        public var id: String { ingredientID }
        public let ingredientID: String
        public let name: String
        public let totalRawGrams: Double
        /// raw × cookedYieldFactor — what it should roughly weigh once cooked.
        public let expectedCookedGrams: Double
        public let unit: MeasureUnit
    }
    /// One container's share of the cooked total (fractions sum to 1).
    public struct Container: Identifiable, Equatable, Sendable {
        public var id: String { "\(dayOffset)-\(profileID)" }
        public let dayOffset: Int
        public let profileID: String
        public let profileName: String
        public let fraction: Double
    }

    public var id: String { mealID }
    public let mealID: String
    public let mealName: String
    public let ingredients: [Ingredient]
    public let containers: [Container]
    public var expectedCookedTotalGrams: Double { ingredients.map(\.expectedCookedGrams).reduce(0, +) }
    /// True when every container gets the same share (Her-only lunches) — the
    /// UI can then just say "divide into N equal containers".
    public var isEqualSplit: Bool {
        guard let first = containers.first else { return true }
        return containers.allSatisfy { abs($0.fraction - first.fraction) < 0.0001 }
    }
}

/// One item on the every-2-days breakfast/snack prep checklist (fresh-only
/// meals: overnight-oats jars, yogurt jars, boiled eggs, packed snacks).
public struct PrepChecklistItem: Identifiable, Equatable, Sendable {
    public var id: String { "\(dayOffset)-\(mealID)" }
    public let dayOffset: Int
    public let mealID: String
    public let mealName: String
    public let mealType: MealType
    public let note: String?
    /// Raw grams summed over everyone who eats this meal.
    public let lines: [RecipeLine]
    public let servings: Int
}

public struct CookPlan: Equatable, Sendable {
    public let sessionID: String
    /// Prep day (lunches + breakfast/snack prep + dinner) vs dinner only.
    public let isPrepDay: Bool
    public let budgetMinutes: Int
    public let stations: [StationPlan]
    /// Wall-clock estimate: max(sum of active-step minutes, longest single
    /// passive step) — active steps need your hands one at a time; passive
    /// steps (oven, rice cooker, simmering) run in the background together.
    public let totalMinutes: Int
    public let batchGrams: [BatchIngredientAmount]
    public let containerPortions: [ContainerPortion]
    public let batchGuides: [BatchCookGuide]
    /// Breakfast/snack prep for the prep days (prep sessions only).
    public let prepChecklist: [PrepChecklistItem]
    public var isOverBudget: Bool { totalMinutes > budgetMinutes }
}

/// Builds a merged, parallelized Cook Mode plan for one cook session from
/// however many batch-safe meals across its covered days share that session.
public struct CookPlanBuilder: Sendable {
    public let database: IngredientDatabase
    public let portioner: VariantPortioner

    public init(database: IngredientDatabase, portioner: VariantPortioner) {
        self.database = database
        self.portioner = portioner
    }

    /// The session id used for "cook it now" plans (see `cookNowPlan`).
    public static func cookNowSessionID(forDayOffset day: Int) -> String { "now-\(day)" }

    /// "I switched today to another variant — how do I cook it fast?"
    /// Everything for that one day made right now: every meal with cook steps
    /// goes on the stations (merged and run in parallel as usual), and the
    /// no-cook meals become the assembly checklist.
    public func cookNowPlan(for day: VariantDay, weekStart: Date, profiles: [Profile]) -> CookPlan {
        let id = Self.cookNowSessionID(forDayOffset: day.dayOffset)
        let session = CookSession(id: id, title: "Cook it now", cookDayOffset: day.dayOffset,
                                  prepDayOffsets: [day.dayOffset])
        let meals = day.meals.map { m in
            PlannedVariantMeal(id: m.id, dayOffset: m.dayOffset, variantID: m.variantID, meal: m.meal,
                               herMacros: m.herMacros,
                               cookSessionID: m.meal.cookSteps.isEmpty ? nil : id)
        }
        let week = VariantWeek(weekStart: weekStart,
                               days: [VariantDay(dayOffset: day.dayOffset, variantID: day.variantID, meals: meals)],
                               cookSessions: [session])
        return plan(for: session, week: week, profiles: profiles)
    }

    public func plan(for session: CookSession, week: VariantWeek, profiles: [Profile]) -> CookPlan {
        let sessionMeals: [PlannedVariantMeal] = session.coversDayOffsets
            .compactMap { week.day($0) }
            .flatMap { day in day.meals.map { (day.dayOffset, $0) } }
            .filter { $0.1.cookSessionID == session.id }
            .map { $0.1 }

        // MARK: Stations (grouped by equipment, for the merged parallel view)
        // A meal template cooked for several days is cooked ONCE in a bigger
        // batch, so its steps count once.
        var seenTemplates = Set<String>()
        let uniqueMeals = sessionMeals.filter { seenTemplates.insert($0.meal.id).inserted }
        var byMethod: [CookMethod: [CookStepInstance]] = [:]
        for meal in uniqueMeals {
            for step in meal.meal.cookSteps {
                let instance = CookStepInstance(id: "\(meal.id)-\(step.text)", mealName: meal.meal.name, step: step)
                byMethod[step.method, default: []].append(instance)
            }
        }
        let stations = CookMethod.allCases.compactMap { method -> StationPlan? in
            guard let steps = byMethod[method], !steps.isEmpty else { return nil }
            return StationPlan(method: method, steps: steps, stationMinutes: Self.duration(steps.map(\.step)))
        }

        // MARK: Total session time (all steps across all stations combined)
        let allSteps = uniqueMeals.flatMap { $0.meal.cookSteps }
        let totalMinutes = Self.duration(allSteps)

        // MARK: Batch grams + container portions
        var totals: [String: Double] = [:]
        var portions: [ContainerPortion] = []
        // Per-template accumulators for the batch-cook guides.
        var guideTotals: [String: [String: Double]] = [:]
        var guideContainers: [String: [(Int, Profile, Double)]] = [:]   // (day, profile, raw grams)
        var guideOrder: [(String, String)] = []                          // (mealID, name)
        for dayOffset in session.coversDayOffsets {
            guard let day = week.day(dayOffset) else { continue }
            for meal in day.meals where meal.cookSessionID == session.id {
                if guideTotals[meal.meal.id] == nil {
                    guideTotals[meal.meal.id] = [:]
                    guideOrder.append((meal.meal.id, meal.meal.name))
                }
                for profile in profiles where profile.eats(meal.meal.mealType) {
                    let lines = portioner.lines(for: meal.meal, multiplier: profile.portionMultiplier)
                    for line in lines {
                        totals[line.ingredientID, default: 0] += line.baseRawGrams
                        guideTotals[meal.meal.id, default: [:]][line.ingredientID, default: 0] += line.baseRawGrams
                    }
                    guideContainers[meal.meal.id, default: []]
                        .append((dayOffset, profile, lines.map(\.baseRawGrams).reduce(0, +)))
                    portions.append(ContainerPortion(
                        dayOffset: dayOffset, profileID: profile.id, profileName: profile.name,
                        mealID: meal.meal.id, mealName: meal.meal.name, lines: lines
                    ))
                }
            }
        }

        let guides = guideOrder.map { mealID, name -> BatchCookGuide in
            let ingredients = (guideTotals[mealID] ?? [:]).compactMap { id, grams -> BatchCookGuide.Ingredient? in
                guard let ing = database.ingredient(id: id) else { return nil }
                return BatchCookGuide.Ingredient(ingredientID: id, name: ing.name, totalRawGrams: grams,
                                                 expectedCookedGrams: ing.cookedGrams(forRawGrams: grams),
                                                 unit: ing.unit)
            }.sorted { $0.totalRawGrams > $1.totalRawGrams }
            let raw = guideContainers[mealID] ?? []
            let sum = raw.map(\.2).reduce(0, +)
            let containers = raw.map { day, profile, grams in
                BatchCookGuide.Container(dayOffset: day, profileID: profile.id, profileName: profile.name,
                                         fraction: sum > 0 ? grams / sum : 1.0 / Double(max(1, raw.count)))
            }
            return BatchCookGuide(mealID: mealID, mealName: name, ingredients: ingredients, containers: containers)
        }

        // Tomorrow's no-cook breakfast/snack prep checklist.
        var prep: [PrepChecklistItem] = []
        if session.isPrepDay {
            for dayOffset in session.prepDayOffsets {
                guard let day = week.day(dayOffset) else { continue }
                for meal in day.meals where meal.cookSessionID == nil && meal.meal.mealType != .dinner {
                    let eaters = profiles.filter { $0.eats(meal.meal.mealType) }
                    var lineTotals: [String: Double] = [:]
                    var order: [String] = []
                    for profile in eaters {
                        for line in portioner.lines(for: meal.meal, multiplier: profile.portionMultiplier) {
                            if lineTotals[line.ingredientID] == nil { order.append(line.ingredientID) }
                            lineTotals[line.ingredientID, default: 0] += line.baseRawGrams
                        }
                    }
                    prep.append(PrepChecklistItem(
                        dayOffset: dayOffset, mealID: meal.meal.id, mealName: meal.meal.name,
                        mealType: meal.meal.mealType, note: meal.meal.prepNote,
                        lines: order.map { RecipeLine(ingredientID: $0, baseRawGrams: lineTotals[$0] ?? 0) },
                        servings: eaters.count))
                }
            }
        }
        let batchGrams = totals.compactMap { id, grams -> BatchIngredientAmount? in
            guard let ing = database.ingredient(id: id) else { return nil }
            return BatchIngredientAmount(ingredientID: id, name: ing.name, totalRawGrams: grams, unit: ing.unit)
        }.sorted { $0.name < $1.name }

        let sortedPortions = portions.sorted {
            ($0.dayOffset, $0.mealID, $0.profileID) < ($1.dayOffset, $1.mealID, $1.profileID)
        }

        return CookPlan(sessionID: session.id, isPrepDay: session.isPrepDay, budgetMinutes: session.budgetMinutes,
                        stations: stations, totalMinutes: totalMinutes,
                        batchGrams: batchGrams, containerPortions: sortedPortions,
                        batchGuides: guides, prepChecklist: prep)
    }

    /// All-passive steps overlap (you start them and walk away) — duration is
    /// the longest one. Any active step needs your hands, one at a time, so it
    /// adds to a running total that runs alongside whatever's passively cooking.
    public static func duration(_ steps: [CookStep]) -> Int {
        guard !steps.isEmpty else { return 0 }
        let active = steps.filter { !$0.isPassive }.map(\.minutes).reduce(0, +)
        let passiveMax = steps.filter(\.isPassive).map(\.minutes).max() ?? 0
        return max(active, passiveMax)
    }
}
