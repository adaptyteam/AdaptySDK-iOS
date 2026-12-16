//
//  AdaptyUICustomElementsViewModel.swift
//  AdaptyUIBuilder
//
//  Created by Alex Goncharov on 04/09/2026.
//

#if canImport(UIKit)

import SwiftUI

/// How a custom element occurrence is served: hosted renderer, ordinary view, or not at all.
enum CustomElementResolution {
    /// `claimant` identifies the composite that claimed the element (the renderer registration).
    case hosted(AdaptyHostedFactory, claimant: ObjectIdentifier)
    case ordinary(AnyView)
    case unserved

    /// A hosted composite answers with its own resolution, so a claim survives a composite
    /// wrapping another composite; any other resolver answers through its public witness.
    /// Composites in `surrendered` do not claim (D1 latch).
    @MainActor
    static func resolve(
        _ resolver: (any AdaptyUICustomElementsResolver)?,
        type: String,
        id: String,
        context: AdaptyUICustomElementContext,
        surrendered: Set<ObjectIdentifier> = []
    ) -> Self {
        switch resolver {
        case nil:
            .unserved
        case let hosted as AdaptyUIHostedElements:
            hosted.resolution(type: type, id: id, context: context, surrendered: surrendered)
        case let resolver?:
            resolver.view(forType: type, id: id, context: context).map(Self.ordinary) ?? .unserved
        }
    }
}

/// Carries the custom elements resolver to the rendering.
///
/// The resolver passed for a single flow replaces the global one entirely
/// rather than merging with it, so a `custom_type` always resolves through
/// exactly one of the two and the answer to "where did this view come from"
/// stays unambiguous. An app that wants both composes them itself, for example
/// `global.merging(perFlow) { _, perFlow in perFlow }`.
@MainActor
package final class AdaptyUICustomElementsViewModel: ObservableObject, AdaptyUICustomElementsResolver {
    let customElementsResolver: (any AdaptyUICustomElementsResolver)?

    /// Hosted attachments of this flow; deallocating the view model disposes them.
    let hostedElements = AdaptyUIHostedElementRegistry()

    package init(customElementsResolver: (any AdaptyUICustomElementsResolver)?) {
        self.customElementsResolver = customElementsResolver
        // A surrender re-renders the custom elements, so the occurrence moves to its next candidate.
        hostedElements.onSurrenderLatched = { [weak self] in self?.objectWillChange.send() }
    }

    /// Ends every hosted attachment of this flow (`disposed` once each). Not terminal: hosted
    /// elements mounted afterwards get fresh attachments. Called by a cross-platform host on teardown.
    package func releaseHostedElements() {
        hostedElements.release()
    }

    package func view(
        forType type: String,
        id: String,
        context: AdaptyUICustomElementContext
    ) -> AnyView? {
        guard case let .ordinary(view) = resolveCustomElement(type: type, id: id, context: context) else { return nil }
        return view
    }

    /// Hosted claim of an opt-in composite, else the ordinary view, else unserved. Composites in
    /// `surrendered` gave this occurrence up and are skipped.
    func resolveCustomElement(
        type: String,
        id: String,
        context: AdaptyUICustomElementContext,
        surrendered: Set<ObjectIdentifier> = []
    ) -> CustomElementResolution {
        // Resolved on every lookup rather than captured in the initializer: an
        // app that registers the global resolver after the flow configuration
        // is built would otherwise silently get nothing.
        CustomElementResolution.resolve(
            customElementsResolver ?? AdaptyUIBuilder.customElementsResolver,
            type: type,
            id: id,
            context: context,
            surrendered: surrendered
        )
    }
}

#endif
