//
//  AdaptyUIHostedElementHost.swift
//  AdaptyUIBuilder
//

#if canImport(UIKit)

import SwiftUI
import UIKit

// Host of hosted custom elements: one renderer per attach, an SDK-owned mount point and the
// binding lease. Inside a flow the attachment outlives transient view lifetime (window detach,
// SwiftUI re-creating the representable); it ends when the occurrence leaves the rendered
// configuration, on `releaseHostedElements()`, or when the owning view model is deallocated.
// Release is not terminal: an element mounted afterwards gets a fresh attachment.

/// One occurrence of a custom element in a flow: a screen instance and the element in it.
/// Two elements with the same type and id in one screen instance share an occurrence.
struct HostedElementOccurrence: Hashable {
    let screenInstanceId: String
    let customType: String
    let customId: String
}

// MARK: - Host width

private struct AdaptyUICustomElementsHostWidthKey: EnvironmentKey {
    static let defaultValue: CGFloat? = nil
}

extension EnvironmentValues {
    /// Width of the flow view in points, published by the flow root; `nil` outside a flow.
    var adaptyCustomElementsHostWidth: CGFloat? {
        get { self[AdaptyUICustomElementsHostWidthKey.self] }
        set { self[AdaptyUICustomElementsHostWidthKey.self] = newValue }
    }
}

extension View {
    func withCustomElementsHostWidth(_ width: CGFloat?) -> some View {
        environment(\.adaptyCustomElementsHostWidth, width)
    }
}

// MARK: - Registry

/// Hosted attachments of one flow, keyed by occurrence. Owned by `AdaptyUICustomElementsViewModel`.
@MainActor
final class AdaptyUIHostedElementRegistry {
    /// Kept apart from the registry so that `deinit` can dispose the attachments.
    private final class Store: @unchecked Sendable {
        var attachments: [HostedElementOccurrence: HostedSlotAttachment] = [:]

        @MainActor
        func disposeAll() {
            let ended = attachments.values
            attachments.removeAll()
            ended.forEach { $0.dispose() }
        }
    }

    private let store = Store()

    deinit {
        let store = store
        if Thread.isMainThread {
            MainActor.assumeIsolated { store.disposeAll() }
        } else {
            DispatchQueue.main.async { MainActor.assumeIsolated { store.disposeAll() } }
        }
    }

    /// The live attachment of `occurrence`, adopted again, or a new one: the factory runs and the
    /// renderer gets `attached`.
    func attach(
        _ occurrence: HostedElementOccurrence,
        factory: AdaptyHostedFactory,
        context: AdaptyUICustomElementContext,
        hostWidth: CGFloat?
    ) -> HostedSlotAttachment {
        if let existing = store.attachments[occurrence] {
            existing.hostWidth = hostWidth
            existing.deliver(context)
            return existing
        }
        let attachment = HostedSlotAttachment(
            occurrence: occurrence,
            registry: self,
            renderer: factory(),
            hostWidth: hostWidth
        )
        store.attachments[occurrence] = attachment
        attachment.deliver(context)
        return attachment
    }

    /// Ends every attachment (`disposed` once each). Not terminal: a slot mounted afterwards gets
    /// a fresh attachment; a slot still mounted keeps its ended one. For the cross-platform host's teardown.
    func release() {
        store.disposeAll()
    }

    /// No frame shows the attachment any more. A SwiftUI re-creation adopts it again within the
    /// same update, so the check waits one main-queue turn; still unshown, the occurrence is gone.
    func frameDidDismantle(_ attachment: HostedSlotAttachment) {
        DispatchQueue.main.async { [weak self, weak attachment] in
            guard let self, let attachment, !attachment.isDisposed, !attachment.isShown else { return }
            end(attachment)
        }
    }

    func end(_ attachment: HostedSlotAttachment) {
        if let occurrence = attachment.occurrence, store.attachments[occurrence] === attachment {
            store.attachments[occurrence] = nil
        }
        attachment.dispose()
    }
}

// MARK: - Attachment

/// SDK-owned mount point of one attach. The renderer lays out its child here.
final class AdaptyUIHostedElementContainerView: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

/// One physical attach of a hosted element: never reused after disposal or `retire()`.
@MainActor
final class HostedSlotAttachment: AdaptySlotAttachment {
    /// `nil` for a standalone host (public witness of the composite).
    let occurrence: HostedElementOccurrence?
    let container = AdaptyUIHostedElementContainerView()

    private weak var registry: AdaptyUIHostedElementRegistry?
    private var renderer: (any AdaptyHostedElementRenderer)?
    private var delivered: AdaptyUICustomElementContext.DeliveryKey?
    private var binding: Lease?

    /// Frame view currently showing the container.
    private weak var frameView: AdaptyUIHostedElementFrameView?
    /// Sizing of the slot view currently showing the container; Task 3b answers offers there.
    weak var sizing: AdaptyUIHostedSlotSizing?

    private(set) var isRetired = false
    private(set) var isDisposed = false
    private var isEnded: Bool { isRetired || isDisposed }

