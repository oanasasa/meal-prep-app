import Foundation
import SwiftData
import MealPrepCore

/// The user's editable settings, persisted with SwiftData (local-first, offline).
/// The weekly plan itself is regenerated deterministically from this + a seed,
/// so we only need to persist the inputs, not the whole generated week.
@Model
final class TrainerPlanEntity {
    var dailyKcal: Double = 1600
    var dailyProtein: Double = 130
    var dailyCarbs: Double = 150
    var dailyFat: Double = 50
    var mealsPerDay: Int = 4
    /// Unused since the Dec 2026 update (no gym days); kept so existing stores
    /// migrate without a schema change.
    var gymThursday: Bool = false
    /// Unused since the Dec 2026 update (partner removed from the app).
    var husbandMultiplier: Double = 1.4
    /// User-facing name for the second eater (editable in Settings). Defaults to
    /// a generic "Partner". Inline default required for SwiftData lightweight
    /// migration of stores created before this field existed.
    var partnerName: String = "Partner"
    /// Reroll handle — bump to regenerate a different (still valid) week.
    var planSeed: Int = 42

    // MARK: - Adjustable notification times (Settings)
    // Inline defaults are required here (not just in the initializer) so
    // SwiftData's lightweight migration can backfill these columns for
    // stores created before this phase — without them, migration fails with
    // "missing attribute values on mandatory destination attribute".
    var groceryHour: Int = 9
    var groceryMinute: Int = 0
    var morningSummaryHour: Int = 7
    var morningSummaryMinute: Int = 0
    var eveningNudgeHour: Int = 20
    var eveningNudgeMinute: Int = 0

    // MARK: - Her real routine (change brief)
    /// The partner always shares dinner; breakfast only when this is on.
    var partnerEatsBreakfast: Bool = false
    /// Usual gym time (after work) — drives the pre-gym snack reminder.
    var gymHour: Int = 18
    var gymMinute: Int = 0
    var preGymSnackEnabled: Bool = true
    var preGymSnackLeadMinutes: Int = 60
    /// Evening-before "move tomorrow's lunch to the fridge" reminder.
    var thawReminderEnabled: Bool = true
    var thawHour: Int = 20
    var thawMinute: Int = 30

    // MARK: - Daily rhythm (no gym days, no partner — Dec 2026 update)
    /// Daily snack reminder (eat the planned snack, not sweets). Uses
    /// `preGymSnackEnabled` as its on/off switch.
    var snackHour: Int = 16
    var snackMinute: Int = 30
    /// Daily "time to cook" reminder (tonight's dinner + tomorrow's prep).
    var cookHour: Int = 18
    var cookMinute: Int = 0

    // MARK: - Supplements (two daily notifications)
    var morningSupplementHour: Int = 8
    var morningSupplementMinute: Int = 0
    /// After lunch: omega-3 + DHA with the carb-heavy meal.
    var lunchSupplementHour: Int = 13
    var lunchSupplementMinute: Int = 30

    // MARK: - Switched days
    /// Days she switched to a different variant, as "yyyy-MM-dd=V2" (the day
    /// key used by DailyLogEntity). Only the current week's entries matter.
    var dayVariantOverrides: [String] = []

    func variantOverride(for dayKey: String) -> String? {
        dayVariantOverrides.first { $0.hasPrefix(dayKey + "=") }.map { String($0.dropFirst(dayKey.count + 1)) }
    }

    func setVariantOverride(_ variantID: String?, for dayKey: String) {
        dayVariantOverrides.removeAll { $0.hasPrefix(dayKey + "=") }
        if let variantID { dayVariantOverrides.append("\(dayKey)=\(variantID)") }
    }

    init(dailyKcal: Double = 1600, dailyProtein: Double = 130,
         dailyCarbs: Double = 150, dailyFat: Double = 50,
         mealsPerDay: Int = 4, gymThursday: Bool = false,
         husbandMultiplier: Double = 1.4, partnerName: String = "Partner", planSeed: Int = 42,
         groceryHour: Int = 9, groceryMinute: Int = 0,
         morningSummaryHour: Int = 7, morningSummaryMinute: Int = 0,
         eveningNudgeHour: Int = 20, eveningNudgeMinute: Int = 0) {
        self.dailyKcal = dailyKcal
        self.dailyProtein = dailyProtein
        self.dailyCarbs = dailyCarbs
        self.dailyFat = dailyFat
        self.mealsPerDay = mealsPerDay
        self.gymThursday = gymThursday
        self.husbandMultiplier = husbandMultiplier
        self.partnerName = partnerName
        self.planSeed = planSeed
        self.groceryHour = groceryHour
        self.groceryMinute = groceryMinute
        self.morningSummaryHour = morningSummaryHour
        self.morningSummaryMinute = morningSummaryMinute
        self.eveningNudgeHour = eveningNudgeHour
        self.eveningNudgeMinute = eveningNudgeMinute
    }

    // MARK: - Bridges to MealPrepCore value types

    var daily: MacroVector {
        MacroVector(kcal: dailyKcal, protein: dailyProtein, carbs: dailyCarbs, fat: dailyFat)
    }

    var trainerPlan: TrainerPlan {
        TrainerPlan.defaultSplit(daily: daily, mealsPerDay: mealsPerDay)
    }

    var herProfile: Profile {
        Profile(id: "her", name: "Her", dailyTarget: daily)   // eats every meal
    }
}
