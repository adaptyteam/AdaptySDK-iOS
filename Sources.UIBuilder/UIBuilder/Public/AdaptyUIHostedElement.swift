//
//  AdaptyUIHostedElement.swift
//  AdaptyUIBuilder
//

#if canImport(UIKit)

import SwiftUI
import UIKit

// Experimental hosted renderer contract: a renderer (e.g. a cross-platform plugin) that measures
// asynchronously renders a custom element inside an SDK-owned host. All calls run on the main thread.

/// A size offer for one attachment. `maxWidthPoints` is `nil` when the width is unlimited or not
/// offered yet.
@_spi(AdaptyCustomElementsHosting)
public struct AdaptySlotOffer: Equatable, Sendable {
    public let token: Int64
    public let maxWidthPoints: CGFloat?
    public let direction: LayoutDirection

    package init(token: Int64, maxWidthPoints: CGFloat?, direction: LayoutDirection) {
        self.token = token
        self.maxWidthPoints = maxWidthPoints
        self.direction = direction
    }
}

/// A lease binding one framework child to one attachment. Stale calls are harmless no-ops.
@_spi(AdaptyCustomElementsHosting)
@MainActor
public protocol AdaptySlotBinding: AnyObject {
    var mountPoint: UIView { get }

    /// Call only after the child was inserted into `mountPoint`.
    func didMount()

    func submitMeasuredSize(_ points: CGSize, forOffer token: Int64)

    func releaseBinding()
}

/// One physical attach of a hosted element; never reused after disposal or `retire()`.
@_spi(AdaptyCustomElementsHosting)
@MainActor
public protocol AdaptySlotAttachment: AnyObject {
    /// `nil` when the attachment is retired or disposed.
    func beginBinding(child: UIView) -> (any AdaptySlotBinding)?

    /// Sends `payload` to the flow script, attributed to this element. Dispatched at once while the
    /// attachment is live and the element is enabled; needs no bound child. `true` means the flow
    /// accepted the message for dispatch, not that the script ran.
    func send(_ payload: [String: any Sendable]) -> Bool

    /// Gives the occurrence up to the authored fallback, latched for the flow's lifetime.
    func surrender()

    /// Ends the attachment: the binding is revoked, a later `beginBinding` is a no-op and a slot
    /// still on screen shows its fallback.
    func retire()
}

/// `attached` and `update` may be called synchronously inside a SwiftUI view update: do not
/// publish SwiftUI or Combine state synchronously from them.
@_spi(AdaptyCustomElementsHosting)
@MainActor
public protocol AdaptyHostedElementRenderer: AnyObject {
    /// First live context; comes before any `update` or `offer`.
    func attached(_ slot: any AdaptySlotAttachment, context: AdaptyUICustomElementContext)

    func update(context: AdaptyUICustomElementContext)

    func offer(_ offer: AdaptySlotOffer)

    func disposed()
}

/// Creates one renderer per physical attach.
@_spi(AdaptyCustomElementsHosting)
public typealias AdaptyHostedFactory = @MainActor () -> any AdaptyHostedElementRenderer

/// Claims an element for hosted rendering; `nil` declines. Cheap, no side effects.
@_spi(AdaptyCustomElementsHosting)
public typealias AdaptyHostedLookup = @MainActor (_ type: String, _ id: String) -> AdaptyHostedFactory?

/// Opt-in resolver offering every element to `lookup` first and, when it declines, to the global
/// resolver at lookup time. Pass it as the `customElementsResolver` of a flow or register it
/// globally.
@_spi(AdaptyCustomElementsHosting)
@MainActor
public final class AdaptyUIHostedElements: AdaptyUICustomElementsResolver {
    private let lookup: AdaptyHostedLookup

    // Breaks cycles such as a global resolver forwarding to this one.
    // Resolution is main-thread only, so a flag is enough.
    private var isResolving = false

    public init(lookup: @escaping AdaptyHostedLookup) {
        self.lookup = lookup
    }

    /// The global resolver's content for a declined element; `nil` for a claimed one, which only
    /// UIBuilder renders.
    public func view(
        forType type: String,
        id: String,
        context: AdaptyUICustomElementContext
    ) -> AnyView? {
        guard case let .ordinary(view) = resolution(type: type, id: id, context: context) else { return nil }
        return view
    }

    /// One lookup: hosted claim, else the global resolver's content, else unserved.
    func resolution(
        type: String,
        id: String,
        context: AdaptyUICustomElementContext
    ) -> CustomElementResolution {
        guard !isResolving else { return .unserved }
        isResolving = true
        defer { isResolving = false }

        if let factory = lookup(type, id) { return .hosted(factory) }

        let global = AdaptyUIBuilder.customElementsResolver
        guard (global as? AdaptyUIHostedElements) !== self else { return .unserved }
        return CustomElementResolution.resolve(global, type: type, id: id, context: context)
    }
}

#endif
