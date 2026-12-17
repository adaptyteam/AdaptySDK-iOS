//
//  AdaptyRecipes_SwiftUIApp.swift
//  AdaptyRecipes-SwiftUI
//
//  Created by Aleksey Goncharov on 28.06.2024.
//

import SwiftUI

@main
struct AdaptyRecipes_SwiftUIApp: App {
    @StateObject private var store = DemoStore.live()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .tint(DemoContent.accentColor)
                .task { await store.start() }
        }
    }
}
