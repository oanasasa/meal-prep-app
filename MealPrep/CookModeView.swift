import SwiftUI
import SwiftData
import MealPrepCore

struct CookModeView: View {
    let sessionID: String
    let plan: TrainerPlanEntity
    /// The week to record this cook against (defaults to the current week).
    var weekStart: Date? = nil

    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var cookLogs: [CookSessionLogEntity]
    @Query private var fridgeEntities: [FridgeItemEntity]

    private var week: VariantWeek? { model.variantWeek(for: plan) }
    /// "now-<day>": a switched day, everything cooked right away.
    private var cookNowDay: Int? {
        sessionID.hasPrefix("now-") ? Int(sessionID.dropFirst(4)) : nil
    }
    private var session: CookSession? {
        if let day = cookNowDay {
            return CookSession(id: sessionID, title: "Cook it now", cookDayOffset: day, prepDayOffsets: [day])
        }
        return week?.cookSessions.first { $0.id == sessionID }
    }
    private var cookPlan: CookPlan? {
        guard let week else { return nil }
        return model.cookPlan(sessionID: sessionID, week: week, plan: plan)
    }
    private var sessionKey: String {
        CookSessionLogEntity.key(weekStart: weekStart ?? AppModel.currentWeekStart(), sessionID: sessionID)
    }
    private var log: CookSessionLogEntity? { cookLogs.first { $0.sessionKey == sessionKey } }
    private var isCooked: Bool { log?.isCooked ?? false }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if let session, let cookPlan {
                        headerCard(session: session, plan: cookPlan)
                        if !cookPlan.prepChecklist.isEmpty {
                            prepChecklistCard(cookPlan)
                        }
                        ForEach(cookPlan.stations) { station in
                            stationCard(station)
                        }
                        ForEach(cookPlan.batchGuides) { guide in
                            batchGuideCard(guide)
                        }
                        batchGramsCard(cookPlan)
                        markCookedButton
                    } else {
                        ContentUnavailableView("Couldn't build this session", systemImage: "exclamationmark.triangle",
                                               description: Text("Try reopening from the Week tab."))
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(session?.title ?? "Cook Mode")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }

    // MARK: - Header

