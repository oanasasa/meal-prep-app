import Testing
@testable import MealPrepCore

@Suite("Trainer day-variants")
struct VariantTests {

    func db() throws -> IngredientDatabase { try IngredientDatabase.loadBundled() }
    func variants() throws -> VariantLibrary { try VariantLibrary.loadBundled() }
    func portioner() throws -> VariantPortioner {
        VariantPortioner(calculator: PortionCalculator(database: try db()))
    }

    @Test func loadsFourVariantsEachWithFourMeals() throws {
        let lib = try variants()
        #expect(lib.count == 4)
        #expect(Set(lib.all.map(\.id)) == ["V1", "V2", "V3", "V4"])
        for v in lib.all { #expect(v.meals.count == 4) }
    }

    @Test func everyVariantIngredientExistsInDatabase() throws {
        let database = try db()
        for v in try variants().all {
            for meal in v.meals {
                #expect(!meal.lines.isEmpty)
                for line in meal.lines {
                    #expect(database.ingredient(id: line.ingredientID) != nil,
                            "\(meal.id) references missing '\(line.ingredientID)'")
                }
            }
        }
    }

    @Test func productionFlagsMatchHerRoutine() throws {
        let meals = try variants().all.flatMap(\.meals)
        // Every lunch is batch-cooked (and freezable); dinners are cooked nightly.
        #expect(Set(meals.filter(\.freezerSafe).map(\.id)) == ["v1-m2", "v2-m2", "v3-m1", "v3-m2", "v4-m2"])
        #expect(meals.filter { $0.mealType == .dinner }.allSatisfy { $0.batchSafe && !$0.freezerSafe })
        // Snacks and (non-freezer) breakfasts are fresh-only.
        #expect(meals.filter { $0.mealType == .snack }.allSatisfy { $0.freshOnly })
        #expect(Set(meals.filter(\.freshOnly).map(\.id)) == ["v1-m1", "v1-m3", "v2-m1", "v2-m3", "v3-m3", "v4-m1", "v4-m3"])
        // Never both batchSafe and freshOnly; every cooked meal has steps.
        for m in meals {
            #expect(!(m.batchSafe && m.freshOnly), "\(m.id)")
            if m.batchSafe || m.freezerSafe { #expect(!m.cookSteps.isEmpty, "\(m.id) has no cook steps") }
        }
    }

    @Test func noRiceAndNoFreshChoppedOnionInThePlan() throws {
        let database = try db()
        for m in try variants().all.flatMap(\.meals) {
            for line in m.lines + m.alternatives.flatMap(\.lines) {
                let ing = try #require(database.ingredient(id: line.ingredientID))
                #expect(!FoodPreferences.isRice(ing), "\(m.id) uses rice")
                #expect(!["onion", "red-onion"].contains(line.ingredientID), "\(m.id) uses fresh onion")
            }
            for step in m.cookSteps {
                let text = step.text.lowercased()
                if text.contains("onion") {
                    #expect(text.contains("frozen diced onion") || text.contains("onion powder"), "\(m.id): \(step.text)")
                }
            }
        }
    }

    @Test func approvedAlternativesAreStored() throws {
        let lib = try variants()
        let v1b = try #require(lib.variant(id: "V1")?.meals.first { $0.id == "v1-m1" })
        let eggs = try #require(v1b.alternatives.first)
        #expect(eggs.lines.first { $0.ingredientID == "egg-whole" }?.baseRawGrams == 250)
        let v2d = try #require(lib.variant(id: "V2")?.meals.first { $0.id == "v2-m4" })
        let engine = SubstitutionEngine(database: try db())
        let alts = engine.approvedAlternatives(forMissing: "potato", in: v2d)
        #expect(alts.first?.lines.first { $0.ingredientID == "pasta-dry" }?.baseRawGrams == 50)
    }

    @Test func variantDailyTotalsMatchTheTrainerPlan() throws {
        // The trainer's grams with the DB's values (printed in the change notes).
        let stated: [String: Double] = ["V1": 1718, "V2": 1672, "V3": 1870, "V4": 1811]
        let p = try portioner()
        for v in try variants().all {
            let kcal = try p.dayMacros(for: v).kcal
            let target = stated[v.id]!
            #expect(abs(kcal - target) / target <= 0.01,
                    "\(v.id) daily \(kcal) kcal vs stated \(target)")
        }
    }

    @Test func husbandMultiplierSkipsPieceItems() throws {
        let p = try portioner()
        let v2 = try #require(try variants().variant(id: "V2"))
        // v2-m3 is protein pudding (piece) + pear (piece) — husband eats the same.
        let pudding = try #require(v2.meals.first { $0.id == "v2-m3" })
        let her = try p.macros(for: pudding, multiplier: 1.0)
        let him = try p.macros(for: pudding, multiplier: 1.4)
        expectClose(her.kcal, him.kcal, 1e-6)   // unchanged for the husband

        // v2-m4 is all weighed — husband scales exactly 1.4×.
        let turkeyRice = try #require(v2.meals.first { $0.id == "v2-m4" })
        let herM4 = try p.macros(for: turkeyRice, multiplier: 1.0)
        let himM4 = try p.macros(for: turkeyRice, multiplier: 1.4)
        expectClose(himM4.protein, herM4.protein * 1.4, 1e-6)
        expectClose(himM4.kcal, herM4.kcal * 1.4, 1e-6)
    }

    @Test func chickenToTurkeyIsEqualProteinSwap() throws {
        let database = try db()
        let engine = SubstitutionEngine(database: database)
        let chicken = try #require(database.ingredient(id: "chicken-breast"))
        let turkey = try #require(database.ingredient(id: "turkey-breast"))
        let grams = engine.equalProteinGrams(from: chicken, to: turkey, grams: 170)
        // Protein delivered must match.
        expectClose(chicken.macros(forGrams: 170).protein,
                    turkey.macros(forGrams: grams).protein, 1e-6)
    }
}
