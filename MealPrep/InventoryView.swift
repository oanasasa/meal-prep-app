import SwiftUI
import SwiftData
import MealPrepCore

/// Fast fridge/freezer/pantry inventory: add items, tap to decrement as
/// they're used, swipe to remove or move between fridge and freezer, and a
/// "do not eat" flag for perishable proteins past the 2-day rule (frozen food
/// gets ~3 months instead). Also lists any cooked meal portions in the freezer.
struct InventoryView: View {
    let plan: TrainerPlanEntity
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Query(sort: \FridgeItemEntity.ingredientID) private var items: [FridgeItemEntity]
    @Query(sort: \StoredMealEntity.storedDate) private var storedMeals: [StoredMealEntity]
    @State private var showAddSheet = false
    @State private var showRestock = false

    var body: some View {
        NavigationStack {
            List {
                if !storedMeals.isEmpty {
                    Section {
                        ForEach(storedMeals) { meal in storedMealRow(meal) }
                            .onDelete { offsets in for i in offsets { context.delete(storedMeals[i]) } }
                    } header: {
                        Text("Cooked meals in the freezer")
                    } footer: {
                        Text("Tap to take one out.")
                    }
                }
                Section {
                    Button { showAddSheet = true } label: {
                        Label("Add groceries from your plan", systemImage: "plus.circle.fill")
                            .font(.headline)
                    }
                } footer: {
                    Text("Pick from the ingredients your meals use — or tick items off in the Shopping tab and put them away in one go.")
                }
                if items.isEmpty && storedMeals.isEmpty {
                    ContentUnavailableView("Fridge is empty", systemImage: "refrigerator",
                                           description: Text("Add what you have to keep track of it."))
                } else {
                    let fridge = items.filter { $0.location == .fridge }
                    let freezer = items.filter { $0.location == .freezer }
                    if !fridge.isEmpty {
                        Section("Fridge & pantry") {
                            ForEach(fridge) { item in itemRow(item) }
                                .onDelete { offsets in for i in offsets { context.delete(fridge[i]) } }
                        }
                    }
                    if !freezer.isEmpty {
                        Section("Freezer (raw)") {
                            ForEach(freezer) { item in itemRow(item) }
                                .onDelete { offsets in for i in offsets { context.delete(freezer[i]) } }
                        }
                    }
                }
            }
            .navigationTitle("Fridge & Freezer")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { showAddSheet = true } label: { Image(systemName: "plus") }
                }
                ToolbarItem(placement: .topBarLeading) {
                    Button { showRestock = true } label: { Label("Restock", systemImage: "cart.fill") }
                }
            }
            .sheet(isPresented: $showAddSheet) { AddFridgeItemView(plan: plan) }
            .sheet(isPresented: $showRestock) { RestockView(plan: plan) }
        }
    }

    private func itemRow(_ item: FridgeItemEntity) -> some View {
        let ingredient = model.ingredient(item.ingredientID)
        let expired = ingredient.map {
            MealPrepCore.FridgeExpiry.isExpired(item: item.asFridgeItem, ingredient: $0)
        } ?? false
        let age = MealPrepCore.FridgeExpiry.ageInDays(addedDate: item.addedDate)

        // Whole row is tappable to decrement (matching the trailing minus button),
        // not just the icon. Swipe-to-delete still removes the item entirely.
        return Button {
            decrement(item)
        } label: {
            HStack(spacing: 12) {
                FoodPhoto.ingredient(id: item.ingredientID, section: ingredient?.section)
                VStack(alignment: .leading, spacing: 3) {
                    Text(ingredient?.name ?? item.ingredientID).font(.subheadline).foregroundStyle(.primary)
                    if expired {
                        Label("Do not eat — \(age)d old", systemImage: "exclamationmark.triangle.fill")
                            .font(.caption2).foregroundStyle(.red)
                    } else if item.location == .freezer {
                        Text("Frozen · \(age)d").font(.caption2).foregroundStyle(.cyan)
                    } else if ingredient?.isPerishableProtein == true {
                        Text(age == 0 ? "Added today" : "\(age)d old")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Text(displayQuantity(item, ingredient: ingredient))
                    .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                Image(systemName: "minus.circle.fill").font(.title3).foregroundStyle(.tint)
            }
            .contentShape(Rectangle())
            .opacity(expired ? 0.5 : 1.0)
        }
        .buttonStyle(.plain)
        .swipeActions(edge: .leading) {
            Button {
                item.location = item.location == .fridge ? .freezer : .fridge
                item.addedDate = Date()
            } label: {
                Label(item.location == .fridge ? "Freeze" : "To fridge",
                      systemImage: item.location == .fridge ? "snowflake" : "refrigerator")
            }
            .tint(.cyan)
        }
    }

    private func storedMealRow(_ meal: StoredMealEntity) -> some View {
        let age = MealPrepCore.FridgeExpiry.ageInDays(addedDate: meal.storedDate)
        return Button {
            meal.portions -= 1
            if meal.portions <= 0 { context.delete(meal) }
        } label: {
            HStack {
                Image(systemName: "snowflake").foregroundStyle(.cyan)
                VStack(alignment: .leading, spacing: 3) {
                    Text(meal.mealName).font(.subheadline).foregroundStyle(.primary)
                    if meal.isExpired {
                        Label("Over 3 months — do not eat", systemImage: "exclamationmark.triangle.fill")
                            .font(.caption2).foregroundStyle(.red)
                    } else {
                        Text(age == 0 ? "Frozen today" : "Frozen \(age)d ago").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Text("\(meal.portions) left").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                Image(systemName: "minus.circle.fill").font(.title3).foregroundStyle(.tint)
            }
            .contentShape(Rectangle())
            .opacity(meal.isExpired ? 0.5 : 1.0)
        }
        .buttonStyle(.plain)
    }

    private func displayQuantity(_ item: FridgeItemEntity, ingredient: Ingredient?) -> String {
        if let ingredient, ingredient.unit == .piece, let per = ingredient.gramsPerPiece, per > 0 {
            let pieces = (item.quantityGrams / per).rounded()
            return "\(Int(pieces)) pc"
        }
        return "\(Int(item.quantityGrams.rounded())) g"
    }

    private func decrement(_ item: FridgeItemEntity) {
        let ingredient = model.ingredient(item.ingredientID)
        let step = (ingredient?.unit == .piece ? ingredient?.gramsPerPiece : nil) ?? 50
        item.quantityGrams = max(0, item.quantityGrams - step)
        if item.quantityGrams == 0 { context.delete(item) }
    }

}

/// Quick add: the ingredients your meal plan uses are listed ready to tick —
/// each pre-filled with what the week needs — and any other ingredient is one
/// search away. Tick several, adjust amounts, add them all in one go.
struct AddFridgeItemView: View {
    let plan: TrainerPlanEntity
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var existing: [FridgeItemEntity]

    @State private var query = ""
    /// Selected ingredient → amount in its display unit (pieces or g/ml).
    @State private var amounts: [String: Double] = [:]
    @State private var locations: [String: StorageLocation] = [:]

    private var weekNeeds: [String: Double] {
        Dictionary(model.groceryItems(for: plan).map { ($0.ingredientID, $0.totalRawGrams) },
                   uniquingKeysWith: +)
    }

    private var planIngredients: [Ingredient] {
        weekNeeds.keys.compactMap { model.ingredient($0) }
            .sorted { ($0.section.rawValue, $0.name) < ($1.section.rawValue, $1.name) }
    }

    private var searchResults: [Ingredient] {
        guard !query.isEmpty else { return [] }
        return model.database.all
            .filter { $0.name.localizedCaseInsensitiveContains(query) }
            .sorted { $0.name < $1.name }
            .prefix(40).map { $0 }
    }

    var body: some View {
        NavigationStack {
            List {
                if query.isEmpty {
                    let selected = amounts.keys.compactMap { model.ingredient($0) }
                        .filter { weekNeeds[$0.id] == nil }.sorted { $0.name < $1.name }
                    if !selected.isEmpty {
                        Section("Also adding") { ForEach(selected, id: \.id) { row($0) } }
                    }
                    ForEach(StoreSection.allCases, id: \.self) { section in
                        let items = planIngredients.filter { $0.section == section }
                        if !items.isEmpty {
                            Section {
                                ForEach(items, id: \.id) { row($0) }
                            } header: {
                                Label(section.displayName, systemImage: section.icon)
                            }
                        }
                    }
                } else {
                    Section("All ingredients") {
                        if searchResults.isEmpty {
                            Text("No ingredient called “\(query)”").foregroundStyle(.secondary)
                        }
                        ForEach(searchResults, id: \.id) { row($0) }
                    }
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Search all ingredients")
            .navigationTitle("Add to fridge")
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            .keyboardDoneButton()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(amounts.isEmpty ? "Add" : "Add \(amounts.count)") { addAll() }
                        .disabled(amounts.isEmpty)
                }
            }
            .safeAreaInset(edge: .top) {
                Text("Tick what you bought. Amounts start at what this week's plan needs.")
                    .font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity).padding(.vertical, 6)
                    .background(.bar)
            }
        }
    }

    private func isPiece(_ ing: Ingredient) -> Bool {
        ing.unit == .piece && (ing.gramsPerPiece ?? 0) > 0
    }

    private func unitLabel(_ ing: Ingredient) -> String {
        isPiece(ing) ? "pc" : (ing.unit == .milliliter ? "ml" : "g")
    }

    /// The week's need in display units, or a sensible single pack.
    private func defaultAmount(_ ing: Ingredient) -> Double {
        let grams = weekNeeds[ing.id] ?? (isPiece(ing) ? ing.gramsPerPiece ?? 100 : 250)
        if isPiece(ing), let per = ing.gramsPerPiece { return (grams / per).rounded(.up) }
        return (grams / 10).rounded(.up) * 10
    }

    private func row(_ ing: Ingredient) -> some View {
        let isOn = amounts[ing.id] != nil
        let have = existing.first { $0.ingredientID == ing.id }?.quantityGrams ?? 0
        return VStack(alignment: .leading, spacing: 8) {
            Button {
                if isOn {
                    amounts[ing.id] = nil
                } else {
                    amounts[ing.id] = defaultAmount(ing)
                    locations[ing.id] = ing.section.storage
                }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: isOn ? "checkmark.circle.fill" : "plus.circle")
                        .font(.title3).foregroundStyle(isOn ? Color.green : Color.accentColor)
                    FoodPhoto.ingredient(id: ing.id, section: ing.section, size: 36)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ing.name).foregroundStyle(.primary)
                        HStack(spacing: 8) {
                            if let need = weekNeeds[ing.id] {
                                Text("week needs \(Fmt.amount(need, ingredient: ing))")
                            }
                            if have > 0 {
                                Text("have \(Fmt.amount(have, ingredient: ing))").foregroundStyle(.green)
                            }
                        }
                        .font(.caption2).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isOn {
                HStack(spacing: 10) {
                    TextField("Amount", value: Binding(
                        get: { amounts[ing.id] ?? 0 },
                        set: { amounts[ing.id] = max(0, $0) }
                    ), format: .number)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 70)
                        .textFieldStyle(.roundedBorder)
                    Text(unitLabel(ing)).foregroundStyle(.secondary)
                    Spacer()
                    Picker("Store in", selection: Binding(
                        get: { locations[ing.id] ?? .fridge },
                        set: { locations[ing.id] = $0 }
                    )) {
                        Image(systemName: "refrigerator").tag(StorageLocation.fridge)
                        Image(systemName: "snowflake").tag(StorageLocation.freezer)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 100)
                }
                .padding(.leading, 36)
            }
        }
    }

    private func addAll() {
        for (id, amount) in amounts where amount > 0 {
            guard let ing = model.ingredient(id) else { continue }
            let grams = isPiece(ing) ? amount * (ing.gramsPerPiece ?? 1) : amount
            let location = locations[id] ?? .fridge
            if let current = existing.first(where: { $0.ingredientID == id }) {
                current.quantityGrams += grams
                current.addedDate = Date()
                current.location = location
            } else {
                context.insert(FridgeItemEntity(ingredientID: id, quantityGrams: grams, location: location))
            }
        }
        try? context.save()
        dismiss()
    }
}
