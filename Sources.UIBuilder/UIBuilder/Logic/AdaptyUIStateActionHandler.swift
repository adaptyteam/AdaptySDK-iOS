//
//  AdaptyUIStateActionHandler.swift
//  Adapty
//
//  Created by Alexey Goncharov on 12/18/25.
//

#if canImport(UIKit)

import Combine
import Foundation
import SwiftUI

@MainActor
package final class AdaptyUIStateHolder: ObservableObject {
    private(set) var current: AdaptyUIState
    let profileCache: AdaptyUIState.ProfileCache

    private let logId: String
    private let actionHandler: AdaptyUIStateActionHandler
    private let isInspectable: Bool
    private var cancellables = Set<AnyCancellable>()
    private var lastProducts: [VC.FlowConstants.ProductConstants]?
    private var lastStartPayload: [String: any Sendable]?

    package init(
        logId: String,
        actionHandler: AdaptyUIStateActionHandler,
        viewConfiguration: VC,
        profile: VC.ProfileVariables?,
        isInspectable: Bool
    ) {
        self.logId = logId
        self.actionHandler = actionHandler
        self.isInspectable = isInspectable
        self.profileCache = .init(profile)
        self.current = AdaptyUIState(
            name: "AdaptyJSState_[\(logId)]",
            configuration: viewConfiguration,
            profileCache: profileCache,
            actionHandler: actionHandler,
            isInspectable: isInspectable
        )

        actionHandler.registerState(self)
        subscribeToCurrent()
    }

    private func subscribeToCurrent() {
        current.objectWillChange
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
            .store(in: &cancellables)
    }

    package func start(startPayload: [String: any Sendable]? = nil) {
        self.lastStartPayload = startPayload
        current.startOnce(startPayload: startPayload)
    }

    /// Caches the new profile variables; on a change redraws
    /// the flow and sends `profileDidChange` to its script.
    package func updateProfile(_ profile: VC.ProfileVariables) {
        guard profileCache.update(profile) else {
            Log.ui.verbose("#\(logId)# profile unchanged")
            return
        }
        Log.ui.verbose("#\(logId)# profile updated, virtual currencies: \(profile.virtualCurrencies.sortedLogDescription)")
        current.sendSDKEvent(.profileDidChange(id: Log.stamp))
        // Redraw every element of the flow: virtual currency tags are read on render,
        // and a flow without `handleSDKEvent` gets no redraw from the event above.
        objectWillChange.send()
    }

    package func setProducts(_ products: [VC.FlowConstants.ProductConstants]) {
        lastProducts = products
        current.setProductsConstants(eveentId: logId + ".set", products)
    }

    package func prepareForReuse(startPayload: [String: any Sendable]? = nil) {
        Log.ui.verbose("#\(logId)# prepareForReuse")
        if let startPayload { self.lastStartPayload = startPayload }
        actionHandler.clearPendingCallbacks()
        cancellables.removeAll()
        current = AdaptyUIState(
            name: "AdaptyJSState_[\(logId)]",
            configuration: current.configuration,
            profileCache: profileCache,
            actionHandler: actionHandler,
            isInspectable: isInspectable
        )
        subscribeToCurrent()
        current.startOnce(startPayload: self.lastStartPayload)
        objectWillChange.send()
        if let lastProducts {
            current.setProductsConstants(eveentId: logId + ".prepareForReuse", lastProducts)
        }
    }
}

