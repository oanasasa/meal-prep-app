# Cook with Oana

**A native iOS app that turns a personal trainer's macro plan into a short evening cooking routine.** You cook tonight's dinner and prep tomorrow's breakfast, lunch and snack, all hitting the trainer's numbers to the gram.

I built it for myself, I use it every day, and I change it based on what actually happens in my kitchen.

<p align="center">
  <img src="docs/screenshots/today-light.png" width="280" alt="Today screen, light mode">
  &nbsp;&nbsp;
  <img src="docs/screenshots/today-dark.png" width="280" alt="Today screen, dark mode">
</p>

![Swift](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)
![SwiftUI](https://img.shields.io/badge/SwiftUI-iOS%2017%2B-0D96F6?logo=apple&logoColor=white)
![SwiftData](https://img.shields.io/badge/SwiftData-local--first-34C759)
![Tests](https://img.shields.io/badge/tests-105%20passing-brightgreen)

---

## The problem

My trainer gave me a strict plan: four day "variants" (V1–V4), each with exact raw grams for breakfast, lunch, snack and dinner. Following it on paper meant three things:

- working out what to cook each evening and in which order,
- shopping for a week of grams by hand,
- doing macro math in my head whenever an ingredient was missing.

This app does all of that, offline, with no account.

## What it does

| | |
|---|---|
| **Today** | A Sunday–Saturday strip with today highlighted. Each day shows tonight's cooking (dinner plus tomorrow's prep) and a tick-off list of the meals you ate, with a running total of calories eaten. |
| **Cook Mode** | Every recipe for the evening merged into one plan, grouped by equipment (oven, air fryer, stovetop), with step timers. It gives cook-then-weigh guidance ("cook 340 g raw → ~250 g cooked → pack 1 container") and a no-cook checklist for tomorrow's breakfast and snack. |
| **Shopping** | One weekly list covering every gram the plan needs, grouped by store aisle, minus what's already in the fridge. When you're done, one tap puts the ticked items into the fridge. |
| **Fridge** | Quick-add from the ingredients your plan uses, already filled in with the week's amounts. Raw meat or fish is flagged after 2 days; frozen food lasts ~3 months. |
| **Smart substitutions** | When an ingredient is missing, the app suggests replacements and solves for the grams that keep the meal on target. The trainer's approved alternatives come first, and foods you dislike are never suggested. |
| **Plan editor** | Edit any meal and see the day total change live against the trainer's original. You get a warning only if calories or protein drift more than ±5%. Each variant has its own "days per week", with change history and restore. |
| **Switch a day** | Feel like a different day's food? Switch any day to another variant: the evening-before prep follows, and "Cook it now" merges all of that day's meals into one quick Cook Mode. |
| **Reminders** | Only three kinds of local notification: the evening cook, the morning supplement stack, and omega-3 + DHA right after a carb-heavy lunch (naming that day's lunch). |

## Architecture

```
┌──────────────────────────────┐      ┌──────────────────────────────────────┐
│  MealPrep (iOS app)          │      │  MealPrepCore (Swift package)        │
│  SwiftUI views               │ ───▶ │  pure, deterministic, no UI/IO       │
│  SwiftData persistence       │      │  • VariantRotationPlanner            │
│  UNUserNotificationCenter    │      │  • CookScheduler / CookPlanBuilder   │
│  AppModel (@Observable)      │      │  • SubstitutionEngine (solver)       │
└──────────────────────────────┘      │  • GroceryListBuilder, FridgeExpiry  │
                                      │  • NotificationPlanBuilder           │
                                      │  + bundled JSON: 146 ingredients,    │
                                      │    the 4 trainer variants            │
                                      └──────────────────────────────────────┘
```

- **All the logic lives in a separate Swift package** (`MealPrepCore`) with no UI or persistence code, covered by **110 unit tests** (Swift Testing). The app only shows what the package computes, so every number on screen is tested.
- **The data is stored on the phone.** The trainer's plan ships as JSON. On first launch it's copied into SwiftData, where it becomes editable. It upgrades automatically to new bundled versions, but only if you haven't edited it yourself.
- **The UI recalculates as you edit.** `AppModel` rebuilds the calculation objects from SwiftData after every change, so the totals and warnings update on every screen straight away.

## Engineering highlights

### Substitution solver
When an ingredient is missing, the rest of the meal stays fixed and the app solves for the substitute's grams with weighted least squares:

```
N = T − R                         (what the substitute must supply)
a = macros per gram of the substitute
minimise Σ wᵢ(aᵢ·g − Nᵢ)²   ⇒   g* = Σ wᵢaᵢNᵢ / Σ wᵢaᵢ²     (clamped ≥ 0)
```

The weights are `wᵢ = priorityᵢ / targetᵢ²`, so the fit doesn't depend on the size of the numbers, and protein counts double. Candidates within ±5% on calories and protein are ranked first.

### Weighted variant rotation
Each variant has a weekly frequency (V4 ×3, V2 ×2, V1 ×1, V3 ×1). A smooth weighted round-robin spreads repeats as evenly as possible, giving `V4 V2 V1 V4 V3 V2 V4` with no variant on two days in a row.

### Cook-time model
Cooking steps are tagged active (needs your hands) or passive (oven, simmering). The wall-clock time is:

```
totalMinutes = max( Σ active minutes,  longest passive step )
```

Hands-on steps happen one after another, while the oven and the air fryer run alongside them.

### Built from daily use
The schedule has been redesigned several times from real feedback:

- rolling 2-day batches → a weekend freezer session → a short session every evening,
- stricter food rules (no rice, seasonal fruit, no egg whites on their own),
- larger tap targets for one-handed use in the kitchen.

## Run it

Requirements: Xcode 16+, iOS 17+.

```bash
git clone https://github.com/oanasasa/meal-prep-app.git
cd meal-prep-app
open MealPrep.xcodeproj        # pick an iPhone simulator, ⌘R
```

Run the logic tests without opening Xcode:

```bash
cd MealPrepCore
swift test                     # 110 tests
swift run mealprep-demo        # prints a ranked substitution example
```

> If `xcode-select` points at the Command Line Tools rather than Xcode, either run `make test` in `MealPrepCore`, or prefix the commands with `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`.

## Project layout

```
MealPrep/                  SwiftUI app: views, SwiftData entities, notification schedulers
MealPrepCore/
  Sources/MealPrepCore/    planning, cooking, substitution, shopping, fridge logic
  Sources/MealPrepCore/Resources/   ingredients.json · variants.json · recipes.json
  Sources/MealPrepDemo/    command-line demo of the substitution solver
  Tests/MealPrepCoreTests/ 110 Swift Testing tests
docs/screenshots/
```

## Roadmap

- Link a dinner cooked in a bigger batch to the next day's lunch
- Home-screen widget for tonight's cooking
- Export the shopping list to Reminders

---

Built by **Oana Sasaran**. Questions and feedback are welcome via [issues](https://github.com/oanasasa/meal-prep-app/issues).
