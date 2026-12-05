import SwiftUI
import SwiftData
import MealPrepCore

/// Context passed to the substitution sheet.
struct SubstituteContext: Identifiable {
    let id = UUID()
    let title: String
    let lines: [RecipeLine]
    let target: MacroVector
    /// The meal itself, so trainer-approved alternatives can be offered first.
    var meal: MealTemplate? = nil
}

/// Wraps a cook session id so it can drive a `.sheet(item:)`.
struct CookModeContext: Identifiable {
    let id: String
    var weekStart: Date? = nil
}

/// The main screen: pick a day (Sunday–Saturday, today preselected), see what
/// to cook that evening, and tick off each meal as you eat it.
struct HomeView: View {
    let plan: TrainerPlanEntity
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Query private var logs: [DailyLogEntity]
    @Query private var cookLogs: [CookSessionLogEntity]
    @State private var selectedDay = AppModel.todayOffset()
    @State private var substitute: SubstituteContext?
    @State private var cookModeContext: CookModeContext?

    private var todayOffset: Int { AppModel.todayOffset() }
    private var isToday: Bool { selectedDay == todayOffset }
    private var week: VariantWeek? { model.variantWeek(for: plan) }
    private var day: VariantDay? { week?.day(selectedDay) }
    private var selectedDate: Date { AppModel.date(forOffset: selectedDay) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let err = model.loadError { errorCard(err) }
                    DayStrip(selected: $selectedDay, today: todayOffset)
                    if let week, let day {
                        if let session = week.session(cookedOn: selectedDay) {
                            cookingCard(session, week: week)
                        }
                        mealsHeader(day)
                        if switchedFrom != nil { switchedCard(day) }
                        ForEach(day.meals) { mealCard($0) }
                        dayTotalCard(day)
                    } else if model.loadError == nil {
                        ContentUnavailableView("No meals planned", systemImage: "fork.knife",
                                               description: Text("Add or turn on a variant in Plan → Edit meal plan."))
                    }
                    if isToday {
                        supplementsCard
                        waterCard
                    }
                    Text("All grams are raw weights.")
                        .font(.caption2).foregroundStyle(.tertiary)
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(isToday ? "Today" : CookScheduler.weekdayName(forOffset: selectedDay))
            .toolbar {
                if !isToday {
                    ToolbarItem(placement: .primaryAction) {
                        Button("Today") { withAnimation { selectedDay = todayOffset } }
                    }
                }
            }
            .sheet(item: $substitute) { ctx in
                SubstituteView(title: ctx.title, lines: ctx.lines, target: ctx.target, meal: ctx.meal)
            }
            .sheet(item: $cookModeContext) { ctx in
                CookModeView(sessionID: ctx.id, plan: plan)
            }
        }
    }

    // MARK: - Cooking for the selected day

    private func sessionCooked(_ sessionID: String) -> Bool {
        let key = CookSessionLogEntity.key(weekStart: AppModel.currentWeekStart(), sessionID: sessionID)
        return cookLogs.first { $0.sessionKey == key }?.isCooked ?? false
    }

    /// Tonight: dinner for today + tomorrow's breakfast, lunch and snack.
    private func cookingCard(_ session: CookSession, week: VariantWeek) -> some View {
        let cooked = sessionCooked(session.id)
        let minutes = model.cookPlan(sessionID: session.id, week: week, plan: plan)?.totalMinutes ?? 0
        let dinner = week.meals(inSession: session.id).first { $0.meal.mealType == .dinner }
        let tomorrow = session.prepDayOffsets.first
        let tomorrowMeals = tomorrow.flatMap { week.day($0) }?.meals.filter { $0.meal.mealType != .dinner } ?? []
        let when = isToday ? "tonight" : "\(CookScheduler.weekdayName(forOffset: selectedDay)) evening"
        return Button {
            cookModeContext = CookModeContext(id: session.id)
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    Image(systemName: cooked ? "checkmark.seal.fill" : "frying.pan.fill")
                        .font(.title2).foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(cooked ? Color.green : Color.orange, in: RoundedRectangle(cornerRadius: 12))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(isToday ? "TONIGHT'S COOKING" : "EVENING COOKING")
                            .font(.caption.weight(.bold)).foregroundStyle(.orange)
                        Text(cooked ? "All cooked ✓" : "Cooking \(when) · ~\(minutes) min")
                            .font(.headline).foregroundStyle(.primary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                }
                if let dinner {
                    cookLine("fork.knife", "Dinner: \(dinner.meal.name)")
                }
                if let tomorrow, !tomorrowMeals.isEmpty {
                    cookLine("takeoutbag.and.cup.and.straw.fill",
                             "For \(CookScheduler.weekdayName(forOffset: tomorrow)): "
                             + tomorrowMeals.map { "\($0.meal.mealType.displayName.lowercased()) (\($0.meal.name))" }
                                .joined(separator: ", "))
                }
                Text(cooked ? "Tap to see the recipe again" : "Tap to open Cook Mode")
                    .font(.caption).foregroundStyle(.tint)
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16)
                .strokeBorder(cooked ? Color.clear : Color.orange.opacity(0.5), lineWidth: 1.5))
        }
        .buttonStyle(.plain)
    }

    private func cookLine(_ symbol: String, _ text: String) -> some View {
        Label {
            Text(text).font(.subheadline).foregroundStyle(.primary)
        } icon: {
            Image(systemName: symbol).foregroundStyle(.secondary)
        }
    }

    // MARK: - Meals checklist

    private func mealsHeader(_ day: VariantDay) -> some View {
        let log = log(for: selectedDate)
        let eaten = day.meals.filter { log?.isEaten($0.id) == true }
        let eatenKcal = MacroVector.sum(eaten.map(\.herMacros)).kcal
        let total = MacroVector.sum(day.meals.map(\.herMacros)).kcal
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("MEALS · \(day.variantID)").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                switchMenu(day)
            }
            Text("\(eaten.count) of \(day.meals.count) eaten · \(Fmt.g(eatenKcal)) / \(Fmt.g(total)) kcal")
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 4)
    }

    // MARK: - Switch the day to another variant

    private var dayKey: String { DailyLogEntity.key(for: selectedDate) }

    /// The rotation's variant when this day was switched, else nil.
    private var switchedFrom: String? {
        guard plan.variantOverride(for: dayKey) != nil else { return nil }
        return model.rotationVariantID(forDayOffset: selectedDay, plan: plan)
    }

    private func switchMenu(_ day: VariantDay) -> some View {
        Menu {
            Section("Eat a different day instead") {
                ForEach(model.variants.all.filter(\.isActive)) { v in
                    Button {
                        setOverride(v.id)
                    } label: {
                        let dishes = v.meals.filter { $0.mealType == .lunch || $0.mealType == .dinner }.map(\.name)
                        Label("\(v.id) · \(dishes.joined(separator: ", "))",
                              systemImage: v.id == day.variantID ? "checkmark" : "fork.knife")
                    }
                }
            }
            if let original = switchedFrom {
                Button(role: .destructive) { setOverride(nil) } label: {
                    Label("Back to the plan (\(original))", systemImage: "arrow.uturn.backward")
                }
            }
        } label: {
            Label("Switch", systemImage: "arrow.triangle.2.circlepath")
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(Color.accentColor.opacity(0.12), in: Capsule())
        }
        .accessibilityLabel("Switch this day to another variant")
    }

    private func setOverride(_ variantID: String?) {
        let original = model.rotationVariantID(forDayOffset: selectedDay, plan: plan)
        plan.setVariantOverride(variantID == original ? nil : variantID, for: dayKey)
        try? context.save()
        Task { await MealNotificationScheduler.reschedule(model: model, plan: plan) }
    }

    /// Shown on a switched day: everything for it, cooked right now.
    private func switchedCard(_ day: VariantDay) -> some View {
        let minutes = model.cookNowPlan(dayOffset: selectedDay, plan: plan)?.totalMinutes ?? 0
        return Button {
            cookModeContext = CookModeContext(id: CookPlanBuilder.cookNowSessionID(forDayOffset: selectedDay))
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "bolt.fill").font(.title3).foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(Color.purple, in: RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Switched to \(day.variantID) (plan was \(switchedFrom ?? "-"))")
                        .font(.caption.weight(.semibold)).foregroundStyle(.purple)
                    Text("Cook it now · ~\(minutes) min").font(.headline).foregroundStyle(.primary)
                    Text("All of the day's meals in one quick Cook Mode")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }
            .padding(12)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.purple.opacity(0.4), lineWidth: 1.5))
        }
        .buttonStyle(.plain)
    }

    private func mealCard(_ meal: PlannedVariantMeal) -> some View {
        let eaten = log(for: selectedDate)?.isEaten(meal.id) ?? false
        return HStack(alignment: .top, spacing: 12) {
            Button {
                ensureLog(for: selectedDate).toggleEaten(meal.id)
            } label: {
                Image(systemName: eaten ? "checkmark.circle.fill" : "circle")
                    .font(.title)
                    .foregroundStyle(eaten ? Color.green : Color.secondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(eaten ? "Eaten — tap to undo" : "Mark as eaten")

            Button {
                substitute = SubstituteContext(title: meal.meal.name, lines: meal.meal.lines,
                                               target: meal.herMacros, meal: meal.meal)
            } label: {
                HStack(alignment: .top, spacing: 12) {
                FoodPhoto.meal(meal.meal)
                    .saturation(eaten ? 0 : 1)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Text(meal.meal.mealType.displayName.uppercased())
                            .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                    }
                    Text(meal.meal.name).font(.headline)
                        .foregroundStyle(eaten ? .secondary : .primary)
                        .strikethrough(eaten)
                    cookBadge(meal)
                    Text("\(Fmt.g(meal.herMacros.kcal)) kcal · \(Fmt.g(meal.herMacros.protein)) g protein")
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    if let note = meal.meal.prepNote, !eaten {
                        Text(note).font(.caption2).foregroundStyle(.tertiary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
        .opacity(eaten ? 0.7 : 1)
    }

    /// Where this meal comes from: cooked tonight, or made last night.
    @ViewBuilder
    private func cookBadge(_ meal: PlannedVariantMeal) -> some View {
        if meal.meal.mealType == .dinner {
            badge("Cook tonight", "frying.pan.fill", .orange)
        } else {
            let night = CookScheduler.weekdayName(forOffset: selectedDay - 1)
            if meal.cookSessionID != nil {
                badge("Cooked \(night) evening — reheat or eat cold", "takeoutbag.and.cup.and.straw.fill", .brown)
            } else {
                badge("Prepped \(night) evening — no cooking", "leaf.fill", .green)
            }
        }
    }

    private func badge(_ text: String, _ symbol: String, _ color: Color) -> some View {
        Label(text, systemImage: symbol)
            .font(.caption.weight(.medium)).foregroundStyle(color)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(color.opacity(0.12), in: Capsule())
    }

    private func dayTotalCard(_ day: VariantDay) -> some View {
        let total = MacroVector.sum(day.meals.map(\.herMacros))
        let target = model.target(forVariant: day.variantID) ?? plan.daily
        let delta = MacroDelta(target: target, actual: total)
        let tier = ToleranceTier(delta)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("DAY TOTAL").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                Text("trainer's plan ~\(Fmt.g(target.kcal)) kcal").font(.caption).foregroundStyle(.tertiary)
            }
            MacroSummary(macros: total)
            if tier != .good {
                Label("\(Fmt.signed(delta.absolute.kcal)) kcal vs trainer's plan",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.caption.weight(.semibold)).foregroundStyle(tier.color)
            }
        }
        .padding()
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    // MARK: - Supplements (today only)

    private var supplementsCard: some View {
        let log = log(for: Date())
        return VStack(alignment: .leading, spacing: 14) {
            Text("SUPPLEMENTS").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            ForEach(SupplementSlot.allCases, id: \.self) { slot in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label(slot == .morning ? "Morning" : "After lunch",
                              systemImage: slot == .morning ? "sunrise.fill" : "fork.knife")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(slot == .morning ? .orange : .teal)
                        Spacer()
                        Text(slotTime(slot)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    if slot == .afterLunch {
                        Text("Needs a carb-heavy meal: take them straight after lunch.")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                    ForEach(Reminders.supplements(in: slot)) { supp in
                        let taken = log?.isTaken(supp.id) ?? false
                        Button {
                            ensureLog(for: Date()).toggle(supp.id)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: taken ? "checkmark.circle.fill" : "circle")
                                    .font(.title3)
                                    .foregroundStyle(taken ? Color.green : Color.secondary)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(supp.name).font(.subheadline)
                                        .strikethrough(taken).foregroundStyle(taken ? .secondary : .primary)
                                    Text(supp.note).font(.caption2).foregroundStyle(.tertiary)
                                }
                                Spacer()
                            }
                            .frame(minHeight: 36)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    private func slotTime(_ slot: SupplementSlot) -> String {
        switch slot {
        case .morning: String(format: "%02d:%02d", plan.morningSupplementHour, plan.morningSupplementMinute)
        case .afterLunch: String(format: "%02d:%02d", plan.lunchSupplementHour, plan.lunchSupplementMinute)
        }
    }

    // MARK: - Water (today only)

    private var waterCard: some View {
        let ml = log(for: Date())?.waterMilliliters ?? 0
        let goal = Reminders.hydrationGoalMilliliters
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Water", systemImage: "drop.fill").font(.headline).foregroundStyle(.blue)
                Spacer()
                Text("\(Double(ml)/1000, specifier: "%.1f") / \(goal/1000) L")
                    .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
            }
            ProgressView(value: Double(ml), total: Double(goal)).tint(.blue)
            HStack {
                Button { ensureLog(for: Date()).waterMilliliters = max(0, ml - 250) } label: {
                    Image(systemName: "minus.circle.fill").font(.title2)
                }
                Spacer()
                Text("+250 ml per glass").font(.caption).foregroundStyle(.tertiary)
                Spacer()
                Button { ensureLog(for: Date()).waterMilliliters = min(goal + 1000, ml + 250) } label: {
                    Image(systemName: "plus.circle.fill").font(.title2)
                }
            }
            .tint(.blue)
        }
        .padding()
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    // MARK: - Log helpers

    private func log(for date: Date) -> DailyLogEntity? {
        let key = DailyLogEntity.key(for: date)
        return logs.first { $0.dayKey == key }
    }

    @discardableResult
    private func ensureLog(for date: Date) -> DailyLogEntity {
        if let existing = log(for: date) { return existing }
        let log = DailyLogEntity(dayKey: DailyLogEntity.key(for: date))
        context.insert(log)
        return log
    }

    private func errorCard(_ message: String) -> some View {
        Label(message, systemImage: "exclamationmark.triangle.fill")
            .font(.footnote).padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
    }
}

/// Sunday → Saturday, with today ringed and dotted.
struct DayStrip: View {
    @Binding var selected: Int
    let today: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0...6, id: \.self) { offset in
                let isSelected = offset == selected
                let isToday = offset == today
                Button {
                    withAnimation(.snappy) { selected = offset }
                } label: {
                    VStack(spacing: 3) {
                        Text(CookScheduler.shortWeekdayName(forOffset: offset))
                            .font(.caption2.weight(.semibold))
                        Text(AppModel.date(forOffset: offset).formatted(.dateTime.day()))
                            .font(.headline.monospacedDigit())
                        Circle()
                            .fill(isToday ? (isSelected ? Color.white : Color.accentColor) : Color.clear)
                            .frame(width: 5, height: 5)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .foregroundStyle(isSelected ? Color.white : (isToday ? Color.accentColor : Color.primary))
                    .background(isSelected ? Color.accentColor : Color(.secondarySystemGroupedBackground),
                                in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(isToday && !isSelected ? Color.accentColor : .clear, lineWidth: 2))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(CookScheduler.weekdayName(forOffset: offset))\(isToday ? ", today" : "")")
            }
        }
    }
}

extension Array where Element: Hashable {
    /// Keeps the first of each repeated element, in order.
    func uniqued() -> [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}
