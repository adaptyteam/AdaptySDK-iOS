# Demo app: guide for AI agents

This app shows how an Adapty flow and an app talk to each other while the flow is open. The user wants to see **their own product** in it: their onboarding quiz, their cards, their name.

Work only in this folder. Do not change the SDK in the parent folders.

Answer the user in the language they write in. Keep commands, file names and contract names as they are.

## What the demo must show

Whatever the product is, the flow you build must show these five things, in this order:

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
| 2 | Time | The native wheel, a text with the minutes, Back, Close, a button that sends the answers | "How much time do you have to cook?", "Recipes up to 25 min", "Find my recipes" / "帮我找食谱" |
| 3 | Loading | Waits for the app's answer | "Looking through the recipes…" |
| 4 | Result | The number from the app, the time while `minutes_applied` is true, a button to go on | "5 recipes, up to 25 min", "Continue" / "继续" |
| 5 | Paywall | A headline for the goal, a yearly and a monthly plan, Subscribe, the renewal line, Close, Restore, Terms of Use, Privacy Policy | "Eat well without planning", "Subscribe" / "立即订阅" |
| – | Offer, a second flow | A discount, one plan, a purchase button, the renewal line, Close, Restore, Terms of Use, Privacy Policy | "50% off yearly Premium" |

**A stage demo.** When the user asks to set up the demo for the stage, or "as it is", keep the recipe content unchanged and build everything: the quiz, the paywall with the products, and the offer. Write the flow copy for the recipe app, as in the Example column, in `en` and `zh-Hans`.

## What to change

