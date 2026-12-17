# AdaptyRecipes-SwiftUI demo app

A small recipe app that shows how an app and an [Adapty flow](https://adapty.io/docs/adapty-flow-builder) exchange data while the flow is open.

1. On the first launch, a flow asks about the goal and the time to cook.
2. The flow sends the answers to the app. The app counts the matching recipes and sends the number back.
3. The flow shows the number and, if you add one, a paywall for this goal.
4. The main screen shows the recipes that fit the answers.

Everything that they told each other is in **Profile > Data exchange**.

## Run the app

You need Xcode 26 or later.

1. Clone the repository. In mainland China, use the mirror:
   ```bash
   git clone https://gitcode.com/adaptyteam/AdaptySDK-iOS.git
   ```
2. Open `Examples/AdaptyRecipes-SwiftUI/AdaptyRecipes-SwiftUI.xcodeproj` and run it in a simulator.

Without a key, the app shows the recipes and explains how to connect Adapty.

## Connect your Adapty account

1. Copy the public SDK key from the Adapty Dashboard (**App settings > General**) to `Config/AppConfig.swift`.
2. Open this folder in your AI agent and ask, for example:
   > Make this demo about my fitness app. Build the onboarding quiz in Adapty and connect it.

   [AGENTS.md](AGENTS.md) tells the agent how the flow and the app work together.
3. Run the app again.

Prices and purchases work without App Store Connect: run the app **from Xcode**, and it uses the test products from `DemoProducts.storekit`. Nobody is charged.

To build the flow by hand, use the names from [the contract](AGENTS.md#the-contract).
