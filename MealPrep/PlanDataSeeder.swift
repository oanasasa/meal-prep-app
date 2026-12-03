import Foundation
import SwiftData
import MealPrepCore

/// Copies the bundled `variants.json` into SwiftData on first launch. From
/// then on the SwiftData rows are authoritative — the bundled JSON is only
/// read again for "Reset to default plan" or a one-time seed upgrade (below).
enum PlanDataSeeder {
    /// Bump when the bundled plan changes in a way existing installs should get.
    /// v2 = the real trainer plan as she actually eats it (change brief):
    /// no rice, boiled-egg breakfast, freezer lunches, air fryer, V4-heavy rotation.
    static let currentSeedVersion = 5
    private static let seedVersionKey = "bundledPlanSeedVersion"

    /// Inserts the bundled example variants only if the store is empty. Called
    /// on launch as a safety net; onboarding decides whether a brand-new user
    /// starts from the example plan or an empty one (see `OnboardingView`).
    ///
    /// Also performs the one-time upgrade to `currentSeedVersion`: if the
    /// stored plan has never been edited in-app (no history entries), it's
    /// replaced with the new bundled plan. If she HAS edited it, her edits are
    /// left alone — "Reset to default plan" in Settings pulls the new plan.
    static func seedIfNeeded(context: ModelContext) {
        let defaults = UserDefaults.standard
        let count = (try? context.fetchCount(FetchDescriptor<VariantEntity>())) ?? 0
        if count == 0 {
            seed(context: context)
        } else if defaults.integer(forKey: seedVersionKey) < currentSeedVersion {
            let edits = (try? context.fetchCount(FetchDescriptor<VariantChangeEntity>())) ?? 0
            if edits == 0 { resetToDefault(context: context) }
        }
        defaults.set(currentSeedVersion, forKey: seedVersionKey)
        backfillBaselines(context: context)
    }

    /// Inserts the bundled example variants unconditionally.
    static func seed(context: ModelContext) {
        guard let bundled = try? VariantLibrary.loadBundled() else { return }
        let portioner = makePortioner(context: context)
        let existingCount = (try? context.fetchCount(FetchDescriptor<VariantEntity>())) ?? 0
        for (index, variant) in bundled.all.enumerated() {
            let entity = VariantEntity(variantID: variant.id, name: variant.name,
                                       isActive: variant.isActive, sortOrder: existingCount + index)
            entity.weeklyFrequency = variant.weeklyFrequency
            entity.meals = variant.meals.enumerated().map { i, meal in MealEntity.from(meal, sortOrder: i) }
            if let totals = try? portioner.dayMacros(for: variant) { entity.setBaseline(totals) }
            context.insert(entity)
        }
        UserDefaults.standard.set(currentSeedVersion, forKey: seedVersionKey)
        try? context.save()
    }

    /// Discards ALL current variants (and their meals + edit history) and
    /// restores the bundled example plan. Used by "Reset to default plan".
    static func resetToDefault(context: ModelContext) {
        let existing = (try? context.fetch(FetchDescriptor<VariantEntity>())) ?? []
        for variant in existing { context.delete(variant) }   // cascade removes meals + history
        try? context.save()
        seed(context: context)
    }

    /// Variants created before baselines existed (or made by the user from
    /// scratch) take their current day total as the trainer target.
    static func backfillBaselines(context: ModelContext) {
        let variants = (try? context.fetch(FetchDescriptor<VariantEntity>())) ?? []
        let missing = variants.filter { $0.baseline == nil }
        guard !missing.isEmpty else { return }
        let portioner = makePortioner(context: context)
        for v in missing {
            if let totals = try? portioner.dayMacros(for: v.asDayVariant()), totals.kcal > 0 {
                v.setBaseline(totals)
            }
        }
        try? context.save()
    }

    private static func makePortioner(context: ModelContext) -> VariantPortioner {
        let bundled = (try? IngredientDatabase.loadBundled().all) ?? []
        let custom = ((try? context.fetch(FetchDescriptor<IngredientEntity>())) ?? []).map { $0.asIngredient() }
        return VariantPortioner(calculator: PortionCalculator(database: IngredientDatabase(ingredients: bundled + custom)))
    }
}
