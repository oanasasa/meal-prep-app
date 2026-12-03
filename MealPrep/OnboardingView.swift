import SwiftUI
import SwiftData
import MealPrepCore

/// First launch: one screen. The trainer's plan is loaded straight away, and
/// everything (meals, grams, how often each day variant repeats) can be changed
/// later in the Plan tab.
struct OnboardingView: View {
    @Environment(\.modelContext) private var context
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                Image(systemName: "fork.knife.circle.fill")
                    .font(.system(size: 64)).foregroundStyle(.tint)
                    .padding(.top, 48)
                Text("Cooking daily\nwith Oana").font(.largeTitle.bold()).multilineTextAlignment(.center)
                Text("Your trainer's plan, ready to go. You can change any meal later in the Plan tab.")
                    .font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center)

                VStack(alignment: .leading, spacing: 14) {
                    bullet("frying.pan.fill", .orange,
                           "Every evening: cook tonight's dinner, then prep tomorrow's breakfast, lunch & snack.")
                    bullet("checkmark.circle.fill", .green, "Tick off each meal as you eat it.")
                    bullet("cart.fill", .blue, "One shopping list for the whole week.")
                    bullet("refrigerator.fill", .cyan, "Add groceries to the fridge from a ready-made list.")
                    bullet("scalemass.fill", .secondary, "All grams are raw — a kitchen scale is a must.")
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))

                Button { start(withDefaultPlan: true) } label: {
                    Text("Start with my plan").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                Button("Start with an empty plan instead") { start(withDefaultPlan: false) }
                    .font(.subheadline)
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
    }

    private func bullet(_ symbol: String, _ color: Color, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).foregroundStyle(color).frame(width: 24)
            Text(text).font(.subheadline).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func start(withDefaultPlan: Bool) {
        context.insert(TrainerPlanEntity())
        try? context.save()
        if withDefaultPlan {
            PlanDataSeeder.seed(context: context)
        }
        model.reload(context: context)
    }
}
