//
//  LinkOpener.swift
//  AdaptyRecipes-SwiftUI
//

import Foundation

/// Opens a link from a flow: inside the app, or in the browser.
struct LinkOpener {
    let inApp: @MainActor (URL) -> Void
    let external: @MainActor (URL) -> Void
}