    private func headerCard(session: CookSession, plan cp: CookPlan) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "timer").font(.title2).foregroundStyle(.orange)
                Text("~\(cp.totalMinutes) min").font(.title2.weight(.bold))
                Spacer()
                if isCooked {
                    Label("Cooked", systemImage: "checkmark.seal.fill")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(.green)
                }
            }
            Text(cookNowDay != nil
                 ? "Everything for \(CookScheduler.weekdayName(forOffset: session.cookDayOffset))'s new plan, made now · run oven, air fryer and stovetop in parallel"
                 : "Tonight's dinner + " + session.prepDayOffsets
                    .map { CookScheduler.weekdayName(forOffset: $0) }.joined(separator: ", ")
                    + "'s breakfast, lunch & snack · run oven, air fryer and stovetop in parallel")
                .font(.subheadline).foregroundStyle(.secondary)
            if cp.isOverBudget {
                Label("Longer than the ~\(cp.budgetMinutes) min budget", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(.orange)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    // MARK: - Stations (merged parallel flow)

    private func stationCard(_ station: StationPlan) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: icon(for: station.method)).foregroundStyle(.tint)
                Text(name(for: station.method)).font(.headline)
                Spacer()
                Text("~\(station.stationMinutes) min").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(station.steps) { instance in
                StepRow(instance: instance)
                if instance.id != station.steps.last?.id { Divider() }
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    private func icon(for method: CookMethod) -> String {
        switch method {
        case .oven: return "flame.fill"
        case .airFryer: return "wind"
        case .stovetop: return "frying.pan.fill"
        case .riceCooker: return "microwave.fill"
        case .noCook: return "hand.raised.fill"
        }
    }
    private func name(for method: CookMethod) -> String {
        switch method {
        case .oven: return "Oven"
        case .airFryer: return "Air fryer"
        case .stovetop: return "Stovetop"
        case .riceCooker: return "Rice cooker"
        case .noCook: return "Assembly"
        }
    }

    // MARK: - Batch grams

    private func batchGramsCard(_ cp: CookPlan) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("SHOPPING CHECK — TOTAL RAW FOR THIS SESSION").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            ForEach(cp.batchGrams) { item in
                HStack {
                    Text(item.name)
                    Spacer()
                    Text(displayAmount(item)).monospacedDigit().foregroundStyle(.secondary)
                }
                .font(.subheadline)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    private func displayAmount(_ item: BatchIngredientAmount) -> String {
        if item.unit == .piece { return "\(Fmt.g(item.totalRawGrams)) g raw" }
        return "\(Fmt.g(item.totalRawGrams)) g raw"
    }

    // MARK: - Batch-cook guide (cook total → weigh → divide)

    private func batchGuideCard(_ guide: BatchCookGuide) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(guide.mealName.uppercased()).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            ForEach(guide.ingredients) { ing in
                HStack {
                    Text(ing.name)
                    Spacer()
                    Text(cookedText(ing)).monospacedDigit().foregroundStyle(.secondary)
                }
                .font(.subheadline)
            }
            Divider()
            if guide.containers.count == 1, let only = guide.containers.first {
                Label("Pack it into 1 container for \(CookScheduler.weekdayName(forOffset: only.dayOffset)) (~\(Fmt.g(guide.expectedCookedTotalGrams)) g cooked).",
                      systemImage: "takeoutbag.and.cup.and.straw.fill")
                    .font(.subheadline)
            } else if guide.isEqualSplit {
                Label("After cooking, weigh the total (~\(Fmt.g(guide.expectedCookedTotalGrams)) g) and divide into \(guide.containers.count) equal container\(guide.containers.count == 1 ? "" : "s").",
                      systemImage: "scalemass.fill")
                    .font(.subheadline)
            } else {
                Label("After cooking, weigh the total (~\(Fmt.g(guide.expectedCookedTotalGrams)) g) and split it:",
                      systemImage: "scalemass.fill")
                    .font(.subheadline)
                ForEach(guide.containers) { c in
                    HStack {
                        Text(CookScheduler.weekdayName(forOffset: c.dayOffset))
                        Spacer()
                        Text("\(Int((c.fraction * 100).rounded()))% · ~\(Fmt.g(c.fraction * guide.expectedCookedTotalGrams)) g")
                            .monospacedDigit().foregroundStyle(.secondary)
                    }
                    .font(.caption)
                }
            }
            Text("No need to weigh raw meat per portion.").font(.caption2).foregroundStyle(.tertiary)
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    private func cookedText(_ ing: BatchCookGuide.Ingredient) -> String {
        let raw = "\(Fmt.g(ing.totalRawGrams)) \(ing.unit == .milliliter ? "ml" : "g") raw"
        guard abs(ing.expectedCookedGrams - ing.totalRawGrams) > 1 else { return raw }
        return raw + " → ~\(Fmt.g(ing.expectedCookedGrams)) g cooked"
    }

    // MARK: - Every-2-days breakfast & snack prep

    private func prepChecklistCard(_ cp: CookPlan) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(cookNowDay != nil ? "NO-COOK — JUST ASSEMBLE" : "TOMORROW — NO-COOK PREP").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            ForEach(cp.prepChecklist) { item in
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(CookScheduler.weekdayName(forOffset: item.dayOffset)) \(item.mealType.displayName.lowercased()) · \(item.mealName)"
                         + (item.servings > 1 ? " ×\(item.servings)" : ""))
                        .font(.subheadline.weight(.semibold))
                    Text(item.lines.map { "\(model.ingredient($0.ingredientID)?.name ?? $0.ingredientID) \(Fmt.g($0.baseRawGrams)) g" }
                        .joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary)
                    if let note = item.note {
                        Text(note).font(.caption2).foregroundStyle(.tertiary)
                    }
                }
            }
            if cp.prepChecklist.contains(where: { $0.lines.contains { $0.ingredientID == "egg-whole" } }) {
                Label("Boil eggs 10–11 min (or air fryer 15 min at 150°C). Keep them unpeeled, max 2 days.",
                      systemImage: "info.circle")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    // MARK: - Mark as cooked

    private var markCookedButton: some View {
        Button {
            let entry = log ?? {
                let new = CookSessionLogEntity(sessionKey: sessionKey)
                context.insert(new)
                return new
            }()
            let wasCooked = entry.isCooked
            entry.isCooked.toggle()
            entry.cookedAt = entry.isCooked ? Date() : nil
            if entry.isCooked, let week {
                MealNotificationScheduler.cancelCookReminder(for: sessionID)
            }
            // Decrement the fridge by exactly what this session used, once —
            // only on the false→true transition, so re-toggling doesn't
            // double-subtract. Also snapshot exactly what was cooked, so an
            // edit to the variant afterward can't silently rewrite history.
            if entry.isCooked && !wasCooked, let cookPlan, let session, let week {
                decrementFridge(by: cookPlan.batchGrams)
                let cookedMeals = cookNowDay != nil
                    ? (week.day(session.cookDayOffset)?.meals ?? []).map(\.meal).filter { !$0.cookSteps.isEmpty }
                    : session.coversDayOffsets
                        .compactMap { week.day($0) }
                        .flatMap { $0.meals }
                        .filter { $0.cookSessionID == sessionID }
                        .map(\.meal)
                entry.recordSnapshot(cookedMeals)
            }
        } label: {
            Label(isCooked ? "Marked as cooked" : "Mark session as cooked",
                  systemImage: isCooked ? "checkmark.circle.fill" : "circle")
                .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
        }
        .buttonStyle(.borderedProminent)
        .tint(isCooked ? .green : .accentColor)
        .controlSize(.large)
    }

    /// Uses up fridge stock for exactly what this session cooked. Clamps at
    /// zero and simply skips ingredients that aren't tracked in the fridge
    /// (e.g. spices) rather than erroring.
    private func decrementFridge(by batch: [BatchIngredientAmount]) {
        for amount in batch {
            guard let entity = fridgeEntities.first(where: { $0.ingredientID == amount.ingredientID }) else { continue }
            entity.quantityGrams = max(0, entity.quantityGrams - amount.totalRawGrams)
            if entity.quantityGrams == 0 { context.delete(entity) }
        }
    }
}

/// One instruction row with a small built-in countdown timer.
private struct StepRow: View {
    let instance: CookStepInstance
    @State private var timer = StepTimer()

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(instance.step.text).font(.subheadline)
                Text(instance.mealName).font(.caption2).foregroundStyle(.tertiary)
            }
            Spacer()
            timerControl
        }
        .padding(.vertical, 2)
    }

    private var timerControl: some View {
        HStack(spacing: 6) {
            Text(timer.displayText(totalMinutes: instance.step.minutes))
                .font(.caption.monospacedDigit())
                .foregroundStyle(timer.isRunning ? .orange : .secondary)
            Button {
                timer.toggle(totalMinutes: instance.step.minutes)
            } label: {
                Image(systemName: timer.isRunning ? "pause.circle.fill" : "play.circle.fill")
                    .font(.title3)
            }
        }
    }
}

/// A tiny self-contained per-step countdown. Not persisted — cook mode timers
/// are ephemeral to the current cooking session in the UI.
@Observable
private final class StepTimer {
    var remainingSeconds: Int?
    var isRunning = false
    private var tickTask: Task<Void, Never>?

    func toggle(totalMinutes: Int) {
        if isRunning {
            isRunning = false
            tickTask?.cancel()
            return
        }
        if remainingSeconds == nil { remainingSeconds = totalMinutes * 60 }
        isRunning = true
        tickTask = Task { [weak self] in
            while let self, self.isRunning, let remaining = self.remainingSeconds, remaining > 0 {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                self.remainingSeconds = remaining - 1
            }
            self?.isRunning = false
        }
    }

    func displayText(totalMinutes: Int) -> String {
        let seconds = remainingSeconds ?? totalMinutes * 60
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}
