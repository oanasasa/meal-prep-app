import Testing
@testable import MealPrepCore

@Suite("Cook plan builder")
struct CookPlanTests {

    let her = Profile(id: "her", name: "Her", dailyTarget: .v(1600, 130, 150, 50))

    /// Week (startIndex 0), Sunday first: V4, V2, V1, V4, V3, V2, V4.
    func makeBuilder() throws -> (CookPlanBuilder, VariantWeek) {
        let db = try IngredientDatabase.loadBundled()
        let lib = try VariantLibrary.loadBundled()
        let port = VariantPortioner(calculator: PortionCalculator(database: db))
        let planner = VariantRotationPlanner(library: lib, portioner: port)
        let week = try planner.plan(startIndex: 0)
        return (CookPlanBuilder(database: db, portioner: port), week)
    }

    func plan(_ day: Int) throws -> CookPlan {
        let (builder, week) = try makeBuilder()
        let session = try #require(week.session(cookedOn: day))
        return builder.plan(for: session, week: week, profiles: [her])
    }

    // MARK: - Duration model

    @Test func allPassiveStepsOverlapToTheLongestOne() {
        let steps = [CookStep(text: "a", minutes: 30, method: .oven, isPassive: true),
                     CookStep(text: "b", minutes: 20, method: .riceCooker, isPassive: true)]
        #expect(CookPlanBuilder.duration(steps) == 30)
    }

    @Test func activeStepsAreSequentialAndAddUp() {
        let steps = [CookStep(text: "a", minutes: 10, method: .stovetop, isPassive: false),
                     CookStep(text: "b", minutes: 5, method: .stovetop, isPassive: false)]
        #expect(CookPlanBuilder.duration(steps) == 15)
    }

    @Test func mixedTakesTheLargerOfActiveSumAndPassiveMax() {
        // Active sum (18) > passive max (10) -> total is the active sum.
        let mixed = [CookStep(text: "bake", minutes: 10, method: .oven, isPassive: true),
                     CookStep(text: "sear", minutes: 10, method: .stovetop, isPassive: false),
                     CookStep(text: "chop", minutes: 8, method: .stovetop, isPassive: false)]
        #expect(CookPlanBuilder.duration(mixed) == 18)

        // Passive max (40) > active sum (5) -> total is the passive max.
        let ovenHeavy = [CookStep(text: "roast", minutes: 40, method: .oven, isPassive: true),
                         CookStep(text: "plate", minutes: 5, method: .noCook, isPassive: false)]
        #expect(CookPlanBuilder.duration(ovenHeavy) == 40)
    }

    // MARK: - Real sessions

    @Test func everySessionFitsItsBudget() throws {
        let (builder, week) = try makeBuilder()
        #expect(week.cookSessions.count == 7)
        for session in week.cookSessions {
            let plan = builder.plan(for: session, week: week, profiles: [her])
            #expect(plan.totalMinutes > 0, "\(session.id) has no timed steps")
            #expect(!plan.isOverBudget, "\(session.id) estimated at \(plan.totalMinutes) min — over \(plan.budgetMinutes)")
        }
    }

    @Test func sundayEveningCooksDinnerAndMondaysLunch() throws {
        let p = try plan(0)
        // Sun V4 dinner + Mon V2 lunch (chicken wraps). Monday's dinner waits for Monday.
        #expect(Set(p.batchGuides.map(\.mealID)) == ["v4-m4", "v2-m2"])
        for guide in p.batchGuides { #expect(guide.containers.count == 1) }
        #expect(!p.batchGuides.contains { $0.mealID == "v2-m4" })
        let chicken = try #require(p.batchGrams.first { $0.ingredientID == "chicken-breast" })
        expectClose(chicken.totalRawGrams, 170 + 180, 1e-6)
    }

    @Test func noCookChecklistIsTomorrowsBreakfastAndSnack() throws {
        let p = try plan(0)
        #expect(p.prepChecklist.map(\.mealID).sorted() == ["v2-m1", "v2-m3"])   // Monday
        #expect(p.prepChecklist.allSatisfy { $0.dayOffset == 1 && $0.servings == 1 })
    }

    @Test func saturdayEveningPrepsSunday() throws {
        let p = try plan(6)   // Sat V4 dinner, Sun V4 lunch
        #expect(Set(p.batchGuides.map(\.mealID)) == ["v4-m4", "v4-m2"])
        #expect(Set(p.prepChecklist.map(\.dayOffset)) == [0])
    }

    @Test func frenchToastIsCookedTheEveningBefore() throws {
        let p = try plan(3)   // Wednesday evening → Thursday V3
        #expect(p.batchGuides.contains { $0.mealID == "v3-m1" })
        #expect(p.prepChecklist.map(\.mealID) == ["v3-m3"])
    }

    @Test func stationsGroupStepsByEquipment() throws {
        let p = try plan(0)
        #expect(!p.stations.isEmpty)
        #expect(!Set(p.stations.map(\.method)).contains(.riceCooker))
    }

    @Test func containerPortionsArePositive() throws {
        for day in 0...6 {
            for portion in try plan(day).containerPortions {
                for line in portion.lines { #expect(line.baseRawGrams > 0) }
            }
        }
    }

    // MARK: - Cook it now (switched day)

    @Test func cookNowCoversTheWholeDay() throws {
        let (builder, week) = try makeBuilder()
        let day = try #require(week.day(4))   // V3
        let cp = builder.cookNowPlan(for: day, weekStart: week.weekStart, profiles: [her])
        #expect(cp.sessionID == "now-4")
        let cooked = Set(cp.stations.flatMap(\.steps).map(\.mealName))
        let assembled = Set(cp.prepChecklist.map(\.mealName))
        for meal in day.meals {
            #expect(cooked.contains(meal.meal.name) || assembled.contains(meal.meal.name),
                    "\(meal.meal.name) missing from the cook-now plan")
        }
        #expect(cp.totalMinutes > 0)
    }
}

