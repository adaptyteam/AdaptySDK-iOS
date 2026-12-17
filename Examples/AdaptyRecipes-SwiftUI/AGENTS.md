# Demo app: guide for AI agents

This app shows how an Adapty flow and an app talk to each other while the flow is open. The user wants to see **their own product** in it: their onboarding quiz, their cards, their name.

Work only in this folder. Do not change the SDK in the parent folders.

## What the demo must show

The point of the demo is the conversation between the flow and the app. Whatever the product is, the flow you build must show these five things, in this order:

1. **A quiz without code.** The user picks a goal. Each answer is one of the app's goals.
2. **A native view inside the flow.** The time question uses the app's native wheel, the custom element `minutes_picker`. A text on the same screen shows the chosen minutes and changes while the user turns the wheel.
3. **The flow asks, the app answers.** The flow sends the answers to the app and waits on a loading screen. The app counts the matching cards and answers at once, and the flow moves on by itself.
4. **The answer on screen.** The result screen shows the number the app sent.
5. **The answers change the product.** The app's main screen is built from the answers. When the flow has a paywall, its headline depends on the goal.

The texts, the colors and the layout are yours: write them for the user's product. Keep the names in [the contract](#the-contract) exactly.

### Rough storyboard

Rows 1 to 4 are always needed. The paywall and the offer are needed when the user asks for them, or for a stage demo.

| # | Screen | Must have | Example from the recipe demo |
|---|---|---|---|
| 1 | Goal | A question, three answers (the goals), Close | "What is your goal in the kitchen?": Cook fast, Eat healthier, Feed the family |
| 2 | Time | The native wheel, a text with the minutes, Back, Close, a button that sends the answers | "How much time do you have to cook?", "Recipes up to 25 min", "Find my recipes" |
| 3 | Loading | Waits for the app's answer | "Looking through the recipes…" |
| 4 | Result | The number from the app, the time while `minutes_applied` is true, a button to go on | "5 recipes, up to 25 min", "Continue" |
| 5 | Paywall | A headline for the goal, a yearly and a monthly plan, Subscribe, the renewal line, Close, Restore, Terms of Use, Privacy Policy | "Eat well without planning" |
| – | Offer, a second flow | A discount, one plan, a purchase button, the renewal line, Close, Restore, Terms of Use, Privacy Policy | "50% off yearly Premium" |

**A stage demo.** When the user asks to set up the demo for the stage, or "as it is", keep the recipe content unchanged and build everything: the quiz, the paywall with the products, and the offer. Write the flow copy for the recipe app, as in the Example column, in `en` and `zh-Hans`.

## What to change

