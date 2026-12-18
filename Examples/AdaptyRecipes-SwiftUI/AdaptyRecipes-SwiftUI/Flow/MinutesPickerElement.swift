//
//  MinutesPickerElement.swift
//  AdaptyRecipes-SwiftUI
//
//  A native picker that the app draws inside a flow screen.
//

import Adapty
import AdaptyUI
import AdaptyUIBuilder
import SwiftUI

/// Gives the flow the native views for its custom elements.
/// For an unknown type it returns `nil`, and the flow shows the fallback from the builder.
@MainActor
final class DemoElementsResolver: AdaptyUICustomElementsResolver {
    let log: ExchangeLog
    /// Hears every value of the wheel. Weak: the store owns the SDK client, which keeps this resolver.
    weak var store: DemoStore?

    init(log: ExchangeLog) {
        self.log = log
    }

    func view(
        forType type: String,
        id: String,
        context: AdaptyUICustomElementContext
    ) -> AnyView? {
        switch type {
        case FlowContract.MinutesPicker.elementType:
            AnyView(MinutesPickerElement(log: log, context: context) { [weak store] in store?.minutesPicked($0) })
        default:
            nil
        }
    }
}

struct MinutesPickerElement: View {
    let log: ExchangeLog
    let context: AdaptyUICustomElementContext
    /// Tells the app each value the element sends to the flow: see `DemoStore.minutesPicked`.
    let onSend: @MainActor (Int) -> Void
    private let start: MinutesPickerStart

    @State private var minutes: Int

    init(log: ExchangeLog, context: AdaptyUICustomElementContext, onSend: @escaping @MainActor (Int) -> Void) {
        self.log = log
        self.context = context
        self.onSend = onSend
        start = MinutesPickerStart(flowValue: context.variableValue(Double.self, byKey: FlowContract.MinutesPicker.value))
        _minutes = State(initialValue: start.minutes)
    }

    var body: some View {
        Picker(LocalizedText(en: "Minutes", zh: "分钟").value, selection: $minutes) {
            ForEach(FlowContract.MinutesPicker.options, id: \.self) { option in
                Text(LocalizedText(en: "\(option) min", zh: "\(option) 分钟"))
                    .font(.title2.weight(.semibold))
                    .tag(option)
            }
        }
        .pickerStyle(.wheel)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { if start.sendsOnAppear { send(minutes) } }
        .onChange(of: minutes) { send($0) }
    }

    /// A wheel reports a new value only once it stops, so this can come after the user has already tapped on.
    private func send(_ minutes: Int) {
        let message = [FlowContract.MinutesPicker.value: minutes]
        context.sendMessage(message)
        log.add(.toFlow, FlowContract.MinutesPicker.elementType, message, coalesce: true)
        onSend(minutes)
    }
}

/// Where the picker starts.
struct MinutesPickerStart: Equatable {
    let minutes: Int
    let sendsOnAppear: Bool

    /// Starts from the flow's value when it has one, so going back to the screen keeps the choice.
    init(flowValue: Double?) {
        guard let flowValue else {
            minutes = FlowContract.MinutesPicker.initial
            sendsOnAppear = true
            return
        }
        let options = FlowContract.MinutesPicker.options
        minutes = options.min { abs(Double($0) - flowValue) < abs(Double($1) - flowValue) } ?? FlowContract.MinutesPicker.initial
        // A value the wheel cannot show is replaced, so the flow and the wheel agree.
        sendsOnAppear = Double(minutes) != flowValue
    }
}