    /// Flow view width in points, `nil` when unknown.
    var hostWidth: CGFloat?

    /// Last size measured through the live lease; cleared when a new child binds.
    private(set) var frame: CGSize? {
        didSet { if frame != oldValue { sizing?.invalidate() } }
    }

    var isShown: Bool { frameView != nil }

    init(
        occurrence: HostedElementOccurrence?,
        registry: AdaptyUIHostedElementRegistry?,
        renderer: any AdaptyHostedElementRenderer,
        hostWidth: CGFloat?
    ) {
        self.occurrence = occurrence
        self.registry = registry
        self.renderer = renderer
        self.hostWidth = hostWidth
    }

    /// The first call delivers `attached`, later calls `update` when the context changed.
    func deliver(_ context: AdaptyUICustomElementContext) {
        guard !isEnded, let renderer else { return }
        let key = context.deliveryKey
        guard key != delivered else { return }
        let isFirst = delivered == nil
        delivered = key
        if isFirst {
            // Task 3d derives visibility from presentation and clip.
            renderer.attached(
                self,
                context: context,
                visibility: AdaptySlotVisibility(visible: true, interactive: context.isEnabled)
            )
        } else {
            renderer.update(context: context)
        }
    }

    /// Moves the container into `frameView`; a frame view showing it before keeps nothing.
    func show(in frameView: AdaptyUIHostedElementFrameView) {
        self.frameView = frameView
        frameView.adopt(self)
    }

    func frameDidDismantle(_ frameView: AdaptyUIHostedElementFrameView) {
        guard self.frameView === frameView else { return }
        self.frameView = nil
        if let registry {
            registry.frameDidDismantle(self)
        } else if occurrence == nil {
            dispose()
        }
    }

    /// The attach ends: state first, then the renderer is told, exactly once.
    func dispose() {
        guard !isDisposed else { return }
        isDisposed = true
        revokeBinding(removeChild: true)
        frame = nil
        let renderer = renderer
        self.renderer = nil
        renderer?.disposed()
    }

    // MARK: AdaptySlotAttachment

    func beginBinding(child: UIView) -> (any AdaptySlotBinding)? {
        guard !isEnded else { return nil }
        // Replacement: the old lease is revoked before the new child binds.
        if let old = binding { revokeBinding(removeChild: old.child !== child) }
        frame = nil
        let lease = Lease(attachment: self, child: child)
        binding = lease
        return lease
    }

    // Task 3c: one queue per attachment with pre-bind wait and deadlines.
    func send(_: [String: any Sendable]) async -> AdaptySlotSendResult {
        isEnded ? .detached : .unavailable
    }

    // Task 3d: latched surrender to the ordinary resolver / authored fallback.
    func surrender(_ reason: AdaptySlotFailure) {
        Log.ui.warn("custom element \(label) surrender (\(reason.rawValue)) is not handled yet")
    }

    func retire() {
        guard !isEnded else { return }
        isRetired = true
        revokeBinding(removeChild: true)
    }

    // MARK: Lease

    private var label: String {
        occurrence.map { "\($0.customType):\($0.customId)" } ?? "standalone"
    }

    private func revokeBinding(removeChild: Bool) {
        guard let old = binding else { return }
        binding = nil
        old.isLive = false
        // A child the renderer has moved elsewhere meanwhile is left alone.
        if removeChild, old.child.superview === container { old.child.removeFromSuperview() }
    }

    fileprivate func leaseDidRelease(_ lease: Lease) {
        guard binding === lease else { return }
        binding = nil
    }

    fileprivate func lease(_ lease: Lease, measured size: CGSize) {
        guard binding === lease, !isEnded else { return }
        frame = size
    }

    /// Holds the attachment weakly: a lease keeps no presentation alive.
    fileprivate final class Lease: AdaptySlotBinding {
        private weak var attachment: HostedSlotAttachment?
        let mountPoint: UIView
        let child: UIView
        var isLive = true
        private var isMounted = false

        init(attachment: HostedSlotAttachment, child: UIView) {
            self.attachment = attachment
            mountPoint = attachment.container
            self.child = child
        }

        func didMount() {
            guard isLive, !isMounted, let attachment else { return }
            guard child.superview === mountPoint else {
                Log.ui.verbose("custom element \(attachment.label) didMount without the child in the mount point, ignored")
                return
            }
            isMounted = true
        }

        // Task 3b: offer provenance, ideal width and pixel comparison.
        func submitMeasuredSize(_ points: CGSize, forOffer _: Int64) {
            guard isLive,
                  points.width.isFinite, points.height.isFinite,
                  points.width >= 0, points.height >= 0
            else { return }
            attachment?.lease(self, measured: points)
        }

        func releaseBinding() {
            guard isLive else { return }
            isLive = false
            attachment?.leaseDidRelease(self)
        }
    }
}

// MARK: - SwiftUI

/// Sizing state of one slot view. Task 3b replaces the answer with the offer authority
/// (rule 4, `0 × 1` before the first frame).
@MainActor
final class AdaptyUIHostedSlotSizing: ObservableObject {
    @Published private(set) var generation = 0
    weak var attachment: HostedSlotAttachment?
    private var invalidationQueued = false

