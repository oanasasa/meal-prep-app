import Testing
@testable import MealPrepCore

@Suite("Variant rotation planner")
struct RotationTests {

    func planner() throws -> VariantRotationPlanner {
        let db = try IngredientDatabase.loadBundled()
        let lib = try VariantLibrary.loadBundled()
        return VariantRotationPlanner(library: lib,
                                      portioner: VariantPortioner(calculator: PortionCalculator(database: db)))
    }

    @Test func weeklyFrequencyDrivesTheWeek() throws {
        // Bundled defaults: V4 ×3, V2 ×2, V1 ×1, V3 ×1 = 7 days.
        let week = try planner().plan(startIndex: 0)
        #expect(week.days.count == 7)
        let counts = Dictionary(grouping: week.days, by: \.variantID).mapValues(\.count)
        #expect(counts == ["V4": 3, "V2": 2, "V1": 1, "V3": 1])
        #expect(week.days.map(\.variantID) == ["V4", "V2", "V1", "V4", "V3", "V2", "V4"])
    }

    @Test func weightedRotationNeverRepeatsBackToBackWithinTheWeek() throws {
        let week = try planner().plan()
        for (a, b) in zip(week.days, week.days.dropFirst()) {
            #expect(a.variantID != b.variantID, "day \(a.dayOffset) and \(b.dayOffset) both \(a.variantID)")
        }
    }

    @Test func equalFrequenciesGiveThePlainEvenRotation() throws {
        let full = try VariantLibrary.loadBundled()
        let even = full.all.map { DayVariant(id: $0.id, name: $0.name, meals: $0.meals, weeklyFrequency: 1) }
        let seq = VariantRotationPlanner.weightedSequence(even).map(\.id)
        #expect(seq == ["V1", "V2", "V3", "V4"])
    }

    @Test func zeroFrequencyLeavesAVariantOutOfTheRotation() throws {
        let full = try VariantLibrary.loadBundled()
        let tweaked = full.all.map { v in
            DayVariant(id: v.id, name: v.name, meals: v.meals, weeklyFrequency: v.id == "V3" ? 0 : v.weeklyFrequency)
        }
        #expect(!VariantRotationPlanner.weightedSequence(tweaked).map(\.id).contains("V3"))
    }

    @Test func dinnersAreCookedTheSameNightLunchesTheNightBefore() throws {
        let week = try planner().plan()
        for day in week.days {
            for m in day.meals {
                switch m.meal.mealType {
                case .dinner:
                    #expect(m.cookSessionID == "day-\(day.dayOffset)")
                case .lunch:
                    let session = try #require(week.cookSessions.first { $0.id == m.cookSessionID })
                    #expect(session.prepDayOffsets == [day.dayOffset])
                default:
                    if m.meal.freshOnly { #expect(m.cookSessionID == nil) }
                }
            }
        }
    }

    @Test func lunchIsCookedTheEveningBefore() throws {
        let week = try planner().plan()
        let lunchSession = week.days.map { day in
            day.meals.first { $0.meal.mealType == .lunch }?.cookSessionID
        }
        #expect(lunchSession == ["day-6", "day-0", "day-1", "day-2", "day-3", "day-4", "day-5"])
    }

    @Test func startIndexShiftsRotation() throws {
        let week = try planner().plan(startIndex: 2)
        #expect(week.days.first?.variantID == "V1")
    }

    // MARK: - isActive filtering

    @Test func inactiveVariantsAreSkippedByRotation() throws {
        let db = try IngredientDatabase.loadBundled()
        let full = try VariantLibrary.loadBundled()
        // Deactivate V2 — rotation should only cycle V1, V3, V4.
        let withV2Retired = full.all.map { v in
            v.id == "V2" ? DayVariant(id: v.id, name: v.name, meals: v.meals, isActive: false,
                                      weeklyFrequency: v.weeklyFrequency) : v
        }
        let lib = VariantLibrary(variants: withV2Retired)
        let planner = VariantRotationPlanner(library: lib,
                                             portioner: VariantPortioner(calculator: PortionCalculator(database: db)))
        let week = try planner.plan(startIndex: 0)
        #expect(!week.days.map(\.variantID).contains("V2"))
        // V1 ×1, V3 ×1, V4 ×3 → 5-day cycle, wrapped over 7 days.
        #expect(week.days.map(\.variantID) == ["V4", "V1", "V4", "V3", "V4", "V4", "V1"])
    }

    @Test func noActiveVariantsProducesAnEmptyWeek() throws {
        let db = try IngredientDatabase.loadBundled()
        let full = try VariantLibrary.loadBundled()
        let allRetired = full.all.map { DayVariant(id: $0.id, name: $0.name, meals: $0.meals, isActive: false) }
        let lib = VariantLibrary(variants: allRetired)
        let planner = VariantRotationPlanner(library: lib,
                                             portioner: VariantPortioner(calculator: PortionCalculator(database: db)))
        let week = try planner.plan()
        #expect(week.days.isEmpty)
    }

    @Test func isActiveDefaultsToTrue() throws {
        // Matches the decoder's `decodeIfPresent(...) ?? true` fallback for
        // seed data written before this field existed.
        let variant = DayVariant(id: "VX", name: "Test", meals: [])
        #expect(variant.isActive)
    }

    // MARK: - Switching a day to another variant

    @Test func overrideSwapsOnlyThatDay() throws {
        let week = try planner().plan(startIndex: 0, overrides: [3: "V1"])
        #expect(week.days.map(\.variantID) == ["V4", "V2", "V1", "V1", "V3", "V2", "V4"])
    }

    @Test func overrideMovesThePrepToTheEveningBefore() throws {
        let week = try planner().plan(startIndex: 0, overrides: [3: "V1"])
        let lunch = try #require(week.day(3)?.meals.first { $0.meal.mealType == .lunch })
        #expect(lunch.variantID == "V1")
        #expect(lunch.cookSessionID == "day-2")   // cooked Tuesday evening
        let dinner = try #require(week.day(3)?.meals.first { $0.meal.mealType == .dinner })
        #expect(dinner.cookSessionID == "day-3")
    }

    @Test func unknownOverrideFallsBackToTheRotation() throws {
        let week = try planner().plan(startIndex: 0, overrides: [0: "nope"])
        #expect(week.day(0)?.variantID == "V4")
    }
}

