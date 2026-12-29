//
//  AdaptyUIElementView.swift
//
//
//  Created by Aleksey Goncharov on 2.4.24..
//

#if canImport(UIKit)

import SwiftUI

/// The axes along which an element is an item of a stack: the stack is further
/// up, with nothing between them but elements that pass its proposal on.
///
/// A stack offers its items equal shares of its length and takes what an item
/// answers for what the item used. A `fill` box answers the offer itself,
/// whatever its content (see `AdaptyUIRangedFrameModifier`), so two of them with
/// content of 30 and 50 in a stack of 80 would get 40 each and the longer content
/// would run over the other box. Along these axes the box is never shorter than
/// its content, as a stack expects of an item:
/// - along a `v_stack` or an `h_stack` it grows with its content;
/// - a `flex_stack` picks its direction in the layout pass, so along both axes
///   the box only answers a zero proposal, which is how a stack asks an item for
///   its minimum, with its content. `AdaptyUIFlexStackSolver` does the rest.
///
/// Every element takes the value for itself and clears it for all it renders, its
/// backgrounds and overlays included. Only an element that passes its proposal on
/// declares it again for its content, and a stack adds its own axes. So the value
/// never reaches the content of an element that places it in a length of its own,
/// and an element left out of that list keeps `fill` at the proposal below it.
struct AdaptyUIStackItemAxes: OptionSet, Sendable {
    let rawValue: UInt8

    static let horizontal = Self(rawValue: 1 << 0)
    static let vertical = Self(rawValue: 1 << 1)
    static let flexHorizontal = Self(rawValue: 1 << 2)
    static let flexVertical = Self(rawValue: 1 << 3)
    /// The cell of a `row`, a `column` or a `flex` sets the item's length on
    /// this axis, as a cell does on Android, and a `flexible` box takes it.
    static let cellHorizontal = Self(rawValue: 1 << 4)
    static let cellVertical = Self(rawValue: 1 << 5)

    /// Either kind of stack along the width, and along the height.
    static let width: Self = [.horizontal, .flexHorizontal]
    static let height: Self = [.vertical, .flexVertical]
    static let flex: Self = [.flexHorizontal, .flexVertical]
    static let cell: Self = [.cellHorizontal, .cellVertical]

    /// The axes on which a cell sets the item's length.
    var cellAxes: Axis.Set {
        var axes: Axis.Set = []
        if contains(.cellHorizontal) { axes.insert(.horizontal) }
        if contains(.cellVertical) { axes.insert(.vertical) }
        return axes
    }

    /// The axes along which a `flex_stack` may run.
    var flexAxes: Axis.Set {
        var axes: Axis.Set = []
        if contains(.flexHorizontal) { axes.insert(.horizontal) }
        if contains(.flexVertical) { axes.insert(.vertical) }
        return axes
    }
}

struct AdaptyUIStackItemAxesKey: EnvironmentKey {
    static let defaultValue: AdaptyUIStackItemAxes = []
}

extension EnvironmentValues {
    var adaptyStackItemAxes: AdaptyUIStackItemAxes {
        get { self[AdaptyUIStackItemAxesKey.self] }
        set { self[AdaptyUIStackItemAxesKey.self] = newValue }
    }
}

private extension VC.Stack.Kind {
    /// The axis a native stack shares out among its items.
    var itemAxes: AdaptyUIStackItemAxes {
        switch self {
        case .vertical: .vertical
        case .horizontal: .horizontal
        case .z: []
        }
    }
}

private extension VC.Box {
    /// The axes on which the content is as much an item of the stack as the box:
    /// the box has no length there, or it is `fill` without bounds, which along a
    /// stack is never shorter than the content. A `hug` box measures its content
    /// itself, bounds or not.
    var axesPassedOn: AdaptyUIStackItemAxes {
        func passesOn(_ length: Length?) -> Bool {
            switch length {
            case nil,
                 .fill(nil, nil): true
            default: false
            }
        }
        var axes: AdaptyUIStackItemAxes = []
        if passesOn(width) { axes.formUnion([.width, .cellHorizontal]) }
        if passesOn(height) { axes.formUnion([.height, .cellVertical]) }
        return axes
    }
}

@MainActor
@available(iOS 16.0, macOS 13.0, visionOS 1.0, *)
struct AdaptyUIElementWithoutPropertiesView<ScreenHolderContent: View>: View {
    private let element: VC.Element
    private let elementIndex: VC.ElementIndex
    /// See `AdaptyUIStackItemAxes`.
    private let stackItemAxes: AdaptyUIStackItemAxes
    /// See `AdaptyUIStackView`.
    private let stretchAxes: Axis.Set
    private let screenHolderBuilder: () -> ScreenHolderContent
    private var playAnimations: Binding<[VC.Animation]>

