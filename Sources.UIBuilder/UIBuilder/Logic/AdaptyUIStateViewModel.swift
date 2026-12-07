//
//  AdaptyUIStateViewModel.swift
//  Adapty
//
//  Created by Alexey Goncharov on 12/17/25.
//

#if canImport(UIKit)

import Combine
import Foundation
import SwiftUI

@MainActor
package final class AdaptyUIStateViewModel: ObservableObject {
    let logId: String
    let stateHolder: AdaptyUIStateHolder

    package var viewConfiguration: VC { stateHolder.current.configuration }
    package let logic: any AdaptyUIBuilderLogic

    private var cancellables = Set<AnyCancellable>()

    /// Monotonic counter of flow state updates.
    ///
    /// Values read through the custom element context are read lazily from the
    /// state, so a context built from the same models and the same element is
    /// indistinguishable from the previous one. SwiftUI compares the app view
    /// built around it, finds it unchanged and never re-evaluates its body.
    /// Carrying this counter in the context is what makes an update visible.
    private(set) var stateRevision: UInt = 0

    @Published private(set) var focusedId: String?

    /// Set by the state action handler to run `on_focus_change` for a focus move.
    var onFocusChange: ((_ oldFocusId: String?, _ newFocusId: String?) -> Void)?
    var isAutoScrollingToFocus = false
    @Published var scrollCommand: ScrollCommand?
    @Published var alertDialog: AlertDialogState?

    struct AlertDialogState {
        let params: VS.ShowAlertDialogParameters
    }

    struct ScrollCommand: Equatable {
        let id = UUID()
        let instanceId: String
        let kind: VS.ScrollKind
        let value: VS.ScrollValue
    }

    package init(
        logId: String,
        logic: AdaptyUIBuilderLogic,
        stateHolder: AdaptyUIStateHolder
    ) {
        self.logId = logId
        self.logic = logic
        self.stateHolder = stateHolder

        stateHolder.objectWillChange
            .sink { [weak self] _ in
                self?.stateRevision &+= 1
                self?.objectWillChange.send()
            }
            .store(in: &cancellables)
    }

    func handle(url: URL, screen: VS.ScreenInstance?) -> Bool {
        do {
            let action = try VC.Action(url: url)

            if let screen {
                execute(actions: [action], screen: screen)
            } else {
                Log.ui.warn("#\(logId)# cant handle action url because there is no current screen!")
            }
            return true
        } catch {
            Log.ui.error("#\(logId)# handle action url error: \(error)")
            return false
        }
    }

    func execute(actions: [VC.Action], params: [String: any JSValueConvertable]? = nil, screen: VS.ScreenInstance) {
        do {
            try stateHolder.current.execute(actions: actions, params: params, screenInstance: screen)
        } catch {
            Log.ui.error("#\(logId)# execute actions error: \(error)")
        }
    }

    /// The only way to move the focus: every move, whoever starts it, reports
    /// the id it leaves and the id it lands on.
    func changeFocus(to id: String?) {
        guard id != focusedId else { return }
        let oldFocusId = focusedId
        focusedId = id
        onFocusChange?(oldFocusId, id)
    }

    func fireFocusChangeActions(
        oldFocusId: String?,
        newFocusId: String?,
        actions: [VC.Action],
        screen: VS.ScreenInstance
    ) {
        var additionalParams: [String: any JSValueConvertable] = [:]
        if let newFocusId {
            additionalParams["focusId"] = newFocusId
        }
        if let oldFocusId {
            additionalParams["oldFocusId"] = oldFocusId
        }

        execute(
            actions: actions,
            params: additionalParams.isEmpty ? nil : additionalParams,
            screen: screen
        )
    }

    func setScrollProgress(
        _ progress: Double,
        variable: VC.Variable,
        screen: VS.ScreenInstance
    ) {
        do {
            try stateHolder.current.setValue(
                variable: variable,
                value: progress,
                screenInstance: screen
            )
        } catch {
            Log.ui.error("#\(logId)# setScrollProgress error: \(error)")
        }
    }

    func setPageIndex(
        _ index: Int,
        variable: VC.Variable,
        screen: VS.ScreenInstance
    ) {
        do {
            try stateHolder.current.setValue(
                variable: variable,
                value: Int32(index),
                screenInstance: screen
            )
        } catch {
            Log.ui.error("#\(logId)# setPageIndex error: \(error)")
        }
    }

    func getValue<T: JSValueRepresentable & JSValueConvertable>(
        _ variable: VC.Variable,
        defaultValue: T,
        screen: VS.ScreenInstance
    ) -> T {
        do {
            guard let value = try stateHolder.current.getValue(
                T.self,
                variable: variable,
                screenInstance: screen
            ) else { return defaultValue }

            guard let value = value as? Double,
                  !value.isFinite
            else { return value }

            Log.ui.error("#\(logId)# getValue result is not finite: \(value)")
            return defaultValue

        } catch {
            Log.ui.error("#\(logId)# getValue error: \(error)")
            return defaultValue
        }
    }

    func getTagValue(
        _ variable: VC.Variable,
        converter: AdaptyUITagValueConverter?,
        defaultValue: String,
        screen: VS.ScreenInstance
    ) -> String {
        do {
            let value = try stateHolder.current.getTagValue(
                variable: variable,
                screenInstance: screen,
                converter: converter
            )
            return value ?? defaultValue
        } catch {
            Log.ui.error("#\(logId)# getValue error: \(error)")
            return defaultValue
        }
    }

    var onAlertDialogResponse: ((String?, VS.ScreenInstance?) -> Void)?

    func showAlertDialog(params: VS.ShowAlertDialogParameters) {
        guard alertDialog == nil else {
            Log.ui.error("#\(logId)# showAlertDialog ignored: alert already presenting")
            return
        }
        alertDialog = AlertDialogState(params: params)
    }

    /// Sends a message from the app itself to the flow, outside any element.
    ///
    /// The script receives it as an SDK event named `applicationMsg`, without a screen
    /// instance and without an element identity: nothing on the app side of the
    /// call names either of them.
    package func sendAppMessage(id: String? = nil, _ arguments: [String: any Sendable]) {
        do {
            let message = try VS.AppMessage(id: id ?? Log.stamp, payload: arguments)
            try stateHolder.current.send(message: message)
        } catch {
            Log.ui.error("#\(logId)# sendAppMessage error: \(error)")
        }
    }

    /// Tells the flow script that the user profile has changed.
    ///
    /// The script receives it as an SDK event named `profileDidChange`.
    package func sendProfileDidChange(id: String? = nil) {
        stateHolder.current.sendSDKEvent(.profileDidChange(id: id ?? Log.stamp))
    }

    package func prepareForReuse() {
        Log.ui.verbose("#\(logId)# prepareForReuse")
        stateHolder.prepareForReuse()
    }

    func createBinding<T: JSValueRepresentable & JSValueConvertable>(
        _ variable: VC.Variable,
        defaultValue: T,
        screen: VS.ScreenInstance
    ) -> Binding<T> {
        Binding(
            get: { [weak self] in
                guard let self else { return defaultValue }
                return getValue(variable, defaultValue: defaultValue, screen: screen)
            },
            set: { [weak self] value in
                guard let self else { return }

                do {
                    try stateHolder.current.setValue(
                        variable: variable,
                        value: value,
                        screenInstance: screen
                    )
                } catch {
                    Log.ui.error("#\(logId)# setValue error: \(error)")
                }
            }
        )
    }
}

#endif
