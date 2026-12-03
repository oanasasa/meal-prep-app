import SwiftUI
import SwiftData
import MealPrepCore

/// The whole week, Sunday to Saturday: each day's cooking (tap → Cook Mode)
/// and meals. Today is highlighted and scrolled into view.
struct WeekView: View {
    let plan: TrainerPlanEntity
    @Environment(AppModel.self) private var model
    @Query private var cookLogs: [CookSessionLogEntity]
    @State private var cookModeContext: CookModeContext?

    private var week: VariantWeek? { model.variantWeek(for: plan) }
    private var todayOffset: Int { AppModel.todayOffset() }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                List {
                    if let week, !week.days.isEmpty {
                        Section {
                            legend
                        }
                        ForEach(week.days) { day in daySection(day, week: week).id(day.dayOffset) }
                    } else {
                        ContentUnavailableView("No meals planned", systemImage: "calendar.badge.exclamationmark",
                                               description: Text("Add or turn on a variant in Plan → Edit meal plan."))
                    }
                }
                .onAppear { proxy.scrollTo(todayOffset, anchor: .top) }
            }
            .navigationTitle("This Week")
            .sheet(item: $cookModeContext) { ctx in
                CookModeView(sessionID: ctx.id, plan: plan)
            }
        }
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Every evening: cook tonight's dinner, then prep tomorrow's breakfast, lunch & snack",
                  systemImage: "frying.pan.fill").foregroundStyle(.orange)
        }
        .font(.caption)
    }

    private func isCooked(_ sessionID: String) -> Bool {
        let key = CookSessionLogEntity.key(weekStart: AppModel.currentWeekStart(), sessionID: sessionID)
        return cookLogs.first { $0.sessionKey == key }?.isCooked ?? false
    }

    private func daySection(_ day: VariantDay, week: VariantWeek) -> some View {
        let total = MacroVector.sum(day.meals.map(\.herMacros))
        let target = model.target(forVariant: day.variantID) ?? plan.daily
        let delta = MacroDelta(target: target, actual: total)
        let tier = ToleranceTier(delta)
        let isToday = day.dayOffset == todayOffset
        return Section {
            if let session = week.session(cookedOn: day.dayOffset) {
                cookRow(session, week: week)
            }
            ForEach(day.meals) { meal in mealRow(meal) }
        } header: {
            HStack(spacing: 6) {
                Text(CookScheduler.weekdayName(forOffset: day.dayOffset))
                    .font(.headline).foregroundStyle(isToday ? Color.accentColor : .primary)
                Text(AppModel.date(forOffset: day.dayOffset).formatted(.dateTime.day().month(.abbreviated)))
                Text("· \(day.variantID)")
                Spacer()
                if isToday {
                    Text("TODAY").font(.caption2.weight(.bold)).foregroundStyle(.white)
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background(Color.accentColor, in: Capsule())
                }
            }
            .textCase(nil)
        } footer: {
            HStack {
                Text("Day total: \(Fmt.g(total.kcal)) kcal · \(Fmt.g(total.protein)) g P")
                Spacer()
                Text("\(Fmt.signed(delta.absolute.kcal)) vs trainer's plan").foregroundStyle(tier.color)
            }
            .font(.caption.monospacedDigit())
        }
    }

    private func cookRow(_ session: CookSession, week: VariantWeek) -> some View {
        let cooked = isCooked(session.id)
        let dinner = week.meals(inSession: session.id).first { $0.meal.mealType == .dinner }
        return Button {
            cookModeContext = CookModeContext(id: session.id)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: cooked ? "checkmark.seal.fill" : "frying.pan.fill")
                    .foregroundStyle(cooked ? .green : .orange)
                    .frame(width: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Evening: \(dinner?.meal.name ?? "dinner")")
                        .font(.subheadline.weight(.semibold))
                    Text("+ prep " + session.prepDayOffsets.map { CookScheduler.weekdayName(forOffset: $0) }
                        .joined(separator: ", ") + "'s breakfast, lunch & snack")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func mealRow(_ meal: PlannedVariantMeal) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 3) {
                Text(meal.meal.mealType.displayName)
                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Text(meal.meal.name).font(.body)
                Text(source(meal)).font(.caption2).foregroundStyle(.tertiary)
            }
            Spacer()
            Text("\(Fmt.g(meal.herMacros.kcal)) kcal\n\(Fmt.g(meal.herMacros.protein))g P")
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
        }
        .padding(.vertical, 2)
    }

    private func source(_ meal: PlannedVariantMeal) -> String {
        if meal.meal.mealType == .dinner { return "cooked tonight" }
        let night = CookScheduler.weekdayName(forOffset: meal.dayOffset - 1)
        return meal.cookSessionID != nil ? "cooked \(night) evening" : "prepped \(night) evening, no cooking"
    }
}
