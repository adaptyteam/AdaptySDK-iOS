# AdaptyRecipes-SwiftUI demo app

A small recipe app that shows how an app and an [Adapty flow](https://adapty.io/docs/adapty-flow-builder) exchange data while the flow is open.

1. On the first launch, a flow asks about the goal and the time to cook.
2. The flow sends the answers to the app. The app counts the matching recipes and sends the number back.
3. The flow shows the number and, if you add one, a paywall for this goal.
4. The main screen shows the recipes that fit the answers.

Everything that they told each other is in **Profile > Data exchange** (我的 > 数据交换).

Once your agent downloads the fallback file of your Adapty app ([AGENTS.md](AGENTS.md), step 6), the app opens the flows on a bad network too.

With an offer flow, the app also preloads the offer at launch.

## Run the app

You need Xcode 26 or later.

1. Clone the branch with the demo. In mainland China, use the mirror `https://gitcode.com/adaptyteam/AdaptySDK-iOS.git`:
   ```bash
   git clone --depth 1 -b workshop/demo https://github.com/adaptyteam/AdaptySDK-iOS.git
   ```
2. Open `Examples/AdaptyRecipes-SwiftUI/AdaptyRecipes-SwiftUI.xcodeproj` and run it in a simulator.

Without a key, the app shows the recipes and explains how to connect Adapty.

## Connect your Adapty account

1. Open this folder in your AI agent and ask, for example:
   > Make this demo about my fitness app. Build the onboarding quiz in Adapty and connect it.

   [AGENTS.md](AGENTS.md) tells the agent how the flow and the app work together. The agent also puts the public SDK key of your Adapty app into `AdaptyRecipes-SwiftUI/Config/AppConfig.swift`. To do it yourself, copy the key from the Adapty Dashboard (**App settings > General**).
2. Run the app again.

The demo works with Adapty's default (US) servers out of the box. For an account in the EU region, see [EU cluster](https://adapty.io/docs/eu-cluster) and [AGENTS.md](AGENTS.md#build-and-test).

Prices and purchases work without App Store Connect: run the app **from Xcode**, and it uses the test products from `DemoProducts.storekit`. Nobody is charged.

To build the flow by hand, use the names from [the contract](AGENTS.md#the-contract).