    init(
        _ element: VC.Element,
        index elementIndex: VC.ElementIndex,
        stackItemAxes: AdaptyUIStackItemAxes = [],
        stretchAxes: Axis.Set = [],
        playAnimations: Binding<[VC.Animation]>,
        screenHolderBuilder: @escaping () -> ScreenHolderContent
    ) {
        self.element = element
        self.elementIndex = elementIndex
        self.stackItemAxes = stackItemAxes
        self.stretchAxes = stretchAxes
        self.playAnimations = playAnimations
        self.screenHolderBuilder = screenHolderBuilder
    }

    var body: some View {
        switch element {
        case let .box(box, _):
            elementOrEmpty(box.content)
                .animatableFrame(
                    box: box,
                    play: playAnimations
                )
                .environment(\.adaptyStackItemAxes, stackItemAxes.intersection(box.axesPassedOn))
                .rangedFrame(box: box, stackItemAxes: stackItemAxes, stretchAxes: stretchAxes)
                .alignmentBarrier()
        case let .deck(deck, _):
            AdaptyUIDeckView(
                deck,
                screenHolderBuilder: screenHolderBuilder
            )
        case let .stack(stack, _):
            AdaptyUIStackView(
                stack,
                screenHolderBuilder: screenHolderBuilder
            )
            .environment(\.adaptyStackItemAxes, stackItemAxes.subtracting(.cell).union(stack.type.itemAxes))
            .alignmentBarrier()
        case let .text(text, _):
            AdaptyUITextView(text)
        case let .textField(textField, props):
            AdaptyUITextField(textField, focusId: props?.focusId)
        case let .slider(slider, _):
            AdaptyUISliderView(slider)
        case let .image(image, _):
            AdaptyUIImageView(.unresolvedAsset(image))
        case let .video(video, _):
            AdaptyUIVideoView(video: video, elementIndex: elementIndex)
        case let .button(button, _):
            AdaptyUIButtonView(button)
                .environment(\.adaptyStackItemAxes, stackItemAxes)
        case let .row(row, _):
            switch row.width {
            case .legacy:
                AdaptyUIRowView(
                    row,
                    screenHolderBuilder: screenHolderBuilder
                )
            case .hug, .fill:
                if let stack = row.asStack {
                    AdaptyUIStackView(
                        stack,
                        screenHolderBuilder: screenHolderBuilder
                    )
                    .environment(\.adaptyStackItemAxes, stackItemAxes.subtracting(.cell).union(stack.type.itemAxes))
                } else {
                    AdaptyUIWeightedView(
                        axis: .horizontal,
                        mainAxisSizing: row.width == .hug ? .hug : .fill,
                        // The configuration has no cross-axis sizing yet; a row has
                        // always hugged its height.
                        crossAxisSizing: .hug,
                        spacing: row.spacing,
                        items: row.items,
                        screenHolderBuilder: screenHolderBuilder
                    )
                }
            }
        case let .column(column, _):
            switch column.height {
            case .legacy:
                AdaptyUIColumnView(
                    column,
                    screenHolderBuilder: screenHolderBuilder
                )
            case .hug, .fill:
                if let stack = column.asStack {
                    AdaptyUIStackView(
                        stack,
                        screenHolderBuilder: screenHolderBuilder
                    )
                    .environment(\.adaptyStackItemAxes, stackItemAxes.subtracting(.cell).union(stack.type.itemAxes))
                } else {
                    AdaptyUIWeightedView(
                        axis: .vertical,
                        mainAxisSizing: column.height == .hug ? .hug : .fill,
                        // The configuration has no cross-axis sizing yet; a column has
                        // always filled its width.
                        crossAxisSizing: .fill,
                        spacing: column.spacing,
                        items: column.items,
                        screenHolderBuilder: screenHolderBuilder
                    )
                }
            }
        case let .section(section, _):
            AdaptyUISectionView(
                section,
                screenHolderBuilder: screenHolderBuilder
            )
            .environment(\.adaptyStackItemAxes, stackItemAxes)
        case let .switch(`switch`, _):
            AdaptyUISwitchView(
                `switch`,
                screenHolderBuilder: screenHolderBuilder
            )
            .environment(\.adaptyStackItemAxes, stackItemAxes)
        case let .flex(flex, _):
            AdaptyUIFlexView(
                flex,
                screenHolderBuilder: screenHolderBuilder
            )
        case let .flexStack(flexStack, _):
            AdaptyUIFlexStackView(
                flexStack,
                screenHolderBuilder: screenHolderBuilder
            )
            .environment(\.adaptyStackItemAxes, stackItemAxes.subtracting(.cell).union(.flex))
        case let .toggle(toggle, _):
            AdaptyUIToggleView(toggle)
        case let .timer(timer, _):
            AdaptyUITimerView(timer)
        case let .pager(pager, _) where pager.cycleContent:
            AdaptyUILoopingPagerView(
                pager,
                screenHolderBuilder: screenHolderBuilder
            )
        case let .pager(pager, _):
            AdaptyUIPagerView(
                pager,
                screenHolderBuilder: screenHolderBuilder
            )
        case .screenHolder:
            screenHolderBuilder()
        case let .dateTimePicker(dateTimePicker, _):
            AdaptyUIDateTimePickerView(dateTimePicker)
        case let .wheelItemsPicker(wheelItemsPicker, _):
            AdaptyUIWheelItemsPickerView(wheelItemsPicker)
        case let .wheelRangePicker(wheelRangePicker, _):
            AdaptyUIWheelRangePickerView(wheelRangePicker)
        case let .textProgress(textProgress, _):
            AdaptyUITextProgressView(textProgress)
        case let .linearProgress(linearProgress, _):
            AdaptyUILinearProgressView(linearProgress)
        case let .radialProgress(radialProgress, _):
            AdaptyUIRadialProgressView(radialProgress)
        case let .custom(custom, props):
            AdaptyUICustomElementView(custom)
                .applyScrollAnchor(props?.focusId)
                .applyFocusId(props?.focusId)
        case let .unknown(value):
            AdaptyUIUnknownElementView(value: value)
        }
    }

