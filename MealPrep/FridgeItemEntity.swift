import Foundation
import SwiftData
import MealPrepCore

/// One row per ingredient in the fridge/pantry. Quantity is always raw grams
/// (piece items store their gram-equivalent; the UI converts for display).
/// Inline defaults on every property — SwiftData's lightweight migration needs
/// them on the declaration itself to backfill existing rows when new fields
/// are added later (a Phase-4 store-migration bug taught this the hard way).
@Model
final class FridgeItemEntity {
    @Attribute(.unique) var ingredientID: String = ""
    var quantityGrams: Double = 0
    var addedDate: Date = Date.distantPast
    /// "fridge" | "freezer". Frozen stock is exempt from the 2-day rule.
    var locationRaw: String = StorageLocation.fridge.rawValue

    init(ingredientID: String, quantityGrams: Double, addedDate: Date = Date(),
         location: StorageLocation = .fridge) {
        self.ingredientID = ingredientID
        self.quantityGrams = quantityGrams
        self.addedDate = addedDate
        self.locationRaw = location.rawValue
    }

    var location: StorageLocation {
        get { StorageLocation(rawValue: locationRaw) ?? .fridge }
        set { locationRaw = newValue.rawValue }
    }

    var asFridgeItem: FridgeItem {
        FridgeItem(ingredientID: ingredientID, quantityGrams: quantityGrams, addedDate: addedDate,
                   location: location)
    }
}

/// Cooked, portioned meals stored after a cook session — mostly the weekend
/// freezer session's lunches. Frozen: ~3 months; fridge: the strict 2 days.
@Model
final class StoredMealEntity {
    var mealID: String = ""
    var mealName: String = ""
    var portions: Int = 0
    var storedDate: Date = Date()
    var locationRaw: String = StorageLocation.freezer.rawValue

    init(mealID: String, mealName: String, portions: Int, storedDate: Date = Date(),
         location: StorageLocation = .freezer) {
        self.mealID = mealID
        self.mealName = mealName
        self.portions = portions
        self.storedDate = storedDate
        self.locationRaw = location.rawValue
    }

    var location: StorageLocation {
        get { StorageLocation(rawValue: locationRaw) ?? .freezer }
        set { locationRaw = newValue.rawValue }
    }

    var isExpired: Bool { FridgeExpiry.isCookedFoodExpired(storedOn: storedDate, location: location) }
}
