# Demo app: guide for AI agents

This app shows how an Adapty flow and an app talk to each other while the flow is open. The user wants to see **their own product** in it: their onboarding quiz, their cards, their name.

Work only in this folder. Do not change the SDK in the parent folders.

## What to change

| File | What is there |
|---|---|
| `AdaptyRecipes-SwiftUI/Config/AppConfig.swift` | Public SDK key, placement IDs, China cluster |
| `AdaptyRecipes-SwiftUI/Config/DemoContent.swift` | App name, colors, quiz goals, cards |

You do not need to change other files. New Swift files in `AdaptyRecipes-SwiftUI/` join the project automatically.

Use only the **public** SDK key (`public_live_...`). Never put a secret key into the app. Do not commit the key.

## Steps

1. Ask the user one question: what is the product, and what do its users want to achieve? Skip it if they already told you.
2. Edit `DemoContent.swift`: 3 goals, 12 to 24 cards, the name, the colors. Keep at least one card of 10 minutes or less for each goal. Use emoji instead of images.
3. Build the flow with the Adapty skills and the Adapty CLI, with the contract below. Install or update them first: `npx adapty@latest skills install`, then `adapty auth login`. The skill to use is `flow-generator`.
4. Show the preview to the user. Publish only after they agree. Wait until the status is `published`.
5. Create a **flow** placement `intro` and add the flow to it. A placement ID cannot be renamed, so confirm it with the user.
6. Put the key and the placement ID into `AppConfig.swift`. `adapty apps list --json` shows the public key as `sdk_key`. Build and run.
7. Check the result with the list at the end of this guide.

## The contract

Names are case-sensitive. A value with another name or type is ignored without an error.

```
Flow --- quiz_completed { goal, minutes } ---> App
Flow <-- match_count, plan_ready ------------- App
Flow --- close ------------------------------> App
```

### Variables in the flow

| Variable | Type | Initial value | Set by the app |
|---|---|---|---|
| `minutes` | Number | `15` | Yes, if you use the native picker |
| `match_count` | Number | `0` | Yes |
| `plan_ready` | Boolean | `false` | Yes |

### Screens

1. **Goal.** One question with three answers. Use a single choice group `goal`: the custom ID of each answer is the `id` of a goal from `DemoContent.goals`. The IDs must match.
2. **Time.** Sets `minutes`. Use the native picker (below) or three buttons.
   The button that leaves this screen runs two actions in this order:
   1. Custom action `quiz_completed` with two arguments: `goal` = the selected option of the group `goal`, `minutes` = the variable `minutes`
   2. Navigate to the loading screen
3. **Loading.** The app answers about 1.5 seconds after `quiz_completed`.
   - An **On app value** trigger on `plan_ready`: if `true`, go to the result screen
   - A safety exit: **On Screen Appear**, go to the result screen after 5 seconds
4. **Result.** Shows `match_count`, for example "We found {match_count} recipes". Hide the number while it is `0`.
5. **Paywall.** Optional. The title and the benefits depend on `goal`. It needs products, see [below](#products-and-test-purchases). Without them, skip this screen: a purchase button without a product blocks publishing.
6. The last button, and the close button of the paywall, must run the **Close** action. Without it, the user cannot leave the flow.

### Native time picker, optional

Add a custom element to the Time screen:

- Type `minutes_picker`, ID `cooking_time`, a fixed height of about 200
- In its Data section, link `minutes = minutes` (the flow variable on the left). The variable needs **Set by the app**
- Inside the element, put three buttons that set `minutes`: people see them when the app has no native view
- Do not navigate on an On app value trigger for `minutes`: the picker sends a value on every move

The picker offers 10 to 60 minutes. The text of the screen can show `minutes`, and it changes while the user turns the wheel.

### Offer, optional

A second flow in the placement `home_offer`: one screen with a discount and a purchase button. The app opens it from the banner and from locked cards. Without it, set `offerPlacementId` to `""`.

## Products and test purchases

The project has a StoreKit configuration file, `DemoProducts.storekit`. When the app runs **from Xcode**, the file gives it prices and a test purchase sheet. App Store Connect is not necessary, nobody is charged, and the purchase does not appear in the Adapty Dashboard.

For a paywall, create these products in the user's Adapty app. The App Store product IDs must match the file:

| Title | Period | App Store product ID | Price in the file |
|---|---|---|---|
| Premium yearly | annual | `demo.premium.yearly` | $39.99 |
| Premium monthly | monthly | `demo.premium.monthly` | $4.99 |
| Premium yearly, 50% off | annual | `demo.premium.yearly.offer` | $19.99 |

Use the access level `premium`. Show the products to the user and ask before you create them: the store IDs cannot be changed later.

```bash
adapty products create --app <APP_ID> --access-level-id <PREMIUM_ID> --title "Premium yearly" \
  --period annual --price-usd 39.99 --ios-product-id demo.premium.yearly
```

If the user has real App Store products, use their IDs in Adapty and in the file.

To start again without a subscription, open Xcode > Debug > StoreKit > Manage Transactions and delete the purchase.

## Build

```bash
xcodebuild -project AdaptyRecipes-SwiftUI.xcodeproj -scheme AdaptyRecipes-SwiftUI \
  -destination 'generic/platform=iOS Simulator' build
```

Xcode 26 or later, iOS 16 or later. To run on a device, the user selects their own team in Xcode.

## Check the result

- The quiz opens on the first launch
- Two different goals give two different main screens
- Profile > Data exchange shows `quiz_completed` with both arguments, then `set_variables`
- The flow leaves the loading screen before the 5 second safety exit

## If something is wrong

| What the user sees | Why |
|---|---|
| "The flow did not load" | The flow is not published, the placement ID differs, or the key is from another Adapty app |
| The main screen ignores the quiz | Open Profile > Data exchange. No `quiz_completed`: the custom action is missing or has another name. A red line: the `goal` value is not in `DemoContent.goals` |
| The loading screen always takes 5 seconds | `plan_ready` is not "Set by the app", has another type, or the trigger is on another screen |
| The old version of the flow | Publishing can take several minutes. Then tap "Retake the quiz": it loads the flow again |
| The paywall has no prices | The app does not run from Xcode, or the product IDs in Adapty differ from `DemoProducts.storekit` |
| The time picker does not appear | The type is not `minutes_picker`. The preview in the Adapty app and in the builder always shows the fallback |
