import Foundation
import Observation
import SwiftData
import MealPrepCore

/// App-wide resources: the ingredient DB, recipe library, variant library, and
/// the engines built on them. `database` and `variants` start from the bundled
/// seed but become LIVE once `reload(customIngredients:variantEntities:)` is
/// called (RootView does this on launch and whenever the underlying SwiftData
/// rows change) — from then on every derived engine reflects the user's edits.
@Observable
final class AppModel {
    private(set) var database: IngredientDatabase
    private(set) var library: RecipeLibrary
    private(set) var variants: VariantLibrary
    private(set) var calculator: PortionCalculator
    private(set) var engine: SubstitutionEngine
    private(set) var generator: WeeklyPlanGenerator
    private(set) var portioner: VariantPortioner
    private(set) var planner: VariantRotationPlanner
    private(set) var cookPlanBuilder: CookPlanBuilder
    /// Each variant's ORIGINAL trainer day total — its macro target (change
    /// brief: don't force a global daily target onto the trainer's grams).
    private(set) var variantBaselines: [String: MacroVector] = [:]
    let loadError: String?

    init() {
        do {
            let db = try IngredientDatabase.loadBundled()
            let lib = try RecipeLibrary.loadBundled()
            let vars = try VariantLibrary.loadBundled()
            self.database = db
            self.library = lib
            self.variants = vars
            (self.calculator, self.engine, self.generator, self.portioner,
             self.planner, self.cookPlanBuilder) = Self.buildEngines(database: db, library: lib, variants: vars)
            self.loadError = nil
        } catch {
            let empty = IngredientDatabase(ingredients: [])
            let emptyLib = RecipeLibrary(recipes: [])
            let emptyVars = VariantLibrary(variants: [])
            self.database = empty
            self.library = emptyLib
            self.variants = emptyVars
            (self.calculator, self.engine, self.generator, self.portioner,
             self.planner, self.cookPlanBuilder) = Self.buildEngines(database: empty, library: emptyLib, variants: emptyVars)
            self.loadError = String(describing: error)
        }
    }

    /// Rebuilds every derived engine straight from SwiftData. Call this after
    /// ANY edit (meal grams, new ingredient, variant activate/deactivate,
    /// restore from history…) so the rest of the app immediately reflects it —
    /// there's no other cache-invalidation path, this is the single source of
    /// truth refresh. Custom ingredients merge with the bundled catalogue
    /// (custom IDs never collide with bundled ones — see `IngredientEntity.slug`);
    /// variants come entirely from SwiftData (seeded once from the bundled
    /// JSON, then authoritative — see `PlanDataSeeder`).
    func reload(context: ModelContext) {
        let customIngredients = (try? context.fetch(FetchDescriptor<IngredientEntity>())) ?? []
        let variantEntities = (try? context.fetch(FetchDescriptor<VariantEntity>())) ?? []
        reload(customIngredients: customIngredients, variantEntities: variantEntities)
    }

    func reload(customIngredients: [IngredientEntity], variantEntities: [VariantEntity]) {
        let bundledIngredients = (try? IngredientDatabase.loadBundled().all) ?? []
        let merged = bundledIngredients + customIngredients.map { $0.asIngredient() }
        let db = IngredientDatabase(ingredients: merged)

        let dayVariants = variantEntities
            .sorted { $0.sortOrder < $1.sortOrder }
            .map { $0.asDayVariant() }
        let vars = VariantLibrary(variants: dayVariants)

        self.database = db
        self.variants = vars
        self.variantBaselines = Dictionary(
            variantEntities.compactMap { e in e.baseline.map { (e.variantID, $0) } },
            uniquingKeysWith: { a, _ in a })
        (self.calculator, self.engine, self.generator, self.portioner,
         self.planner, self.cookPlanBuilder) = Self.buildEngines(database: db, library: library, variants: vars)
    }

    private static func buildEngines(database: IngredientDatabase, library: RecipeLibrary, variants: VariantLibrary)
        -> (PortionCalculator, SubstitutionEngine, WeeklyPlanGenerator, VariantPortioner,
            VariantRotationPlanner, CookPlanBuilder) {
        let calc = PortionCalculator(database: database)
        let port = VariantPortioner(calculator: calc)
        return (calc, SubstitutionEngine(database: database),
               WeeklyPlanGenerator(library: library, calculator: calc), port,
               VariantRotationPlanner(library: variants, portioner: port),
               CookPlanBuilder(database: database, portioner: port))
    }

    // MARK: - Variant plan (the trainer's actual "Oana 1900" plan)

    func variantWeek(for plan: TrainerPlanEntity) -> VariantWeek? {
        try? planner.plan(weekStart: Self.currentWeekStart(), startIndex: plan.planSeed,
                          overrides: dayOverrides(for: plan))
    }

    /// This week's switched days (day offset → variant id).
    func dayOverrides(for plan: TrainerPlanEntity) -> [Int: String] {
        var result: [Int: String] = [:]
        for offset in 0...6 {
            let key = DailyLogEntity.key(for: Self.date(forOffset: offset))
            if let id = plan.variantOverride(for: key) { result[offset] = id }
        }
        return result
    }

