//
//  StoreKit.Product+Purchase.swift
//  AdaptySDK
//
//  Created by Alexey Goncharov on 15.01.2025.
//

import StoreKit

#if canImport(UIKit)
import UIKit
#endif

@MainActor
extension StoreKit.Product {
    func unfPurchase(
        options: Set<Product.PurchaseOption> = []
    ) async throws -> PurchaseResult {
        #if os(visionOS)
        if let scene = UIApplication.shared.purchaseConfirmationScene {
            try await purchase(confirmIn: scene, options: options)
        } else {
            throw AdaptyError.cantMakePayments()
        }
        #elseif (os(iOS) || os(tvOS)) && compiler(>=6.0.3)
        if #available(iOS 18.2, tvOS 18.2, *),
           let viewController = UIApplication.shared.topPresentedController
        {
            try await purchase(confirmIn: viewController, options: options)
        } else if #available(iOS 18.2, tvOS 18.2, *),
                  let scene = UIApplication.shared.purchaseConfirmationScene
        {
            try await purchase(confirmIn: scene, options: options)
        } else {
            try await purchase(options: options)
        }
        #else
        try await purchase(options: options)
        #endif
    }
}

#if canImport(UIKit)
@MainActor
extension UIApplication {
    /// Returns the key `UIWindowScene` for the current application
    fileprivate var activeScene: UIWindowScene? {
        connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first(where: { $0.activationState == .foregroundActive })
    }

    /// Returns the scene to anchor the purchase confirmation to, in any activation state.
    ///
    /// Prefers an active scene, then an inactive one (a system alert over the app,
    /// a transition, an iPhone app on iPad), then any connected window scene.
    fileprivate var purchaseConfirmationScene: UIWindowScene? {
        let scenes = connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first { $0.activationState == .foregroundActive }
            ?? scenes.first { $0.activationState == .foregroundInactive }
            ?? scenes.first
    }

    /// Returns the top-most presented view controller starting from the root of the key window.
    var topPresentedController: UIViewController? {
        activeScene?
            .windows
            .first(where: { $0.isKeyWindow })?
            .rootViewController?
            .topPresentedController()
    }
}

@MainActor
private extension UIViewController {
    /// Returns the top-most presented view controller from the current view controller.
    func topPresentedController() -> UIViewController {
        var topController: UIViewController = self

        while let presented = topController.presentedViewController {
            topController = presented
        }

        return topController.drillDownToChild()
    }

    /// Drills down into `UINavigationController` or `UITabBarController` to find the visible or selected child controller.
    private func drillDownToChild() -> UIViewController {
        if let navigationController = self as? UINavigationController {
            return navigationController.visibleViewController?.drillDownToChild() ?? navigationController
        }

        if let tabBarController = self as? UITabBarController {
            return tabBarController.selectedViewController?.drillDownToChild() ?? tabBarController
        }

        return self
    }
}

#endif