| File | What is there |
|---|---|
| `AdaptyRecipes-SwiftUI/Config/AppConfig.swift` | Public SDK key, placement IDs, access level, China cluster |
| `AdaptyRecipes-SwiftUI/Config/DemoContent.swift` | App name, emoji, colors, labels, quiz goals, cards |
| `AdaptyRecipes-SwiftUI/Supporting Files/Assets.xcassets/AccentColor.colorset` | The launch screen color: set it to the same color as `accentColor` |
| `DemoProducts.storekit` | Test products and prices: change it only when the user has real App Store products (see [below](#products-and-test-purchases)) |

You do not need to change other files, except one line in `AdaptyRecipes-SwiftUI/Flow/AdaptyClient.swift` for an account in the EU region (see [Build and test](#build-and-test)). New Swift files in `AdaptyRecipes-SwiftUI/` join the project automatically.

Use only the **public** SDK key (`public_live_...`). Never put a secret key into the app. Do not run `adapty apps get` or `adapty apps update`: they print the secret key. `adapty apps list --page-size 100 --json` gives the public key as `sdk_key`.

If the user asks you to commit, leave `AppConfig.swift` out, or commit it with the key empty.

The unit tests in `AdaptyRecipes-SwiftUITests/` check the rules for `DemoContent` below. Run them after you edit it (see [Build and test](#build-and-test)).

## Steps

0. Prepare the tools. The user usually did this before the workshop. Check with `adapty auth whoami`. If `adapty auth status` shows `Region: eu`, the account is in the EU region: see [Build and test](#build-and-test). No Region line means the US region. Also check that you have the `flow-generator` skill. It must be the current version: its `references/flowkit.py` has `def on_app_value`, and its `references/flow-schema.md` has trap 25 "A value only the app knows is an app-set variable". Check the copy the skill loads from: the base directory shown when the skill loads (Claude Code: the `installPath` of `adapty-skills@adapty` in `~/.claude/plugins/installed_plugins.json`, then `skills/flow-generator/`), not another copy on disk. An older skill cannot build this demo: update it (below). If `adapty` is not found, ask the user, then run the full setup below. If the login is missing, run `adapty auth login` (for the EU region, see below). If the skill is missing, run the skills install below. If the login and the skill are both there, go straight to finding the user's app.
   - `npm install -g adapty`, then `adapty auth login` (it opens a browser; for an Adapty account in the EU region, `ADAPTY_REGION=eu adapty auth login` or `adapty auth login --region eu`: the user opens the login link in a browser signed in through https://app.adapty.io/eu-login; also see [Build and test](#build-and-test)), then `adapty skills install --agent <claude-code|codex>` with your own name: without `--agent` the command asks a question you cannot answer when several agents are installed. Gemini CLI: `adapty skills install` fails, so run `gemini skills install https://github.com/adaptyteam/adapty-skills --path plugin/skills --consent` instead. The skills come from GitHub. If the install fails in mainland China, GitHub is likely blocked: ask the user to turn on their proxy (TUN mode, or `export https_proxy=…` in this shell), then run it again. After the skills install, the new skills load only in a new session: ask the user to restart you and send their request again. The skill to use is `flow-generator`.
   - To update an old skill, run the commands for your agent, then ask the user to restart you and send their request again: the new version loads only in a new session. For Claude Code and Codex, `adapty skills install` does not update skills that are already there.
     - Claude Code: `claude plugin marketplace update adapty`, then `claude plugin update adapty-skills@adapty`
     - Codex: `codex plugin marketplace upgrade adapty`, then `codex plugin add adapty-skills@adapty`
     - Gemini CLI: run `gemini skills install https://github.com/adaptyteam/adapty-skills --path plugin/skills --consent` again: it replaces the old skills
   - Find the user's Adapty app: `adapty apps list --page-size 100 --json`. If there are several apps, ask which one to use, and suggest a separate app for the demo: the demo adds products whose store IDs cannot be changed later. If they have none, ask, then `adapty apps create --title "<name>" --platform ios --apple-bundle-id com.adapty.adaptydemoapp > /dev/null`. Any bundle ID works for a run in the simulator: if the user gives their own, use it. To run on a device, see [Build and test](#build-and-test). `apps create` prints the whole app record, which can include the secret key: `> /dev/null` hides it, and errors still show. Then run `adapty apps list --page-size 100 --json` again and take the app ID and the public key (`sdk_key`) only from there.
1. Ask the user, in one message:
   - What is the product, and what do its users want to achieve? Skip this if they already told you.
   - Do they want a paywall after the quiz, and a discount offer (a second flow)? Both need test products (see [below](#products-and-test-purchases)).
   - If they want either: the links to their Terms of Use and Privacy Policy. If they have none, use the links of the stage demo (see [Screens](#screens)) and tell them.

   If they want the demo as it is, skip these questions and step 2: a stage demo has the paywall and the offer, with the links of the stage demo.
2. Edit `DemoContent.swift`: the name, the emoji, the colors, the labels, 3 goals, 12 to 24 cards. Write every text in English and Simplified Chinese. Use emoji instead of images. The rules:
   - Every goal has at least one free card of 10 minutes or less. The shortest time the user can pick is 10 minutes.
   - Every card takes at least 1 minute.
   - Exactly 3 goals and 12 to 24 cards.
   - Card and goal IDs are unique. Every card's `goalId` is the `id` of a goal.
   - No text is empty in either language.
   - White text sits on `accentColor`, and black text on `offerColor`. Each pair needs a contrast of at least 4.5:1.
   - Mark two cards per goal `isPremium: true`: with an offer flow, these cards are locked and open the offer. Keep the short free card of each goal from the first rule free.
   - The launch screen shows `AdaptyRecipes-SwiftUI/Supporting Files/Assets.xcassets/AccentColor.colorset/Contents.json`. Put the same color there as in `accentColor`: change only `red`, `green` and `blue`, written as hex strings like `"0x0E"`.
3. Build the flow with `flow-generator`, following [What the demo must show](#what-the-demo-must-show) and the contract below. Write the texts in two locales, `en` and `zh-Hans`. Write all the copy for the user's product: the goal question, the time question, the result (for a stage demo, for the recipe app). Add the paywall and the offer when the user asks for them, or for a stage demo: first create the products (see [below](#products-and-test-purchases)), then build those screens. If the user asks for a paywall or an offer after step 1, first ask for their Terms of Use and Privacy Policy links, as in step 1, and whether they want the other one too (the offer or the paywall). Then create the products, change the published flow (or build the offer flow), and publish it after the user agrees (step 4). Then create or update the placements (step 5), download the fallback file again (step 6), and with an offer set `offerPlacementId` (step 7).
   The app already has the `minutes_picker` element and handles `quiz_completed`. If `flow-generator` offers to write a custom element view or action handlers, or to hand the app code to another skill, decline: the app side is done.
   Some steps of `flow-generator` do not apply here:
   - The storyboard in this guide is the design. Do not run the `paywall-teardown` or `onboarding-teardown` skills, and do not ask for a reference screenshot.
   - `verify-config.py` warns that the 10, 15 and 30 buttons sit inside the fallback of the custom element `minutes_picker`, and that the Terms of Use and Privacy Policy URLs are untranslated in `zh-Hans`. Both are expected: leave them.
   - The skill's "Resolve the CLI" block installs or updates the global Adapty CLI with `npm i -g`. Do not change the user's global install without asking: run the skill's commands with `ADAPTY="npx --yes adapty@latest"`, and the block skips the install. In zsh, the macOS default, run `setopt shwordsplit` first in the same shell: without it, `$ADAPTY` fails with "command not found". In mainland China, if `npx` is slow, add `export npm_config_registry=https://registry.npmmirror.com` before the command.
   - Do not send the skill's feedback note (`adapty feedback`) without asking the user.
4. Show the preview to the user. Publish only after they agree: `adapty flows publish --app <APP_ID> <FLOW_ID> --yes`. Then repeat `adapty flows get <FLOW_ID> --app <APP_ID> --json` until `status` is `published`. If it is `publication_failed`, `adapty flows config get <FLOW_ID> --app <APP_ID> --json` shows why.
5. Create a placement for the flow. A placement ID cannot be renamed, so confirm `intro` with the user first. `segment_ids: []` means all users:

   ```bash
   adapty placements create --app <APP_ID> --developer-id intro --title "Intro" \
     --audiences '[{"content_type":"flow","flow_id":"<FLOW_ID>","segment_ids":[],"priority":0}]'
   ```

   For the offer flow, publish it the same way, confirm `home_offer` with the user too, and create the placement `home_offer` with its flow ID.

   If the placement exists, find its UUID with `adapty placements list --app <APP_ID> --page-size 100 --json` and run `adapty placements update <PLACEMENT_UUID>` with the same flags. `--audiences` replaces all the entries of the placement, and replacing an A/B test entry stops that test: ask the user first. A draft flow cannot be added to a placement.
6. Download the fallback file. When the Adapty servers do not answer and nothing is cached yet, for example on a bad network, the SDK shows the flows from this file. The app loads it at launch if it exists:

   ```bash
   adapty fallbacks get --app <APP_ID> --platform ios --sdk-version 4.8.0 \
     --output "AdaptyRecipes-SwiftUI/Supporting Files/fallback.json"
   ```

   The file holds every placement of the app as it is now, so download it again after each publish. `--sdk-version` is the version of this SDK, in `../../Sources/Versions.swift`: the SDK rejects a file made for another version. Git ignores the file: do not commit it.
7. Put the public key and the placement IDs into `AppConfig.swift`. `adapty apps list --page-size 100 --json` shows the public key as `sdk_key`. Without an offer flow, set `offerPlacementId` to `""`. Ask the user whether the app will run in mainland China (a workshop in China counts); if yes, set `useChinaCluster` to `true`. Build with `xcodebuild` (see [Build and test](#build-and-test)), then ask the user to press Run in Xcode: only a run from Xcode gets the test prices and purchases.
   For a stage demo, also ask the user to mark the simulator as a test device, so a newly published flow shows at the next load, without the cache: App settings > General > Test devices, ID type Adapty profile ID, with the ID from Profile in the app or from the Xcode console line `Adapty profile ID: …`. A reinstall of the app changes the ID.
8. Check the result with the list at the end of this guide.

## The contract

Names are case-sensitive. A value with another name or type is ignored without an error.

```
Flow --- quiz_completed { goal, minutes } ----------------------------> App
Flow <-- set_variables { match_count, plan_ready, minutes_applied, is_premium }
Flow --- close -------------------------------------------------------> App
```

The app answers `quiz_completed` at once, before the flow opens the next screen.

### Variables in the flow

All of them are **Set by the app**.

| Variable | Type | Initial value | What the app puts in it |
|---|---|---|---|
| `minutes` | Number | `15` | The value of the native picker |
| `match_count` | Number | `0` | How many cards fit the answers |
| `plan_ready` | Boolean | `false` | `true` when the answer is sent |
| `minutes_applied` | Boolean | `true` | `false` if no card fit the time: the count then ignores it |
| `is_premium` | Boolean | `false` | `true` if the user has the access level of `accessLevelId` |

### Screens

1. **Goal.** A **Close** button in the top corner: on the first launch it skips the quiz, on a retake it leaves it. One question with three answers. Use a single choice group `goal`: the custom ID of each answer is the `id` of a goal from `DemoContent.goals`. The IDs must match. Tapping an answer selects it and opens the Time screen: there is no Continue button.
2. **Time.** Sets `minutes` with the native picker (below). A text on the screen shows `minutes`. Add a back button and the same **Close** button.
   The button that leaves this screen runs two actions in this order:
   1. Custom action `quiz_completed` with two arguments: `goal` = the selected option of the group `goal`, `minutes` = the variable `minutes`
   2. Navigate to the loading screen

   This app uses SDK 4.8, so the button needs no SDK-version branch (`sdk_version_at_least('4.4')` / `sdk_version_below('4.4')`) that `flow-generator` adds to a path that waits for the app's answer: run the two actions directly.
3. **Loading.** Usually the answer is already there when this screen appears.
   - **On Screen Appear**, a condition: if `plan_ready` is `true`, go to the result screen after 1 second (1000 ms), so the user sees the screen. Use whole seconds: on iOS a delay rounds up to the next whole second, so 1.2 seconds becomes 2. Give the navigation a transition animation: without one, the delay is ignored. Otherwise go to the result screen after 5 seconds: this is the safety exit.
   - An **On app value** trigger on `plan_ready`: if `true`, go to the result screen after the same 1 second. It catches an answer that comes late.
4. **Result.** Shows `match_count`, for example "5 recipes, up to 15 min". Hide the number while it is `0`. Show the time only while `minutes_applied` is `true`. Use the singular when the count is 1.
   The button on this screen runs a condition: if `is_premium` is `true`, **Close**. Otherwise go to the paywall.
5. **Paywall.** Optional. The title depends on `goal`; the benefits can too. Every benefit must be true for what the app shows, for example access to all premium cards. No promises like new content every week. It needs products, see [below](#products-and-test-purchases). Without them, skip this screen and close the flow from the result: a purchase button without a product blocks publishing.
   Under the purchase button, add a short renewal line in both languages: in `en` "Renews automatically until you cancel. Cancel anytime in the App Store settings.", in `zh-Hans` "到期自动续订，可随时在 App Store 设置中取消。". App Store review requires it for subscriptions. Do not repeat it as a benefit. Under it, add **Restore** and links to the user's own Terms of Use and Privacy Policy, each with a tap area of at least 44 points. For a stage demo of the recipe app, use `https://www.apple.com/legal/internet-services/itunes/dev/stdeula/` for Terms of Use and `https://adapty.io/privacy/` for Privacy Policy.
6. The last button, and the close button of the paywall, must run the **Close** action. Without it, the user cannot leave the flow.

### Native time picker

The Time screen must use it: it is the native view of [What the demo must show](#what-the-demo-must-show). Add a custom element to the Time screen:

- Type `minutes_picker`, a fixed height of about 200. The app finds the element by its type; the ID can be anything.
- In its Variables section, add the row `minutes` = `minutes` in **both directions**. The app reads the value to show the wheel where the user left it, and sends a new value on every move.
- Inside the element, put three buttons that set `minutes` to 10, 15 and 30: people see them when the app has no native view, for example in the builder's preview.
- Do not navigate on an On app value trigger for `minutes`: the picker sends a value on every move.

The picker offers 10 to 60 minutes in steps of 5. The text of the screen can show `minutes`, and it changes while the user turns the wheel.

### Offer, optional

A second flow in the placement `home_offer`: one screen with a discount, a purchase button, the renewal line of the paywall under it, a close button, Restore and links to the user's Terms of Use and Privacy Policy (for a stage demo, the links of the paywall). Create the products first (at least `demo.premium.yearly.offer`, see [below](#products-and-test-purchases)): a purchase button without a product blocks publishing. `demo.premium.yearly.offer` is its own yearly product at $19.99, and it renews at the same price. Write the price as "/ year" or "per year", never "for the first year". The purchase button must read as a paid purchase in both languages: for example, avoid 领取 in Chinese, which means claiming something for free. The stage demo's button is "Get the offer" / "立即 5折订阅". The app opens it from the banner and from locked cards. At each launch, once the quiz has loaded (if it shows), the app preloads the offer. If that fails, it tries again after the next quiz, offer open or restore, until one preload works. Then it reads the offer from the cache first, so it opens quickly; a newly published offer shows up after the next launch. A test device skips the cache and asks the server first. Without it, set `offerPlacementId` to `""`: premium cards then stay open, and the banner is hidden.

## Products and test purchases

The project has a StoreKit configuration file, `DemoProducts.storekit`. When the app runs **from Xcode**, the file gives it prices and a test purchase sheet. App Store Connect is not necessary, nobody is charged, and the purchase does not appear in the Adapty Dashboard.

For a paywall, create these products in the user's Adapty app. The App Store product IDs must match the file:

| Title | Period | App Store product ID | Price in the file |
|---|---|---|---|
| Premium yearly | annual | `demo.premium.yearly` | $39.99 |
| Premium monthly | monthly | `demo.premium.monthly` | $4.99 |
| Premium yearly, 50% off | annual | `demo.premium.yearly.offer` | $19.99 |

Use the access level `premium`: in `adapty access-levels list --app <APP_ID> --json --page-size 100`, take its `id` (a UUID), not `sdk_id`. `AppConfig.accessLevelId` is different: it keeps the `sdk_id`, `premium`. Show the products to the user and ask before you create them: the store IDs cannot be changed later.

First run `adapty products list --app <APP_ID> --page-size 100 --json`. If a product with the same App Store product ID is already there (a rehearsal may have created it), use it and do not create it again.

```bash
adapty products create --app <APP_ID> --access-level-id <PREMIUM_ID> --title "Premium yearly" \
  --period annual --price-usd 39.99 --ios-product-id demo.premium.yearly --json
```

Keep the `id` that the command returns, a UUID (`adapty products list --app <APP_ID> --page-size 100 --json` shows it too). The paywall and the offer screens use this id, not the store ID `demo.premium.*`.

If the user has real App Store products, use their IDs in Adapty and in the file.

To start again without a subscription, open Xcode > Debug > StoreKit > Manage Transactions and delete the purchase.

## Build and test

```bash
xcodebuild -project AdaptyRecipes-SwiftUI.xcodeproj -scheme AdaptyRecipes-SwiftUI \
  -destination 'generic/platform=iOS Simulator' build
```

```bash
xcodebuild test -project AdaptyRecipes-SwiftUI.xcodeproj -scheme AdaptyRecipes-SwiftUI \
  -destination 'platform=iOS Simulator,name=<SIMULATOR NAME>'
```

Xcode 26 or later, iOS 16 or later. To run on a device, the user selects their own team in Xcode and changes the bundle ID: `com.adapty.adaptydemoapp` is taken. Then the Adapty app needs the same bundle ID: the user changes it in the Adapty Dashboard, in the app settings.

Set `useChinaCluster` to `true` in `AppConfig.swift` when the app will run in mainland China, for example at a workshop in China. It sends the SDK requests to Adapty's servers for mainland China. The Adapty account and the dashboard are the same, and the CLI works the same either way.

The demo is set up for Adapty's default (US) servers. For an Adapty account in the EU region, follow https://adapty.io/docs/eu-cluster: sign in to the CLI with `ADAPTY_REGION=eu adapty auth login` (the user opens the login link in a browser signed in through https://app.adapty.io/eu-login), and in `AdaptyRecipes-SwiftUI/Flow/AdaptyClient.swift` replace the line `.with(serverCluster: settings.useChinaCluster ? .cn : .default)` with:

```swift
.with(serverCluster: .eu)
```

Ask the user before you change this file. With this line, `useChinaCluster` has no effect. For a workshop in mainland China, a US-region account is the tested path.

## Check the result

- The launch screen has the same color as the app
- The quiz opens on the first launch
- Two different goals give two different main screens
- Profile > Data exchange shows `quiz_completed` with both arguments, then `set_variables` with four values
- The flow leaves the loading screen in about a second, well before the 5 second safety exit
- On the Time screen, go back and forward: the picker keeps the value
- Profile > Data exchange shows "Fallback file loaded" and, with an offer, "Offer preloaded"

## If something is wrong

| What the user sees | Why |
|---|---|
| "The flow did not load" | The device is offline, the flow is not published or not in the placement, the placement ID differs, or the key is from another Adapty app. In mainland China, `useChinaCluster` must be `true`. The screen lists these checks |
| The main screen ignores the quiz | Open Profile > Data exchange. No `quiz_completed`: the custom action is missing or has another name. A red line: the `goal` value is not in `DemoContent.goals` |
| The loading screen always takes 5 seconds | `plan_ready` is not "Set by the app", has another type, or the condition is on another screen |
| The old version of the flow | Publishing can take a minute or two. Then tap "Retake the quiz" ("Take the quiz" before the first answers): it loads the flow again. On an ordinary device the offer is read from the cache: close and reopen the app to get a new one. Adapty caches flows for ordinary devices: mark the simulator as a test device (step 7) |
| A red "fallback" line in Data exchange | The file was made for another SDK version, or it is not valid JSON. Download it again with `--sdk-version` from `../../Sources/Versions.swift` |
| No "Fallback file loaded" in Data exchange | The file is not at `AdaptyRecipes-SwiftUI/Supporting Files/fallback.json`, or the app was not built again after you added it |
| The paywall has no prices | The app does not run from Xcode, or the product IDs in Adapty differ from `DemoProducts.storekit` |
| The time picker does not appear | The type is not `minutes_picker`. The preview in the Adapty app and in the builder always shows the fallback |
| The picker jumps back to 15 | The `minutes` row of the element works in one direction only. It needs both |