    /// The variant the rotation would give a day, ignoring any switch.
    func rotationVariantID(forDayOffset offset: Int, plan: TrainerPlanEntity) -> String? {
        (try? planner.plan(weekStart: Self.currentWeekStart(), startIndex: plan.planSeed))?.day(offset)?.variantID
    }

    /// Everything for one (switched) day, cooked right now.
    func cookNowPlan(dayOffset: Int, plan: TrainerPlanEntity) -> CookPlan? {
        guard let day = variantWeek(for: plan)?.day(dayOffset) else { return nil }
        return cookPlanBuilder.cookNowPlan(for: day, weekStart: Self.currentWeekStart(), profiles: profiles(for: plan))
    }

    func todaysVariantDay(for plan: TrainerPlanEntity) -> VariantDay? {
        variantWeek(for: plan)?.day(Self.todayOffset())
    }

    /// The target a variant's day is judged against: its original trainer
    /// total, falling back to the current total for brand-new variants.
    func target(forVariant id: String) -> MacroVector? {
        if let b = variantBaselines[id] { return b }
        guard let v = variants.variant(id: id) else { return nil }
        return try? portioner.dayMacros(for: v)
    }

    /// True when edits/substitutions moved this variant > ±5% kcal or protein
    /// from the trainer's original total.
    func isDrifted(variantID: String, current: MacroVector) -> Bool {
        guard let b = variantBaselines[variantID] else { return false }
        return VariantDrift.isDrifted(original: b, current: current)
    }

    func recipe(_ id: String) -> Recipe? { library.recipe(id: id) }
    func ingredient(_ id: String) -> Ingredient? { database.ingredient(id: id) }

    /// Just her — portions for anyone else are worked out by hand when needed.
    func profiles(for plan: TrainerPlanEntity) -> [Profile] { [plan.herProfile] }

    /// Cook Mode's merged plan for a specific session in this week.
    func cookPlan(sessionID: String, week: VariantWeek, plan: TrainerPlanEntity) -> CookPlan? {
        if sessionID.hasPrefix("now-"), let day = Int(sessionID.dropFirst(4)) {
            return cookNowPlan(dayOffset: day, plan: plan)
        }
        guard let session = week.cookSessions.first(where: { $0.id == sessionID }) else { return nil }
        return cookPlanBuilder.plan(for: session, week: week, profiles: profiles(for: plan))
    }

    /// Everything the week needs, aggregated — a lightweight stand-in for the
    /// full fridge/restock grocery flow (Phase 3 remainder).
    func groceryItems(for plan: TrainerPlanEntity) -> [GroceryItem] {
        guard let week = variantWeek(for: plan) else { return [] }
        return GroceryListBuilder.build(for: week, profiles: profiles(for: plan),
                                        portioner: portioner, database: database)
    }

    /// Substitutes for a missing ingredient in a specific meal, targeting that
    /// meal's per-plan macro target. When `useFridge` is true, only fresh
    /// (non-expired) fridge stock is offered instead of the same food-group
    /// default — "replace with something I have."
    func suggestions(forMissing id: String,
                     lines: [RecipeLine],
                     target: MacroVector,
                     fridge: FridgeInventory? = nil) -> [SubstitutionSuggestion] {
        let candidates = fridge.map { $0.freshIngredients(database: database) }
        return (try? engine.suggestions(forMissing: id, in: lines, target: target,
                                        candidates: candidates, limit: 5)) ?? []
    }

    // MARK: - Fridge / restock (Phase 3 remainder)

    func fridgeInventory(from items: [FridgeItemEntity]) -> FridgeInventory {
        FridgeInventory(items: items.map(\.asFridgeItem))
    }

    /// Which meals this week would be affected if `ingredientID` is missing.
    func affectedMeals(missingIngredientID: String, plan: TrainerPlanEntity) -> [AffectedMeal] {
        guard let week = variantWeek(for: plan) else { return [] }
        return RestockPlanner.affectedMeals(missingIngredientID: missingIngredientID, in: week)
    }

    /// "Switch the whole day to a variant that's in the fridge" — the seed
    /// doc's fallback when a substitution alone won't save the plan.
    func variantFallback(awayFrom variantID: String, fridge: FridgeInventory) -> VariantFitScore? {
        VariantFallback.suggestAlternative(to: variantID, among: variants.all, fridge: fridge)
    }

    // MARK: - Calendar helpers (Sunday = 0 … Saturday = 6)

    static func todayOffset(_ date: Date = Date(), calendar: Calendar = .current) -> Int {
        // Calendar weekday: 1 = Sunday … 7 = Saturday.
        calendar.component(.weekday, from: date) - 1
    }

    /// The Sunday the current plan week started on.
    static func currentWeekStart(_ date: Date = Date(), calendar: Calendar = .current) -> Date {
        let start = calendar.startOfDay(for: date)
        return calendar.date(byAdding: .day, value: -todayOffset(date, calendar: calendar), to: start) ?? start
    }

    /// Concrete date of a day in the current week.
    static func date(forOffset offset: Int, calendar: Calendar = .current) -> Date {
        CookScheduler.date(forOffset: offset, weekStart: currentWeekStart(calendar: calendar), calendar: calendar)
    }
}
