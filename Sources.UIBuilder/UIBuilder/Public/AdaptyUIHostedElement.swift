//
//  AdaptyUIHostedElement.swift
//  AdaptyUIBuilder
//

#if canImport(UIKit)

import SwiftUI
import UIKit

// Experimental hosted renderer contract: a renderer (e.g. a cross-platform plugin) that measures
// asynchronously renders a custom element inside an SDK-owned host. All calls run on the main thread.

/// Where the offered width comes from in the UIBuilder layout.
@_spi(AdaptyCustomElementsHosting)
public enum AdaptySlotWidthSource: String, Sendable {
    case parent, content, unknown
}

@_spi(AdaptyCustomElementsHosting)
public enum AdaptySlotOfferKind: String, Sendable {
    case bootstrap, bounded, unbounded
}

@_spi(AdaptyCustomElementsHosting)
public enum AdaptySlotHeightPolicy: String, Sendable {
    case contentAdvisory = "content_advisory"
}

/// A size offer for one attachment. `maxWidthPoints` is `nil` for `bootstrap` and `unbounded`;
/// `proposedHeightPoints` is diagnostic only.
@_spi(AdaptyCustomElementsHosting)
public struct AdaptySlotOffer: Equatable, Sendable {
    public let token: Int64
    public let kind: AdaptySlotOfferKind
    public let maxWidthPoints: CGFloat?
    public let displayScale: CGFloat
    public let proposedHeightPoints: CGFloat?
    public let widthSource: AdaptySlotWidthSource
    public let heightPolicy: AdaptySlotHeightPolicy
    public let direction: LayoutDirection

    package init(
        token: Int64,
        kind: AdaptySlotOfferKind,
        maxWidthPoints: CGFloat?,
        displayScale: CGFloat,
        proposedHeightPoints: CGFloat?,
        widthSource: AdaptySlotWidthSource,
        heightPolicy: AdaptySlotHeightPolicy = .contentAdvisory,
        direction: LayoutDirection
    ) {
        self.token = token
        self.kind = kind
        self.maxWidthPoints = maxWidthPoints
        self.displayScale = displayScale
        self.proposedHeightPoints = proposedHeightPoints
        self.widthSource = widthSource
        self.heightPolicy = heightPolicy
        self.direction = direction
    }
}

@_spi(AdaptyCustomElementsHosting)
public struct AdaptySlotVisibility: Equatable, Sendable {
    public let visible: Bool
    public let interactive: Bool

    package init(visible: Bool, interactive: Bool) {
        self.visible = visible
        self.interactive = interactive
    }
}

/// Raw values are the wire names.
@_spi(AdaptyCustomElementsHosting)
public enum AdaptySlotSendResult: String, Sendable {
    /// Handed to the flow script (not a proof that the script ran).
    case accepted
    /// The attachment ended (retired or disposed) before dispatch.
    case detached
    /// The element's effective enabled state (ancestors included) is off, at send or at dispatch.
    case disabled
    /// Could not be dispatched for a non-lifecycle reason: the hand-off to the script failed.
    case unavailable
    /// The payload is not plain JSON; rejected before dispatch.
    case invalid
    /// The 2 s deadline passed before dispatch, checked right before it; never dispatched.
    case timedOut = "timed_out"
    /// This send would be the 17th waiting one.
    case queueFull = "queue_full"
}

@_spi(AdaptyCustomElementsHosting)
public enum AdaptySlotFailure: String, Sendable {
    case unsupportedContent = "unsupported_content"
    case rendererFailed = "renderer_failed"
    case rendererUnavailable = "renderer_unavailable"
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

    /// Sends `payload` to the flow script, attributed to this element; settles exactly once.
    /// `accepted` means native accepted the message for dispatch, not that the script ran.
    ///
    /// Bound (child confirmed by `didMount`) and enabled with nothing waiting: dispatched at once.
    /// Otherwise it waits in this attachment's FIFO (16 entries, 2 s each) and is dispatched on the
    /// confirmed bind; a disabled element is rejected at once, also before the bind, and a waiting
    /// send settles `disabled` if the element is disabled when the bind comes.
    func send(_ payload: [String: any Sendable], completion: @escaping @MainActor (AdaptySlotSendResult) -> Void)

    /// Gives the occurrence up to the next candidate (ordinary resolver, then authored fallback).
    func surrender(_ reason: AdaptySlotFailure)