| File | What is there |
|---|---|
| `AdaptyRecipes-SwiftUI/Config/AppConfig.swift` | Public SDK key, placement IDs, access level, China cluster |
| `AdaptyRecipes-SwiftUI/Config/DemoContent.swift` | App name, emoji, colors, labels, quiz goals, cards |
| `AdaptyRecipes-SwiftUI/Supporting Files/Assets.xcassets/AccentColor.colorset` | The launch screen color: set it to the same color as `accentColor` |
| `DemoProducts.storekit` | Test products and prices: change it only when the user has real App Store products (see [below](#products-and-test-purchases)) |

You do not need to change other files, except one line in `Flow/AdaptyClient.swift` for an account in the EU region (see [Build and test](#build-and-test)). New Swift files in `AdaptyRecipes-SwiftUI/` join the project automatically.

Use only the **public** SDK key (`public_live_...`). Never put a secret key into the app. Do not run `adapty apps get` or `adapty apps update`: they print the secret key. `adapty apps list` gives the public key as `sdk_key`: read it only in step 7.

If the user asks you to commit, leave `AppConfig.swift` out, or commit it with the key empty.

The unit tests in `AdaptyRecipes-SwiftUITests/` check the rules for `DemoContent` below. Run them after you edit it (see [Build and test](#build-and-test)).

## Steps

0. Prepare the tools, in this order. First, check that you have the current `flow-generator` skill: its `references/flowkit.py` has `def on_app_value`, and its `references/flow-schema.md` has trap 25 "A value only the app knows is an app-set variable". Check the copy in the base directory shown when the skill loads, not another copy on disk. An older skill cannot build this demo: update it (below), and stop after the restart request. Second, check the login with `adapty auth whoami`. If `adapty auth status` shows `Region: eu`, the account is in the EU region: see [Build and test](#build-and-test). No Region line means the US region. Third, find the user's app (below). Run only the missing parts of the setup below. If `adapty` is not found, ask the user first. The commands in this guide start with `adapty`: if the CLI runs through `npx`, run each one as `npx --yes adapty@latest …`, and in zsh run `setopt shwordsplit` first if a variable holds the command (see step 3).
   Codex: the CLI, `npx` and `xcodebuild` need the network or write outside this folder. If one fails with a network or permission error, run it again with the user's approval: the login is not missing.
   - `npm install -g adapty` (in mainland China, if npm is slow, add `--registry=https://registry.npmmirror.com`), then `adapty auth login`. From your shell it prints a code and a link and waits for the user: run it in the background with output to a log file, and send the user the code and the link at once. For the EU region, use `ADAPTY_REGION=eu adapty auth login`, see [Build and test](#build-and-test). Then `adapty skills install --agent <claude-code|codex>` with your own name: without `--agent` it may ask a question you cannot answer. Gemini CLI: `adapty skills install` fails, so run `gemini skills install https://github.com/adaptyteam/adapty-skills --path plugin/skills --consent` instead. The new skills load only in a new session: ask the user to restart you and send their request again.
   - To update an old skill, run the commands for your agent, then ask the user to restart you, as above. If an update command asks for confirmation or fails with a permission or network error, ask the user to run the commands in their own terminal, then restart you. For Claude Code and Codex, `adapty skills install` does not update skills that are already there.
     - Claude Code: `claude plugin marketplace update adapty`, then `claude plugin update adapty-skills@adapty`
     - Codex: `codex plugin marketplace upgrade adapty`, then `codex plugin add adapty-skills@adapty`
     - Gemini CLI: run the `gemini skills install` command above again: it replaces the old skills
   - The skills come from GitHub. If an install or update fails in mainland China, GitHub is likely blocked: ask the user to turn on their proxy (TUN mode, or `export https_proxy=…` in this shell), then run it again.
   - Find the user's Adapty app: `adapty apps list --page-size 100 --json | jq -r '.data[] | "\(.id) \(.title)"'`. Do not print the whole list: it holds the public keys. Always ask which app to use, even if there is only one, and suggest a new app for the workshop: the demo adds products whose store IDs cannot be changed later, and an existing app may have real users. For a new app, run `adapty apps create --title "<name>" --platform ios --apple-bundle-id com.adapty.adaptydemoapp > /dev/null`. Any bundle ID works in the simulator: if the user gives their own, use it, and for a device see [Build and test](#build-and-test). `> /dev/null` hides the app record, which can include the secret key; errors still show. Then list the apps again and take the app ID.
     If the user picks an app they already have, read it first: `adapty products list`, `adapty access-levels list`, `adapty flows list` and `adapty placements list`, each with `--app <APP_ID> --page-size 100 --json`. If `intro` or `home_offer` exists, also run `adapty placements get <PLACEMENT_UUID> --app <APP_ID> --json`: the list does not show the flow or the audiences. Tell the user in one line what each of them shows now; step 5 asks what to do. Reuse the products whose App Store product ID is in `DemoProducts.storekit` (see [below](#products-and-test-purchases)), and the access level `premium`. Leave the old flows as they are and build new ones. When an old flow already follows this guide, you may start from a copy: `adapty flows duplicate <FLOW_ID> --app <APP_ID> --json`. Then rename the copy with `adapty flows update <COPY_ID> --app <APP_ID> --name "<NAME>"`, and replace every text, the goals' custom IDs and the goal values in the paywall headline condition. Never patch, archive or delete an old flow without the user's yes.
1. Ask the user, in one message:
   - Which Adapty app to use (step 0), if you have not asked yet.
   - What is the product, and what do its users want to achieve? Skip this if they already told you.
   - Do they want a paywall after the quiz, and a discount offer (a second flow)? Both need test products (see [below](#products-and-test-purchases)).
   - If they want either: the links to their Terms of Use and Privacy Policy. If they have none, use the links of the stage demo (see [Screens](#screens)) and tell them.

   If they want the demo as it is, ask only which app to use (if you have not asked yet), skip step 2, and use the links of the stage demo.
2. Edit `DemoContent.swift`: the name, the emoji, the colors, the labels, 3 goals, 12 to 24 cards. Write every text in English and Simplified Chinese. Use emoji instead of images. The rules:
   - Every goal has at least one free card of 10 minutes or less. The shortest time the user can pick is 10 minutes.
   - Every card takes at least 1 minute.
   - Exactly 3 goals and 12 to 24 cards.
   - Card and goal IDs are unique. Every card's `goalId` is the `id` of a goal.
   - No text is empty in either language.
   - White text sits on `accentColor`, and black text on `offerColor`. Each pair needs a contrast of at least 4.5:1.
   - Mark two cards per goal `isPremium: true`: with an offer flow, these cards are locked and open the offer. Keep the short free card of each goal from the first rule free.
   - The launch screen shows `AccentColor.colorset/Contents.json` (see [What to change](#what-to-change)). Put the same color there as in `accentColor`: change only `red`, `green` and `blue`, written as hex strings like `"0x0E"`.
3. Build the flow with `flow-generator`, following [What the demo must show](#what-the-demo-must-show) and the contract below. Write the texts in two locales, `en` and `zh-Hans`. For the paywall and the offer, first create the products (see [below](#products-and-test-purchases)), then build those screens. If the user asks for a paywall or an offer later, ask for the links as in step 1, and whether they want the other one too. Then create the products. If they asked for the paywall, change the quiz flow you built for this demo (the one the placement in `introPlacementId` shows now; never a flow from an earlier try) by fetching its config and patching it: do not rerun your first build script. If you did not build it in this session, name the flow to the user and get their yes before you patch it. If they asked for the offer, build it as a new flow. Then repeat steps 4 to 7: publish after the user agrees; an intro placement that already shows the quiz needs no update; with an offer, create the offer placement as in step 5 and put its ID into `offerPlacementId`; download the fallback file again. The key and the China answer stay as they are.
   The app already has the `minutes_picker` element and handles `quiz_completed`. If `flow-generator` offers to write a custom element view or action handlers, or to hand the app code to another skill, decline: the app side is done.
   Some steps of `flow-generator` do not apply here:
   - The storyboard in this guide is the design. Do not run the `paywall-teardown` or `onboarding-teardown` skills, and do not ask for a reference screenshot.
   - `verify-config.py` warns that the 10, 15 and 30 buttons sit inside the fallback of the custom element `minutes_picker`, and that the Terms of Use and Privacy Policy URLs are untranslated in `zh-Hans`. Both are expected: leave them. On the Goal screen it may also warn that nothing takes a tall phone's extra height; on a short quiz screen that is fine, leave it. It may also warn that emoji-only texts are untranslated in `zh-Hans`: they read the same in both languages, so leave them.
   - The skill's "Resolve the CLI" block installs or updates the global Adapty CLI with `npm i -g`. Do not change the user's global install without asking: run the skill's commands with `ADAPTY="npx --yes adapty@latest"`, and the block skips the install. In zsh, the macOS default, run `setopt shwordsplit 2>/dev/null;` first in the same shell: without it, `$ADAPTY` fails with "command not found". In mainland China, if `npx` is slow, add `export npm_config_registry=https://registry.npmmirror.com` before the command.
   - Do not send the skill's feedback note (`adapty feedback`), and do not ask about it during the workshop.
4. Show the preview to the user. Publish only after they agree (one yes covers saving a flow or copy you made in this session and publishing it): `adapty flows publish --app <APP_ID> <FLOW_ID> --yes`. Then repeat `adapty flows get <FLOW_ID> --app <APP_ID> --json` until `status` is `published`. If it is `publication_failed`, `adapty flows config get <FLOW_ID> --app <APP_ID> --json` shows why.
5. Create a placement for the flow. First check whether `intro` (and, with an offer, `home_offer`) is already taken in `adapty placements list --app <APP_ID> --page-size 100 --json`: if it is, see below. Otherwise confirm `intro` with the user: a placement ID cannot be renamed. `segment_ids: []` means all users:

   ```bash
   adapty placements create --app <APP_ID> --developer-id intro --title "Intro" \
     --audiences '[{"content_type":"flow","flow_id":"<FLOW_ID>","segment_ids":[],"priority":0}]'
   ```

   For the offer flow, publish it the same way, confirm `home_offer` with the user too, and create the placement `home_offer` with its flow ID.

   If the placement exists and already shows the flow you just published (the same flow ID), leave it: a publish updates it. If it shows anything else, even a demo flow from an earlier try, read it with `adapty placements get <PLACEMENT_UUID> --app <APP_ID> --json` (the UUID is in `adapty placements list`). Tell the user what it shows now and to which audiences, then offer two choices:
   - (a) New placement IDs, such as `demo_intro` and `demo_home_offer`: create them as above with these IDs, after checking in the same list that they are free, put them into `AppConfig.swift` in step 7, and leave the old placement untouched. This is the default: recommend it.
   - (b) Only with the user's yes, repoint it: `adapty placements update <PLACEMENT_UUID> --app <APP_ID> --developer-id <ID> --title "<TITLE>" --audiences '<entries as read>'`, with the ID and title as read. Change only the `flow_id` of the all-users entry (`segment_ids: []`). If that entry is not a flow, or there is none, use (a). `--audiences` replaces every entry, so pass the others back as read. Replacing an A/B test entry stops that test.

   A draft flow cannot be added to a placement.
6. Download the fallback file. When the Adapty servers do not answer and nothing is cached yet, the SDK shows the flows from this file. The app loads it at launch if it exists:

   ```bash
   adapty fallbacks get --app <APP_ID> --platform ios --sdk-version 4.8.0 \
     --output "AdaptyRecipes-SwiftUI/Supporting Files/fallback.json"
   ```

   The file holds every placement of the app as it is now, so download it again after each publish. `--sdk-version` is the version of this SDK, in `../../Sources/Versions.swift`: the SDK rejects a file made for another version. Git ignores the file: do not commit it.
7. Put the public key and the placement IDs into `AppConfig.swift`. Read the key only now: `adapty apps list --page-size 100 --json | jq -r '.data[] | select(.id == "<APP_ID>") | .sdk_key'`. Without an offer flow, set `offerPlacementId` to `""`. Ask the user whether the app will run in mainland China (a workshop in China counts); if yes, set `useChinaCluster` to `true`. Build with `xcodebuild` (see [Build and test](#build-and-test)), then ask the user to press Run in Xcode: only a run from Xcode gets the test prices and purchases.
   For a stage demo, also ask the user to mark the simulator as a test device, so a newly published flow shows at the next load, without the cache: App settings > General > Test devices, ID type Adapty profile ID, with the ID from Profile in the app or from the Xcode console line `Adapty profile ID: …`. A reinstall of the app changes the ID.
8. Check the result with the list at the end of this guide.

## The contract

Names are case-sensitive. A value with another name or type is ignored without an error.

```
Flow --- quiz_completed { goal, minutes } ----------------------------> App
Flow <-- set_variables { match_count, plan_ready, minutes_applied, is_premium }
Flow --- close -------------------------------------------------------> App
```

The app answers `quiz_completed` at once, before the flow opens the next screen. If the wheel stops on a new value after that, the app sends `set_variables` again with the new count, so show `match_count` from the variable, not a copy.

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

1. **Goal.** A **Close** button in the top corner: on the first launch it skips the quiz, on a retake it leaves it. One question with three answers. Use a single choice group `goal`: the custom ID of each answer is the `id` of a goal from `DemoContent.goals`. Tapping an answer selects it and opens the Time screen: there is no Continue button.
2. **Time.** Sets `minutes` with the native picker (below). A text on the screen shows `minutes`. Add a back button and the same **Close** button.
   The button that leaves this screen runs two actions in this order:
   1. Custom action `quiz_completed` with two arguments: `goal` = the selected option of the group `goal`, `minutes` = the variable `minutes`
   2. Navigate to the loading screen

   This app uses SDK 4.8, so the button needs no SDK-version branch (`sdk_version_at_least('4.4')` / `sdk_version_below('4.4')`) that `flow-generator` adds to a path that waits for the app's answer: run the two actions directly.
3. **Loading.** Usually the answer is already there when this screen appears.
   - **On Screen Appear**, a condition: if `plan_ready` is `true`, go to the result screen after 1 second (1000 ms), so the user sees the screen. Use whole seconds: on iOS a delay rounds up to the next whole second. Give the navigation a transition animation: without one, the delay is ignored. Otherwise go to the result screen after 5 seconds: this is the safety exit.
   - An **On app value** trigger on `plan_ready`: if `true`, go to the result screen after the same 1 second. It catches an answer that comes late.
4. **Result.** Shows `match_count`, for example "5 recipes, up to 15 min". Hide the number while it is `0`. Show the time only while `minutes_applied` is `true`. Use the singular when the count is 1.
   The button on this screen runs a condition: if `is_premium` is `true`, **Close**. Otherwise go to the paywall. Label the button "Continue" / "继续": when a paywall comes next, a label like "Start drilling" promises something the next screen does not give.
5. **Paywall.** Optional. The title depends on `goal`; the benefits can too. Every benefit must be true for what the app shows, for example access to all premium cards. No promises like new content every week. It needs products, see [below](#products-and-test-purchases). Without them, skip this screen and close the flow from the result: a purchase button without a product blocks publishing.
   Under the purchase button, add a short renewal line in both languages: in `en` "Renews automatically until you cancel. Cancel anytime in the App Store settings.", in `zh-Hans` "到期自动续订，可随时在 App Store 设置中取消。". App Store review requires it for subscriptions. Do not repeat it as a benefit. Under it, add **Restore** and links to the user's own Terms of Use and Privacy Policy, each with a tap area of at least 44 points. For a stage demo of the recipe app, use `https://www.apple.com/legal/internet-services/itunes/dev/stdeula/` for Terms of Use and `https://adapty.io/privacy/` for Privacy Policy.
6. The last button, and the close button of the paywall, must run the **Close** action. Without it, the user cannot leave the flow.

### Native time picker

Add a custom element to the Time screen:

- Type `minutes_picker`, a fixed height of about 200. The app finds the element by its type; the ID can be anything.
- In its Variables section, add the row `minutes` = `minutes` with the direction **Both ways** (`minutes <-> minutes`). The app reads the value to show the wheel where the user left it, and sends a new value on every move.
- Inside the element, put three buttons that set `minutes` to 10, 15 and 30: people see them when the app has no native view, for example in the builder's preview.
- Do not navigate on an On app value trigger for `minutes`: the picker sends a value on every move.

The picker offers 10 to 60 minutes in steps of 5.

### Offer, optional

A second flow in its own placement (`home_offer`, or the ID from step 5): one screen with a discount, a purchase button, the renewal line of the paywall under it, a close button, Restore and links to the user's Terms of Use and Privacy Policy (for a stage demo, the links of the paywall). Create the products first (at least `demo.premium.yearly.offer`, see [below](#products-and-test-purchases)): a purchase button without a product blocks publishing. `demo.premium.yearly.offer` is its own yearly product at $19.99, and it renews at the same price. Write the price as "/ year" or "per year", never "for the first year". The purchase button must read as a paid purchase in both languages: for example, avoid 领取 in Chinese, which means claiming something for free. The stage demo's button is "Get the offer" / "立即 5折订阅". Without an offer flow, set `offerPlacementId` to `""`: premium cards then stay open, and the banner is hidden.

## Products and test purchases

The project has a StoreKit configuration file, `DemoProducts.storekit`. When the app runs **from Xcode**, the file gives it prices and a test purchase sheet. App Store Connect is not necessary, nobody is charged, and the purchase does not appear in the Adapty Dashboard.

For a paywall, create these products in the user's Adapty app. The App Store product IDs must match the file:

| Title | Period | App Store product ID | Price in the file |
|---|---|---|---|
| Premium yearly | annual | `demo.premium.yearly` | $39.99 |
| Premium monthly | monthly | `demo.premium.monthly` | $4.99 |
| Premium yearly, 50% off | annual | `demo.premium.yearly.offer` | $19.99 |

Use the access level `premium`: in `adapty access-levels list --app <APP_ID> --json --page-size 100`, take its `id` (a UUID), not `sdk_id`. `AppConfig.accessLevelId` is different: it keeps the `sdk_id`, `premium`. Show the products to the user and ask before you create them: the store IDs cannot be changed later.

First run `adapty products list --app <APP_ID> --page-size 100 --json`. If a product with the same App Store product ID is already there, use its `id` and do not create it again.

```bash
adapty products create --app <APP_ID> --access-level-id <PREMIUM_ID> --title "Premium yearly" \
  --period annual --price-usd 39.99 --ios-product-id demo.premium.yearly --json
```

Keep the `id` that the command returns, a UUID. The paywall and the offer screens use this id, not the store ID `demo.premium.*`.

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

Set `useChinaCluster` to `true` in `AppConfig.swift` when the app will run in mainland China, for example at a workshop in China. It only changes the servers the SDK talks to: the account, the dashboard and the CLI stay the same.

The demo is set up for Adapty's default (US) servers. For an Adapty account in the EU region, follow https://adapty.io/docs/eu-cluster: sign in to the CLI with `ADAPTY_REGION=eu adapty auth login` (the user opens the login link in a browser signed in through https://app.adapty.io/eu-login), and in `AdaptyRecipes-SwiftUI/Flow/AdaptyClient.swift` replace the line `.with(serverCluster: settings.useChinaCluster ? .cn : .default)` with:

```swift
.with(serverCluster: .eu)
```

Ask the user before you change this file. With this line, `useChinaCluster` has no effect. For a workshop in mainland China, a US-region account is the tested path.

## Check the result

- The launch screen has the same color as the app
- The quiz opens on the first launch
- Two different goals give two different main screens
- Profile > Data exchange (我的 > 数据交换) shows `quiz_completed` with both arguments, then `set_variables` with four values. If the wheel was still moving at the tap, a `minutes_picker` line and a second `set_variables` follow: this is expected, not a bug
- The flow leaves the loading screen in about a second, well before the 5 second safety exit
- On the Time screen, go back and forward: the picker keeps the value
- Profile > Data exchange shows "Fallback file loaded" (备用文件已加载) and, with an offer, "Offer preloaded" (优惠已预加载)

## If something is wrong

| What the user sees | Why |
|---|---|
| "The flow did not load" | The device is offline, the flow is not published or not in the placement, the placement ID differs, or the key is from another Adapty app. In mainland China, `useChinaCluster` must be `true`. The screen lists these checks |
| The main screen ignores the quiz | Open Profile > Data exchange. No `quiz_completed`: the custom action is missing or has another name. A red line: the `goal` value is not in `DemoContent.goals` |
| The loading screen always takes 5 seconds | `plan_ready` is not "Set by the app", has another type, or the condition is on another screen |
| The old version of the flow | Publishing usually takes a minute or two in our tests, and the docs allow up to 20 minutes. Then tap "Retake the quiz" ("Take the quiz" before the first answers) to load the flow again. On an ordinary device Adapty caches flows, and the offer comes from the cache: close and reopen the app, or mark the simulator as a test device (step 7). Then stop the app and press Run again, or wait a minute: the SDK checks test devices about once a minute |
| A red "fallback" line in Data exchange | The file was made for another SDK version, or it is not valid JSON. Download it again with `--sdk-version` from `../../Sources/Versions.swift` |
| No "Fallback file loaded" (备用文件已加载) in Data exchange | The file is not at `AdaptyRecipes-SwiftUI/Supporting Files/fallback.json`, or the app was not built again after you added it |
| The paywall has no prices | The app does not run from Xcode, or the product IDs in Adapty differ from `DemoProducts.storekit` |
| The time picker does not appear | The type is not `minutes_picker`. The preview in the Adapty app and in the builder always shows the fallback |
| The picker jumps back to 15 | The `minutes` row of the element works in one direction only. It needs **Both ways** (`minutes <-> minutes`) |