    @ViewBuilder
    private func elementOrEmpty(_ content: VC.ElementIndex?) -> some View {
        if let content {
            AdaptyUIElementView(
                content,
                screenHolderBuilder: screenHolderBuilder
            )
        } else {
            Color.clear
                .frame(idealWidth: 0, idealHeight: 0)
        }
    }
}

@available(iOS 16.0, macOS 13.0, visionOS 1.0, *)
struct AdaptyUIElementView<ScreenHolderContent: View>: View {
    private let elementIndex: VC.ElementIndex
    /// See `AdaptyUIStackView`.
    private let stretchAxes: Axis.Set
    private let drawDecoratorBackground: Bool
    private let screenHolderBuilder: () -> ScreenHolderContent

    init(
        _ elementIndex: VC.ElementIndex,
        stretchAxes: Axis.Set = [],
        @ViewBuilder screenHolderBuilder: @escaping () -> ScreenHolderContent,
        drawDecoratorBackground: Bool = true
    ) {
        self.elementIndex = elementIndex
        self.stretchAxes = stretchAxes
        self.screenHolderBuilder = screenHolderBuilder
        self.drawDecoratorBackground = drawDecoratorBackground
    }

    @Environment(\.adaptyElementPool) private var elementPool
    @Environment(\.adaptyStackItemAxes) private var stackItemAxes
    @EnvironmentObject private var eventBus: AdaptyUIEventBus
    @EnvironmentObject private var navigatorViewModel: AdaptyUINavigatorViewModel
    @EnvironmentObject private var stateViewModel: AdaptyUIStateViewModel
    @Environment(\.adaptyScreenInstanceId) private var screenInstanceId: String?

    @State private var playAnimations: [VC.Animation] = []
    @State private var lastProcessedSequence: UInt = 0

    var body: some View {
        if let element = elementPool[safe: elementIndex] {
            AdaptyUIElementWithoutPropertiesView(
                element,
                index: elementIndex,
                stackItemAxes: stackItemAxes,
                stretchAxes: stretchAxes,
                playAnimations: $playAnimations,
                screenHolderBuilder: screenHolderBuilder
            )
            .animatableDecorator(
                element.properties?.decorator,
                play: $playAnimations,
                includeBackground: drawDecoratorBackground
            )
            .animatableProperties(
                element.properties,
                play: $playAnimations,
                blend: element.properties?.blend
            ) { blurRadius in
                ElementBackgroundModifier(
                    backgrounds: element.properties?.background,
                    screenHolderBuilder: screenHolderBuilder,
                    blurRadius: blurRadius
                )
                .concat(ElementOverlayModifier(
                    overlays: element.properties?.overlay,
                    screenHolderBuilder: screenHolderBuilder,
                    blurRadius: blurRadius
                ))
            }
            .padding(element.properties?.padding)
            .environment(\.adaptyStackItemAxes, [])
            .modifier(ElementInteractionEnabledModifier(element.properties?.interactionEnabled))
            .modifier(DebugOverlayModifier())
            .onAppear {
                // Arming path: only sticky lifecycle events should replay onto a
                // freshly-mounted element — a lingering `.custom` event was not
                // aimed at it (see consumePending(includeCustom:)).
                consumeAndProcessPendingEvents(properties: element.properties, includeCustom: false)
            }
            .onChange(of: eventBus.revision) { _ in
                // Live path: the element is already mounted; deliver everything
                // published since it last processed, custom events included.
                consumeAndProcessPendingEvents(properties: element.properties)
            }
            .onChange(of: elementIndex) { newIndex in
                // SwiftUI keeps this view's identity across section index swaps
                // (same structural position, same View type), so .onAppear doesn't
                // re-fire on the new content. Re-arm sticky lifecycle events for
                // the new subtree by replaying pending events against the new
                // element's properties. This is an arming path too, so custom
                // events published before the swap must not replay onto the new
                // subtree (SDK-1088 bottom-sheet overlay re-show).
                lastProcessedSequence = 0
                if let element = elementPool[safe: newIndex] {
                    consumeAndProcessPendingEvents(properties: element.properties, includeCustom: false)
                }
            }
        } else {
            AdaptyUIUnknownElementView(value: "missing_element_\(elementIndex)")
        }
    }