    /// Ends the attachment without a fallback: pending sends settle `detached`, the binding is
    /// revoked and a later `beginBinding` is a no-op.
    func retire()
}

@_spi(AdaptyCustomElementsHosting)
public extension AdaptySlotAttachment {
    /// The async form of `send(_:completion:)`: enqueued synchronously, settled once.
    func send(_ payload: [String: any Sendable]) async -> AdaptySlotSendResult {
        await withCheckedContinuation { continuation in
            send(payload) { continuation.resume(returning: $0) }
        }
    }
}

/// `attached` and `update` may be called synchronously inside a SwiftUI view update: do not
/// publish SwiftUI or Combine state synchronously from them.
@_spi(AdaptyCustomElementsHosting)
@MainActor
public protocol AdaptyHostedElementRenderer: AnyObject {
    /// First live context and visibility; comes before any `update` or `offer`.
    func attached(
        _ slot: any AdaptySlotAttachment,
        context: AdaptyUICustomElementContext,
        visibility: AdaptySlotVisibility
    )

    func update(context: AdaptyUICustomElementContext)

    func offer(_ offer: AdaptySlotOffer)

    func visibilityChanged(_ visibility: AdaptySlotVisibility)

    func disposed()
}

/// Creates one renderer per physical attach.
@_spi(AdaptyCustomElementsHosting)
public typealias AdaptyHostedFactory = @MainActor () -> any AdaptyHostedElementRenderer

/// Claims an element for hosted rendering; `nil` declines. Cheap, no side effects.
@_spi(AdaptyCustomElementsHosting)
public typealias AdaptyHostedLookup = @MainActor (_ type: String, _ id: String) -> AdaptyHostedFactory?

/// Opt-in resolver offering every element to `lookup` first and, when it declines, to `ordinary`,
/// or to the global resolver at lookup time when `ordinary` is `nil`. Pass it as the
/// `customElementsResolver` of a flow or register it globally.
@_spi(AdaptyCustomElementsHosting)
@MainActor
public final class AdaptyUIHostedElements: AdaptyUICustomElementsResolver {
    private let ordinary: (any AdaptyUICustomElementsResolver)?
    private let lookup: AdaptyHostedLookup

    // Breaks cycles such as a composite set as the global resolver with no ordinary one.
    // Resolution is main-thread only, so a flag is enough.
    private var isResolving = false

    public init(
        ordinary: (any AdaptyUICustomElementsResolver)? = nil,
        lookup: @escaping AdaptyHostedLookup
    ) {
        self.ordinary = ordinary
        self.lookup = lookup
    }

    /// For a hosted claim, a standalone hosting view; otherwise the ordinary content, or `nil` for
    /// an unserved element. UIBuilder does not call this for a composite it is given directly.
    ///
    /// A standalone hosting view (e.g. reached through another resolver wrapping this one) is not
    /// a UIBuilder occurrence: it has no authored fallback, no surrender latch and no host width,
    /// and its attachment lives exactly as long as the view.
    public func view(
        forType type: String,
        id: String,
        context: AdaptyUICustomElementContext
    ) -> AnyView? {
        switch resolution(type: type, id: id, context: context) {
        case let .hosted(factory, _):
            guard #available(iOS 16.0, *) else { return nil }
            return AnyView(AdaptyUIHostedElementSlot(source: .standalone, factory: factory, context: context, hostWidth: nil))
        case let .ordinary(view):
            return view
        case .unserved:
            return nil
        }
    }

    /// One lookup: hosted claim, else the next resolver's content, else unserved. A composite in
    /// `surrendered` (latched for this occurrence) is not asked to claim and goes straight to its next resolver.
    func resolution(
        type: String,
        id: String,
        context: AdaptyUICustomElementContext,
        surrendered: Set<ObjectIdentifier> = []
    ) -> CustomElementResolution {
        guard !isResolving else { return .unserved }
        isResolving = true
        defer { isResolving = false }

        let claimant = ObjectIdentifier(self)
        if !surrendered.contains(claimant), let factory = lookup(type, id) {
            return .hosted(factory, claimant: claimant)
        }

        let next = ordinary ?? AdaptyUIBuilder.customElementsResolver.flatMap {
            ($0 as? AdaptyUIHostedElements) === self ? nil : $0
        }
        return CustomElementResolution.resolve(next, type: type, id: id, context: context, surrendered: surrendered)
    }
}

#endif