@MainActor
package final class AdaptyUIStateActionHandler: AdaptyUIActionHandler, AdaptyUITimerCallbackHandler {
    private let productsViewModel: AdaptyUIProductsViewModel
    private let screensViewModel: AdaptyUIScreensViewModel
    private let flowViewModel: AdaptyUIFlowViewModel

    private let logic: AdaptyUIBuilderLogic
    private weak var stateHolder: AdaptyUIStateHolder?

    package weak var stateViewModel: AdaptyUIStateViewModel? {
        didSet {
            stateViewModel?.onAlertDialogResponse = { [weak self] actionId, screenInstance in
                self?.handleAlertDialogResponse(actionId: actionId, screenInstance: screenInstance)
            }
            stateViewModel?.onFocusChange = { [weak self] oldFocusId, newFocusId in
                self?.fireFocusChange(oldFocusId: oldFocusId, newFocusId: newFocusId)
            }
        }
    }

    package weak var timerViewModel: AdaptyUITimerViewModel?
    package weak var assetsViewModel: AdaptyUIAssetsViewModel?
    package weak var tagResolverViewModel: AdaptyUITagResolverViewModel?

    package var systemRequestsHandler: AdaptyUISystemRequestsHandler?

    private nonisolated(unsafe) var pendingAlertDialogCallback: VS.JSAction?
    private nonisolated(unsafe) var pendingPermissionCallback: VS.JSAction?
    private nonisolated(unsafe) var pendingTimerCallbacks: [String: VS.JSAction] = [:]
    private nonisolated(unsafe) var pendingPurchaseCallbacks: [String: VS.JSAction] = [:]
    private nonisolated(unsafe) var pendingRestoreCallbacks: [String: VS.JSAction] = [:]

    package init(
        productsViewModel: AdaptyUIProductsViewModel,
        screensViewModel: AdaptyUIScreensViewModel,
        flowViewModel: AdaptyUIFlowViewModel,
        logic: AdaptyUIBuilderLogic
    ) {
        self.productsViewModel = productsViewModel
        self.screensViewModel = screensViewModel
        self.flowViewModel = flowViewModel
        self.logic = logic
    }

    func registerState(_ stateHolder: AdaptyUIStateHolder) {
        self.stateHolder = stateHolder
        screensViewModel.executeActions = { [weak stateHolder] actions, screen in
            try? stateHolder?.current.execute(actions: actions, screenInstance: screen)
        }
        screensViewModel.reportError = { [weak self] error in
            self?.logic.reportDidReceiveError(error)
        }
    }

    nonisolated func jsException(_ message: String) {
        Task { @MainActor [weak self] in
            self?.logic.reportDidReceiveError(.jsException(message))
        }
    }

    nonisolated func openUrl(
        url: URL,
        openIn: VC.Action.WebOpenInParameter
    ) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            if case .browserInApp = openIn, !url.isWebLink {
                self.logic.reportDidReceiveError(.unsupportedURLScheme(url.absoluteString))
                return
            }
            self.logic.reportDidPerformAction(.openURL(url: url, in: openIn.toWebPresentation))
        }
    }

    private func plainText(stringId: String) -> String? {
        guard let assetsViewModel, let stateViewModel, let tagResolverViewModel else { return nil }
        return assetsViewModel.plainText(
            stringId,
            screen: screensViewModel.topmostScreenInstance ?? AdaptyUIScreenInstanceKey.defaultValue,
            stateViewModel: stateViewModel,
            customTagResolver: tagResolverViewModel,
            showsDebugPlaceholders: false // a placeholder would make a URL out of `<tag:…>`
        )
    }

    nonisolated func openUrl(
        stringId: String,
        openIn: VC.Action.WebOpenInParameter
    ) {
        Task { @MainActor [weak self] in
            guard
                let str = self?.plainText(stringId: stringId),
                let url = URL(string: str)
            else {
                self?.logic.reportDidReceiveError(.invalidActionURL(stringId))
                return
            }

            if case .browserInApp = openIn, !url.isWebLink {
                self?.logic.reportDidReceiveError(.unsupportedURLScheme(url.absoluteString))
                return
            }

            self?.logic.reportDidPerformAction(.openURL(url: url, in: openIn.toWebPresentation))
        }
    }

    nonisolated func userCustomAction(id: String, arguments: [String: any Sendable]?) {
        Task { @MainActor [weak self] in
            self?.logic.reportDidPerformAction(.custom(id: id, arguments: arguments))
        }
    }

    nonisolated func purchaseProduct(
        productId: String,
        service: VC.Action.PaymentService,
        callback: VS.JSAction?
    ) {
        let token = UUID().uuidString

        if let callback {
            pendingPurchaseCallbacks[token] = callback
        }

        Task { @MainActor [weak self] in
            guard let self else { return }
            self.stateHolder?.current.sendSDKEvent(.willPurchase(id: token ,productId: productId))

            self.productsViewModel.purchaseProduct(
                id: productId,
                service: service,
                onFinish: { [weak self] result in
                    guard let self else { return }

                    self.stateHolder?.current.sendSDKEvent(.didPurchase(id: token, productId: productId, result: result))

                    guard let callback = self.pendingPurchaseCallbacks.removeValue(forKey: token) else { return }

                    do {
                        try self.stateHolder?.current.execute(
                            action: callback,
                            response: VS.PurchaseResponse(productId: productId, result: result)
                        )
                    } catch {
                        Log.ui.error("purchase callback error: \(error)")
                    }
                }
            )
        }
    }

    nonisolated func restorePurchases(callback: VS.JSAction?) {
        let token = UUID().uuidString

        if let callback { pendingRestoreCallbacks[token] = callback }

        Task { @MainActor [weak self] in
            guard let self else { return }
            self.stateHolder?.current.sendSDKEvent(.willRestorePurchases(id: token))

            self.productsViewModel.restorePurchases(
                onFinish: { [weak self] result in
                    guard let self else { return }

                    self.stateHolder?.current.sendSDKEvent(.didRestorePurchases(id: token, result: result))

                    guard let callback = self.pendingRestoreCallbacks.removeValue(forKey: token) else { return }

                    do {
                        try self.stateHolder?.current.execute(
                            action: callback,
                            response: VS.RestorePurchasesResponse(result: result)
                        )
                    } catch {
                        Log.ui.error("restore callback error: \(error)")
                    }
                }
            )
        }
    }

    nonisolated func closeAll() {
        Task { @MainActor [weak self] in
            self?.logic.reportDidPerformAction(.close)
        }
    }

    nonisolated func selectProduct(
        productId: String
    ) {
        Task { @MainActor [weak self] in
            self?.productsViewModel.selectProduct(id: productId)
        }
    }

    nonisolated func openScreen(
        instance: VS.ScreenInstance,
        transitionId: String
    ) {
        Task { @MainActor [weak self] in
            self?.screensViewModel.present(
                screen: instance,
                transitionId: transitionId,
                completion: nil
            )
        }
    }

    nonisolated func closeScreen(
        navigatorId: String,
        transitionId: String
    ) {
        Task { @MainActor [weak self] in
            self?.screensViewModel.dismiss(
                navigatorId: navigatorId,
                transitionId: transitionId,
                completion: nil
            )
        }
    }

    nonisolated func changeFocus(
        id: String?
    ) {
        Task { @MainActor [weak self] in
            self?.stateViewModel?.changeFocus(to: id)
        }
    }

    /// Runs `on_focus_change` on the top screen of every navigator.
    private func fireFocusChange(oldFocusId: String?, newFocusId: String?) {
        guard let stateViewModel else { return }
        for navigatorVM in screensViewModel.navigatorsViewModels {
            guard
                let screen = navigatorVM.screens.last,
                let actions = screen.configuration.screenActions.onFocusChange
                ?? navigatorVM.navigator.defaultScreenActions.onFocusChange,
                !actions.isEmpty
            else { continue }

            stateViewModel.fireFocusChangeActions(
                oldFocusId: oldFocusId,
                newFocusId: newFocusId,
                actions: actions,
                screen: screen.instance
            )
        }
    }

    nonisolated func setTimer(
        id: String,
        endAt: Date,
        callback: VS.JSAction?
    ) {
        if let callback { pendingTimerCallbacks[id] = callback }
        Task { @MainActor [weak self] in
            guard let self else { return }
            let cb = self.pendingTimerCallbacks.removeValue(forKey: id)
            self.timerViewModel?.setEndDate(id: id, date: endAt, callback: cb)
        }
    }

    nonisolated func setTimer(
        id: String,
        duration: TimeInterval,
        behavior: VS.SetTimerBehavior,
        callback: VS.JSAction?
    ) {
        if let callback { pendingTimerCallbacks[id] = callback }
        Task { @MainActor [weak self] in
            guard let self else { return }
            let cb = self.pendingTimerCallbacks.removeValue(forKey: id)
            self.timerViewModel?.setDuration(id: id, duration: duration, behavior: behavior, callback: cb)
        }
    }

    nonisolated func moveScroll(
        instanceId: String,
        kind: VS.ScrollKind,
        value: VS.ScrollValue
    ) {
        Task { @MainActor [weak self] in
            self?.stateViewModel?.scrollCommand = .init(instanceId: instanceId, kind: kind, value: value)
        }
    }

    nonisolated func showAlertDialog(
        params: VS.ShowAlertDialogParameters,
        callback: VS.JSAction?
    ) {
        pendingAlertDialogCallback = callback
        Task { @MainActor [weak self] in
            self?.stateViewModel?.showAlertDialog(params: params)
        }
    }

    package func clearPendingCallbacks() {
        pendingAlertDialogCallback = nil
        pendingPermissionCallback = nil
        pendingTimerCallbacks.removeAll()
        pendingPurchaseCallbacks.removeAll()
        pendingRestoreCallbacks.removeAll()
    }

    func handleAlertDialogResponse(actionId: String?, screenInstance: VS.ScreenInstance?) {
        let callback = pendingAlertDialogCallback
        pendingAlertDialogCallback = nil

        guard let callback, screenInstance != nil else { return }
        let response = VS.ShowAlertDialogResponse(actionId: actionId)
        do {
            try stateHolder?.current.execute(action: callback, response: response)
        } catch {
            Log.ui.error("alertDialog callback error: \(error)")
        }
    }

    func handleTimerCallback(timerId: String, callback: VS.JSAction) {
        guard screensViewModel.topmostScreenInstance != nil else { return }
        let response = VS.TimerResponse(timerId: timerId)
        do {
            try stateHolder?.current.execute(action: callback, response: response)
        } catch {
            Log.ui.error("timer callback error: \(error)")
        }
    }

    nonisolated func showAppRate() {
        Task { @MainActor [weak self] in
            await self?.systemRequestsHandler?.handleAppReviewRequest()
        }
    }

    nonisolated func showRequestPermission(params: VS.ShowRequestPermissionParameters, callback: VS.JSAction?) {
        pendingPermissionCallback = callback
        Task { @MainActor [weak self] in
            guard let self, let handler = self.systemRequestsHandler else { return }

            let permission = AdaptyUIPermission(jsString: params.permission ?? "custom")
            let result = await handler.handlePermission(permission, withCustomArgs: params.customArgs)

            let callback = self.pendingPermissionCallback
            self.pendingPermissionCallback = nil

            guard let callback, self.screensViewModel.topmostScreenInstance != nil else { return }

            let response = VS.ShowRequestPermissionResponse(
                request: params,
                result: result.isGranted,
                detailResult: result.detail
            )

            do {
                try self.stateHolder?.current.execute(
                    action: callback,
                    response: response
                )
            } catch {
                Log.ui.error("showRequestPermission callback error: \(error)")
            }
        }
    }

    nonisolated func sendEvents(instanceId: String?, eventIds: [String]) {
        Task { @MainActor [weak self] in
            guard let self else { return }

            for eventIdStr in eventIds {
                let eventId = VC.EventHandler.EventId.custom(eventIdStr)

                if let instanceId {
                    for navigatorVM in self.screensViewModel.navigatorsViewModels {
                        if navigatorVM.currentScreenInstanceIfSingle?.id == instanceId {
                            navigatorVM.eventBus.publish(
                                eventId: eventId,
                                transitionId: nil,
                                screenInstanceId: instanceId
                            )
                        }
                    }
                } else {
                    for navigatorVM in self.screensViewModel.navigatorsViewModels {
                        navigatorVM.eventBus.publish(
                            eventId: eventId,
                            transitionId: nil,
                            screenInstanceId: nil
                        )
                    }
                }
            }
        }
    }

    nonisolated func sendAnalyticsEvent(_ event: VS.AnalyticEvent) {
        Task { @MainActor [weak self] in
            if event.isBackend, let self {
                self.logic.reportBackendAnalyticEvent(event, sessionId: self.flowViewModel.sessionId)
            }

            if event.isCustomer {
                self?.logic.reportCustomerAnalyticEvent(
                    name: event.name,
                    params: event.params(with: [.name, .instanceId])
                )
            }
        }
    }
}

#endif
