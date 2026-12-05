import SwiftUI
import SwiftData
import MealPrepCore

/// The weekly shopping list: every ingredient the whole Sunday–Saturday plan
/// needs, minus what's already in the fridge, grouped by store section. Tick
/// items off in the shop, then put everything ticked into the fridge in one tap.
struct ShoppingListView: View {
    let plan: TrainerPlanEntity
    /// True when shown as a sheet (from the notification) rather than a tab.
    var showsDone = false

    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var fridgeEntities: [FridgeItemEntity]
    @Query private var lists: [ShoppingListEntity]
    @State private var showAtHome = false

    /// One line of the list with what's already at home taken off.
    struct Line: Identifiable {
        let item: GroceryItem
        let ingredient: Ingredient?
        let haveGrams: Double
        var id: String { item.id }
        var toBuyGrams: Double { max(0, item.totalRawGrams - haveGrams) }
        var isCoveredAtHome: Bool { toBuyGrams < 1 }
    }

    private var weekKey: String { ShoppingListEntity.key(weekStart: AppModel.currentWeekStart()) }
    private var state: ShoppingListEntity? { lists.first { $0.weekKey == weekKey } }

    private var lines: [Line] {
        let have = Dictionary(fridgeEntities.map { ($0.ingredientID, $0.quantityGrams) }, uniquingKeysWith: +)
        return model.groceryItems(for: plan).map {
            Line(item: $0, ingredient: model.ingredient($0.ingredientID), haveGrams: have[$0.ingredientID] ?? 0)
        }
    }
    private var toBuy: [Line] { lines.filter { !$0.isCoveredAtHome } }
    private var atHome: [Line] { lines.filter(\.isCoveredAtHome) }
    private var checkedToBuy: [Line] { toBuy.filter { state?.isChecked($0.id) == true } }

    var body: some View {
        NavigationStack {
            List {
                headerSection
                if lines.isEmpty {
                    ContentUnavailableView("Nothing to buy", systemImage: "cart",
                                           description: Text("The list builds from this week's meal plan."))
                }
                ForEach(StoreSection.allCases, id: \.self) { section in
                    let rows = toBuy.filter { $0.item.section == section }
                    if !rows.isEmpty {
                        Section {
                            ForEach(rows) { row($0) }
                        } header: {
                            Label(section.displayName, systemImage: section.icon)
                        }
                    }
                }
                if !atHome.isEmpty {
                    Section {
                        DisclosureGroup(isExpanded: $showAtHome) {
                            ForEach(atHome) { line in
                                HStack {
                                    Image(systemName: "house.fill").foregroundStyle(.green)
                                    Text(line.item.name)
                                    Spacer()
                                    Text("have \(Fmt.amount(line.haveGrams, ingredient: line.ingredient))")
                                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                }
                            }
                        } label: {
                            Text("Already at home (\(atHome.count))").font(.subheadline.weight(.semibold))
                        }
                    }
                }
            }
            .safeAreaInset(edge: .bottom) { putAwayButton }
            .navigationTitle("Shopping list")
            .toolbar {
                if showsDone {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                }
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Button("Untick everything", systemImage: "arrow.uturn.backward") {
                            state?.checkedIngredientIDs = []
                            state?.addedToFridge = false
                        }
                    } label: { Image(systemName: "ellipsis.circle") }
                }
            }
        }
    }

    // MARK: - Pieces

    private var headerSection: some View {
        let start = AppModel.currentWeekStart()
        let end = CookScheduler.date(forOffset: 6, weekStart: start)
        let fmt = Date.FormatStyle().day().month(.abbreviated)
        return Section {
            VStack(alignment: .leading, spacing: 6) {
                Text("Everything for \(start.formatted(fmt)) – \(end.formatted(fmt))")
                    .font(.subheadline.weight(.semibold))
                Text("\(toBuy.count) to buy · \(checkedToBuy.count) in the basket · \(atHome.count) already at home")
                    .font(.caption).foregroundStyle(.secondary)
                ProgressView(value: Double(checkedToBuy.count), total: Double(max(1, toBuy.count)))
                    .tint(.green)
            }
            .padding(.vertical, 4)
        } footer: {
            Text("One shop a week covers the whole plan (Sunday to Saturday). Amounts are raw weights; what's in your fridge is already taken off.")
        }
    }

    private func row(_ line: Line) -> some View {
        let checked = state?.isChecked(line.id) == true
        return Button {
            ensureState().toggle(line.id)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(checked ? Color.green : Color.secondary)
                FoodPhoto.ingredient(id: line.id, section: line.ingredient?.section)
                    .opacity(checked ? 0.5 : 1)
                VStack(alignment: .leading, spacing: 2) {
                    Text(line.item.name)
                        .strikethrough(checked)
                        .foregroundStyle(checked ? .secondary : .primary)
                    if line.haveGrams > 0 {
                        Text("need \(Fmt.amount(line.item.totalRawGrams, ingredient: line.ingredient)) · have \(Fmt.amount(line.haveGrams, ingredient: line.ingredient))")
                            .font(.caption2).foregroundStyle(.tertiary)
                    }
                }
                Spacer()
                Text(Fmt.amount(line.toBuyGrams, ingredient: line.ingredient))
                    .font(.subheadline.monospacedDigit().weight(.semibold))
                    .foregroundStyle(checked ? .secondary : .primary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var putAwayButton: some View {
        if !checkedToBuy.isEmpty {
            Button {
                putAway()
            } label: {
                Label("Put \(checkedToBuy.count) item\(checkedToBuy.count == 1 ? "" : "s") in the fridge",
                      systemImage: "refrigerator.fill")
                    .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .padding()
            .background(.bar)
        } else if state?.addedToFridge == true {
            Label("Shopping put away in the fridge", systemImage: "checkmark.seal.fill")
                .font(.subheadline.weight(.semibold)).foregroundStyle(.green)
                .frame(maxWidth: .infinity).padding().background(.bar)
        }
    }

    // MARK: - Actions

    @discardableResult
    private func ensureState() -> ShoppingListEntity {
        if let state { return state }
        let new = ShoppingListEntity(weekKey: weekKey)
        context.insert(new)
        return new
    }

    /// Adds the bought amount of every ticked item to the fridge (frozen-aisle
    /// items go to the freezer), topping up anything already there.
    private func putAway() {
        for line in checkedToBuy {
            let location = line.item.section.storage
            if let existing = fridgeEntities.first(where: { $0.ingredientID == line.id }) {
                existing.quantityGrams += line.toBuyGrams
                existing.addedDate = Date()
            } else {
                context.insert(FridgeItemEntity(ingredientID: line.id, quantityGrams: line.toBuyGrams,
                                                location: location))
            }
        }
        ensureState().addedToFridge = true
        try? context.save()
    }
}