    private func consumeAndProcessPendingEvents(
        properties: VC.Element.Properties?,
        includeCustom: Bool = true
    ) {
        guard let properties,
              properties.eventHandlers.isNotEmpty else { return }

        let pending = eventBus.consumePending(
            afterSequence: lastProcessedSequence,
            screenInstanceId: screenInstanceId,
            currentTopScreenInstanceId: navigatorViewModel.currentScreenInstanceIfSingle?.id,
            includeCustom: includeCustom
        )

        for event in pending {
            processEvent(event, properties: properties)
        }

        if !includeCustom {
            // Arming: everything published so far was either replayed above
            // or is a custom event this element must never receive.
            lastProcessedSequence = eventBus.lastSequence
        } else if let last = pending.last {
            lastProcessedSequence = last.sequence
        }
    }

    private func processEvent(_ event: AdaptyUIEventBus.Event, properties: VC.Element.Properties) {
        var combinedAnimations: [VC.Animation] = []
        var firingHandlers: [VC.EventHandler] = []

        for eventHandler in properties.eventHandlers {
            guard shouldFireHandler(eventHandler, for: event) else { continue }
            firingHandlers.append(eventHandler)
            combinedAnimations.append(contentsOf: eventHandler.animations)
        }

        if firingHandlers.isNotEmpty {
            Log.ui.verbose("#EventBus# fire \(event.eventId) seq=\(event.sequence) element=\(elementIndex) handlers=\(firingHandlers.count)")
        }

        if !combinedAnimations.isEmpty {
            if playAnimations == combinedAnimations {
                // Same animations — reset first, defer re-set to next run loop
                playAnimations = []
                DispatchQueue.main.async {
                    playAnimations = combinedAnimations
                }
            } else {
                playAnimations = combinedAnimations
            }
        }

        for eventHandler in firingHandlers where eventHandler.onAnimationsFinish.isNotEmpty {
            scheduleAnimationsFinish(eventHandler)
        }
    }

    private func shouldFireHandler(
        _ handler: VC.EventHandler,
        for event: AdaptyUIEventBus.Event
    ) -> Bool {
        for trigger in handler.triggers {
            guard trigger.events.contains(event.eventId) else { continue }

            if let allowedTransitions = trigger.screenTransitions {
                guard let tid = event.transitionId,
                      allowedTransitions.contains(tid) else { continue }
            }

            let count = eventBus.fireCount(screenInstanceId: event.screenInstanceId, eventId: event.eventId)
            if let filter = trigger.filter {
                switch filter {
                case .first: guard count <= 1 else { continue }
                case .notFirst: guard count > 1 else { continue }
                }
            }

            return true
        }
        return false
    }

    private func scheduleAnimationsFinish(_ handler: VC.EventHandler) {
        // Infinite loops never finish
        let hasInfiniteLoop = handler.animations.contains {
            $0.timeline.playIndefinitely
        }
        guard !hasInfiniteLoop else { return }

        let totalDuration = handler.animations
            .map { animation -> TimeInterval in
                let tl = animation.timeline
                let baseDuration = tl.duration + tl.startDelay
                guard let loopMode = tl.loopMode else {
                    return baseDuration
                }
                let loopDuration: TimeInterval =
                    switch loopMode {
                    case .normal:
                        tl.duration + tl.loopDelay
                    case .pingPong:
                        tl.duration * 2 + tl.pingPongDelay
                    }
                return baseDuration + loopDuration * Double(tl.rawLoopCount)
            }
            .max() ?? 0

        let actions = handler.onAnimationsFinish
        guard let screenInstance = navigatorViewModel.currentScreenInstanceIfSingle else { return }

        if totalDuration > 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + totalDuration) { [weak stateViewModel] in
                stateViewModel?.execute(actions: actions, screen: screenInstance)
            }
        } else {
            stateViewModel.execute(actions: actions, screen: screenInstance)
        }
    }
}

#endif
