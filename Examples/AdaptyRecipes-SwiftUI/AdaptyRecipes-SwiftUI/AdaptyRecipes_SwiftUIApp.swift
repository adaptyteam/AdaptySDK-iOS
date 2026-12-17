//
//  AdaptyRecipes_SwiftUIApp.swift
//  AdaptyRecipes-SwiftUI
//
//  Created by Aleksey Goncharov on 28.06.2024.
//

import SwiftUI

enum AppLaunch {
    /// The unit tests run inside the app. With a real key, starting Adapty there would open the quiz.
    static func startsAdapty(environment: [String: String]) -> Bool {
        environment["XCTestConfigurationFilePath"] == nil
    }
}

@main
struct AdaptyRecipes_SwiftUIApp: App {
    @StateObject private var store = DemoStore.live()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .tint(Color.accentForeground)
                .onAppear {
                    guard AppLaunch.startsAdapty(environment: ProcessInfo.processInfo.environment) else { return }
                    // The store owns the work: a full screen cover over the root view must not cancel it.
                    store.startOnce()
                }
        }
    }
}
