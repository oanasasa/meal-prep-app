import SwiftUI
import UIKit
import MealPrepCore

/// Small rounded food photo. Photos are bundled in Assets.xcassets/Food
/// (Unsplash, see docs/PHOTO_CREDITS.md): `meal-<mealID>` and `ing-<ingredientID>`.
/// Anything without a photo (an edited or new meal, a rarer ingredient) gets a
/// tinted SF Symbol instead, so every row keeps the same shape.
struct FoodPhoto: View {
    let assetName: String
    let fallbackSymbol: String
    var size: CGFloat = 44

    var body: some View {
        Group {
            if let image = UIImage(named: assetName) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: fallbackSymbol)
                    .font(.system(size: size * 0.42))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(.tertiarySystemFill))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
        .accessibilityHidden(true)
    }
}

extension FoodPhoto {
    static func meal(_ meal: MealTemplate, size: CGFloat = 56) -> FoodPhoto {
        FoodPhoto(assetName: "meal-\(meal.id)", fallbackSymbol: meal.mealType.symbol, size: size)
    }

    static func ingredient(id: String, section: StoreSection?, size: CGFloat = 40) -> FoodPhoto {
        FoodPhoto(assetName: "ing-\(id)", fallbackSymbol: section?.icon ?? "basket", size: size)
    }
}

extension MealType {
    var symbol: String {
        switch self {
        case .breakfast: "sun.horizon.fill"
        case .lunch: "takeoutbag.and.cup.and.straw.fill"
        case .snack: "carrot.fill"
        case .dinner: "fork.knife"
        }
    }
}
