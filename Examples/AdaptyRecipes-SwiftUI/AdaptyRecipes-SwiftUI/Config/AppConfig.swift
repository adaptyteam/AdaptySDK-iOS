//
//  AppConfig.swift
//  AdaptyRecipes-SwiftUI
//
//  Connect the demo to your Adapty account here.
//

enum AppConfig {
    /// Public SDK key: Adapty Dashboard > App settings > General.
    /// It starts with `public_live_`. Leave it empty to run the app without Adapty.
    static let adaptyPublicKey = ""

    /// Placement with the quiz flow. The app shows it on the first launch.
    static let introPlacementId = "intro"

    /// Placement with the offer flow. Leave it empty to hide the banner on the main screen.
    static let offerPlacementId = "home_offer"

    /// The access level that unlocks premium content: its SDK id, such as `premium`, not the UUID from the dashboard.
    static let accessLevelId = "premium"

    /// Set to `true` when the app runs in mainland China: the SDK then uses Adapty's China servers.
    /// Your Adapty account and dashboard stay the same. https://adapty.io/docs/china-cluster
    static let useChinaCluster = false
}
