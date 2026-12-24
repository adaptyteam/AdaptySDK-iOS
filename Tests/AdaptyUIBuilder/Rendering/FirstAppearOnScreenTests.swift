//
//  FirstAppearOnScreenTests.swift
//  AdaptyTests
//

#if canImport(UIKit)

@testable import AdaptyUIBuilder
import SwiftUI
import Testing
import UIKit

@Suite(
    "First appearance on screen",
    .component("AdaptyUIBuilder"),
    .epic("Custom Elements"),
    .feature("Visibility"),
    .risk(.normal),
    .owner("Aleksey Goncharov"),
    .layer(.unit),
    .tags(.logic),
    .serialized
)
@MainActor
struct FirstAppearOnScreenTests {
    @Test("Called once, when the view comes into the window, though it was created before")
    func calledOnceWhenSeen() async throws {
        var created = 0, seen = 0
        let host = UIHostingController(rootView: Color.red
            .onAppear { created += 1 }
            .onFirstAppearOnScreen { seen += 1 })
        // The status bar would leave no height to the content.
        if #available(iOS 16.4, *) { host.safeAreaRegions = [] }
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        window.rootViewController = UIViewController()
        window.isHidden = false
        defer { window.isHidden = true }
        host.view.frame = CGRect(x: 500, y: 0, width: 50, height: 50)
        window.rootViewController?.addChild(host)
        window.rootViewController?.view.addSubview(host.view)

        try await Task.sleep(nanoseconds: 500_000_000)
        #expect(created == 1)
        #expect(seen == 0)

        for x in [0, 500, 0] as [CGFloat] {
            host.view.frame.origin.x = x
            try await Task.sleep(nanoseconds: 400_000_000)
            #expect(seen == 1)
        }
    }
}

#endif
