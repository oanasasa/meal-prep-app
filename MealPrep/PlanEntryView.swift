import SwiftUI
import SwiftData
import MealPrepCore

/// The Plan tab: edit the meal plan, cooking & reminder times, reference targets. Edits write straight
/// through to the SwiftData model, so the plan is persisted automatically.
struct PlanEntryView: View {
    @Bindable var plan: TrainerPlanEntity
    @Environment(AppModel.self) private var model
    @Query(sort: \VariantEntity.sortOrder) private var variantEntities: [VariantEntity]
    @Environment(\.modelContext) private var context
    @State private var showResetConfirm = false

    /// Active variants whose edits/substitutions moved them > ±5% kcal or
    /// protein away from the trainer's ORIGINAL total for that variant (each
    /// variant's own total is its target — change brief).
    private var driftingVariants: [(name: String, kcal: Double, deltaKcal: Double)] {
        variantEntities.filter(\.isActive).compactMap { variant in
            guard let original = variant.baseline,
                  let day = try? model.portioner.dayMacros(for: variant.asDayVariant()),
                  VariantDrift.isDrifted(original: original, current: day) else { return nil }
            return (variant.name, day.kcal, day.kcal - original.kcal)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NavigationLink {
                        VariantsListView(plan: plan)
                    } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Edit meal plan").font(.body)
                                Text("Change meals and grams, how often each day repeats")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: "square.and.pencil").foregroundStyle(.tint)
                        }
                    }
                    NavigationLink {
                        VariantsListView(plan: plan, startByAddingVariant: true)
                    } label: {
                        Label("Add your own meal or variant", systemImage: "plus.circle")
                    }
                    Button {
                        plan.planSeed &+= 1
                    } label: {
                        Label("Shuffle which day gets which variant", systemImage: "arrow.triangle.2.circlepath")
                    }
                    if !driftingVariants.isEmpty {
                        driftWarning
                    }
                } header: {
                    Text("Your meal plan")
                } footer: {
                    Text("You start from the trainer's default plan — edit anything here.")
                }

                Section {
                    LabeledContent {
                        Text("Every evening")
                    } label: {
                        Label("Cooking", systemImage: "frying.pan.fill").foregroundStyle(.orange)
                    }
                    timePicker("Cooking reminder", hour: $plan.cookHour, minute: $plan.cookMinute)
                } header: {
                    Text("Cooking")
                } footer: {
                    Text("Each evening: cook tonight's dinner, then prep tomorrow's breakfast, lunch and snack. Food is never more than a day old.")
                }

                Section {
                    timePicker("Morning", hour: $plan.morningSupplementHour, minute: $plan.morningSupplementMinute)
                    timePicker("After lunch", hour: $plan.lunchSupplementHour, minute: $plan.lunchSupplementMinute)
                } header: {
                    Text("Supplement reminders")
                } footer: {
                    Text("Morning: creatine, berberine, aloe vera and Inofem Duo in warm water. After lunch: omega-3 and DHA, with a carb-heavy meal.")
                }

                Section {
                    macroField("Calories", value: $plan.dailyKcal, unit: "kcal")
                    macroField("Protein", value: $plan.dailyProtein, unit: "g")
                    macroField("Carbs", value: $plan.dailyCarbs, unit: "g")
                    macroField("Fat", value: $plan.dailyFat, unit: "g")
                } header: {
                    Text("Daily targets (reference)")
                } footer: {
                    Text("Each day is judged against its own total from the trainer's plan, not these numbers.")
                }

                Section {
                    Button(role: .destructive) { showResetConfirm = true } label: {
                        Label("Reset to default plan", systemImage: "arrow.counterclockwise")
                    }
                }
            }
            .navigationTitle("Your Plan")
            .scrollDismissesKeyboard(.interactively)
            .keyboardDoneButton()
            .confirmationDialog("Reset to the default plan?", isPresented: $showResetConfirm, titleVisibility: .visible) {
                Button("Reset plan", role: .destructive) {
                    PlanDataSeeder.resetToDefault(context: context)
                    model.reload(context: context)
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This discards all your custom variants, meals, and edits, and restores the trainer's plan. This can't be undone.")
            }
            .onChange(of: reminderSignature) { _, _ in
                Task { await MealNotificationScheduler.reschedule(model: model, plan: plan) }
            }
        }
    }

    /// Every setting that changes which meal notifications fire, or when.
    private var reminderSignature: [Int] {
        [plan.planSeed, plan.cookHour, plan.cookMinute,
         plan.morningSupplementHour, plan.morningSupplementMinute,
         plan.lunchSupplementHour, plan.lunchSupplementMinute, plan.dayVariantOverrides.joined(separator: ",").hashValue]
    }

    private func timePicker(_ label: String, hour: Binding<Int>, minute: Binding<Int>) -> some View {
        HStack {
            Text(label)
            Spacer()
            DatePicker("", selection: Binding(
                get: {
                    Calendar.current.date(from: DateComponents(hour: hour.wrappedValue, minute: minute.wrappedValue)) ?? Date()
                },
                set: { newDate in
                    let c = Calendar.current.dateComponents([.hour, .minute], from: newDate)
                    hour.wrappedValue = c.hour ?? 0
                    minute.wrappedValue = c.minute ?? 0
                }
            ), displayedComponents: .hourAndMinute)
            .labelsHidden()
        }
    }

    private var driftWarning: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("These variants moved more than 5% from the trainer's original:",
                  systemImage: "exclamationmark.triangle.fill")
                .font(.caption.weight(.semibold)).foregroundStyle(.orange)
            ForEach(driftingVariants, id: \.name) { drift in
                Text("\(drift.name): \(Fmt.g(drift.kcal)) kcal (\(Fmt.signed(drift.deltaKcal)))")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }

    private func macroField(_ label: String, value: Binding<Double>, unit: String) -> some View {
        TappableFieldRow(label: label, unit: unit) { focus in
            TextField(label, value: value, format: .number)
                .multilineTextAlignment(.trailing)
                .keyboardType(.decimalPad)
                .frame(maxWidth: 90)
                .minimumScaleFactor(0.5)
                .focused(focus)
        }
    }
}
