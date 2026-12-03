import Foundation
import SwiftData

/// What's been ticked off on one week's shopping list. Keyed by the Sunday the
/// plan week starts on, so the list resets by itself every week.
@Model
final class ShoppingListEntity {
    @Attribute(.unique) var weekKey: String = ""
    var checkedIngredientIDs: [String] = []
    /// Set once the checked items were moved into the fridge.
    var addedToFridge: Bool = false

    init(weekKey: String) {
        self.weekKey = weekKey
    }

    static func key(weekStart: Date, calendar: Calendar = .current) -> String {
        DailyLogEntity.key(for: weekStart, calendar: calendar)
    }

    func isChecked(_ id: String) -> Bool { checkedIngredientIDs.contains(id) }

    func toggle(_ id: String) {
        if let idx = checkedIngredientIDs.firstIndex(of: id) {
            checkedIngredientIDs.remove(at: idx)
        } else {
            checkedIngredientIDs.append(id)
        }
    }
}