    /// Re-runs the slot layout on the next main-queue turn, outside any layout pass.
    func invalidate() {
        guard !invalidationQueued else { return }
        invalidationQueued = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            invalidationQueued = false
            generation += 1
        }
    }

    func answer(_: ProposedViewSize) -> CGSize {
        attachment?.frame ?? .zero
    }
}

/// UIView SwiftUI owns for one representable; shows the attachment's container while it has it.
final class AdaptyUIHostedElementFrameView: UIView {
    private(set) var attachment: HostedSlotAttachment?

    fileprivate func adopt(_ attachment: HostedSlotAttachment) {
        self.attachment = attachment
        let container = attachment.container
        container.frame = bounds
        container.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(container)
    }

    /// A newer frame may have adopted the container meanwhile: only our own subview is removed.
    @MainActor
    func dismantle() {
        guard let attachment else { return }
        self.attachment = nil
        if attachment.container.superview === self { attachment.container.removeFromSuperview() }
        attachment.frameDidDismantle(self)
    }
}

/// Where a slot's attachment comes from.
enum AdaptyUIHostedSlotSource {
    /// A UIBuilder occurrence: the registry keeps the attachment across view re-creation.
    case occurrence(AdaptyUIHostedElementRegistry, HostedElementOccurrence)
    /// The composite's public witness: the attachment lives as long as the view.
    case standalone
}

/// Renders a hosted custom element. The renderer is created on physical attach only.
@available(iOS 16.0, macOS 13.0, visionOS 1.0, *)
struct AdaptyUIHostedElementSlot: View {
    let source: AdaptyUIHostedSlotSource
    let factory: AdaptyHostedFactory
    let context: AdaptyUICustomElementContext
    let hostWidth: CGFloat?

    @StateObject private var sizing = AdaptyUIHostedSlotSizing()

    var body: some View {
        AdaptyUIHostedSlotLayout(sizing: sizing, generation: sizing.generation) {
            AdaptyUIHostedElementRepresentable(
                source: source,
                factory: factory,
                elementContext: context,
                hostWidth: hostWidth,
                sizing: sizing
            )
        }
    }
}

/// Answers sizing queries from the slot's sizing state.
@available(iOS 16.0, macOS 13.0, visionOS 1.0, *)
private struct AdaptyUIHostedSlotLayout: Layout {
    let sizing: AdaptyUIHostedSlotSizing
    /// Re-runs the layout when the sizing state changes.
    let generation: Int

    func sizeThatFits(proposal: ProposedViewSize, subviews _: Subviews, cache _: inout ()) -> CGSize {
        MainActor.assumeIsolated { sizing.answer(proposal) }
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        subviews.first?.place(
            at: bounds.origin,
            anchor: .topLeading,
            proposal: ProposedViewSize(width: bounds.width, height: bounds.height)
        )
    }
}

@available(iOS 16.0, macOS 13.0, visionOS 1.0, *)
private struct AdaptyUIHostedElementRepresentable: UIViewRepresentable {
    let source: AdaptyUIHostedSlotSource
    let factory: AdaptyHostedFactory
    let elementContext: AdaptyUICustomElementContext
    let hostWidth: CGFloat?
    let sizing: AdaptyUIHostedSlotSizing

    func makeUIView(context _: Context) -> AdaptyUIHostedElementFrameView {
        let frameView = AdaptyUIHostedElementFrameView()
        attach(into: frameView)
        return frameView
    }

    func updateUIView(_ frameView: AdaptyUIHostedElementFrameView, context _: Context) {
        // Another occurrence at this position (the slot is keyed by occurrence, so this is a
        // guard): the old one is let go and this one attaches; contexts never cross.
        if case let .occurrence(_, occurrence) = source, frameView.attachment?.occurrence != occurrence {
            frameView.dismantle()
            attach(into: frameView)
            return
        }
        guard let attachment = frameView.attachment else { return }
        attachment.hostWidth = hostWidth
        attachment.deliver(elementContext)
    }

    private func attach(into frameView: AdaptyUIHostedElementFrameView) {
        let attachment = switch source {
        case let .occurrence(registry, occurrence):
            registry.attach(occurrence, factory: factory, context: elementContext, hostWidth: hostWidth)
        case .standalone:
            HostedSlotAttachment(occurrence: nil, registry: nil, renderer: factory(), hostWidth: hostWidth)
        }
        // A standalone attachment is new here: this delivers `attached`.
        if case .standalone = source { attachment.deliver(elementContext) }
        attachment.show(in: frameView)
        attachment.sizing = sizing
        sizing.attachment = attachment
    }

    /// The frame view takes the allocation of the slot layout.
    func sizeThatFits(_ proposal: ProposedViewSize, uiView _: AdaptyUIHostedElementFrameView, context _: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions(by: .zero)
    }

    static func dismantleUIView(_ frameView: AdaptyUIHostedElementFrameView, coordinator _: ()) {
        frameView.dismantle()
    }
}

#endif
