//
//  File.swift
//  Adapty
//
//  Created by Aleksey Goncharov on 12.11.2024.
//

#if canImport(UIKit)

import Adapty
import AdaptyUIBuilder
import SwiftUI
import UIKit

public extension AdaptyUI {
    @MainActor
    final class FlowConfiguration {
        public var id: String {
            flowViewModel.viewConfiguration.id
        }

        public var locale: String {
            flowViewModel.viewConfiguration.localizationId
        }

        public var isRightToLeft: Bool {
            flowViewModel.viewConfiguration.isRightToLeft
        }

        package let eventsHandler: AdaptyEventsHandler

        package let presentationViewModel: AdaptyUIPresentationViewModel
        package let stateViewModel: AdaptyUIStateViewModel
        package let actionHandler: AdaptyUIStateActionHandler
        package let flowViewModel: AdaptyUIFlowViewModel
        package let productsViewModel: AdaptyUIProductsViewModel
        package let tagResolverViewModel: AdaptyUITagResolverViewModel
        package let customElementsViewModel: AdaptyUICustomElementsViewModel
        package let timerViewModel: AdaptyUITimerViewModel
        package let screensViewModel: AdaptyUIScreensViewModel
        package let assetsViewModel: AdaptyUIAssetsViewModel
        package let flowViewIdentityBox: FlowViewIdentityBox

        private let logic: AdaptyUILogic

        fileprivate let logId: String
        fileprivate let observerModeResolver: AdaptyObserverModeResolver?
        fileprivate let tagResolver: AdaptyUITagResolver?
        fileprivate let timerResolver: AdaptyTimerResolver?
        fileprivate let assetsResolver: AdaptyUIAssetsResolver?
        fileprivate let customElementsResolver: (any AdaptyUICustomElementsResolver)?
        fileprivate let systemRequestsHandler: AdaptyUISystemRequestsHandler?

        private var appeared = false
        private var legacyAutoNotified = Set<String>()
        private let profileUpdatesTask: Task<Void, Never>

        package init(
            logId: String,
            flow: AdaptyFlow,
            flowLayoutVariant: AdaptyFlow.LayoutVariant,
            viewConfiguration: AdaptyUIConfiguration,
            products: [AdaptyPaywallProduct]?,
            productsPrefetch: Task<[AdaptyPaywallProduct], any Error>?,
            observerModeResolver: AdaptyObserverModeResolver?,
            tagResolver: AdaptyUITagResolver?,
            timerResolver: AdaptyTimerResolver?,
            assetsResolver: AdaptyUIAssetsResolver?,
            customElementsResolver: (any AdaptyUICustomElementsResolver)?,
            systemRequestsHandler: AdaptyUISystemRequestsHandler? = nil,
            startPayload: [String: any Sendable]? = nil
        ) {
            Log.ui.verbose("#\(logId)# init products: \(products?.count ?? 0), observerModeResolver: \(observerModeResolver != nil)")

            if AdaptyUI.isObserverModeEnabled, observerModeResolver == nil {
                Log.ui.warn("In order to handle purchases in Observer Mode enabled, provide the observerModeResolver!")
            } else if !AdaptyUI.isObserverModeEnabled, observerModeResolver != nil {
                Log.ui.warn("You should not pass observerModeResolver if you're using Adapty in Full Mode")
            }

            self.logId = logId
            self.observerModeResolver = observerModeResolver
            self.tagResolver = tagResolver
            self.timerResolver = timerResolver
            self.assetsResolver = assetsResolver
            self.customElementsResolver = customElementsResolver
            self.systemRequestsHandler = systemRequestsHandler

            let flowViewIdentityBox = FlowViewIdentityBox()
            self.flowViewIdentityBox = flowViewIdentityBox

            eventsHandler = AdaptyEventsHandler(logId: logId)
            logic = AdaptyUILogic(
                logId: logId,
                flow: flow,
                flowLayoutVariant: flowLayoutVariant,
                events: eventsHandler,
                observerModeResolver: observerModeResolver,
                productsPrefetch: productsPrefetch
            )
            presentationViewModel = AdaptyUIPresentationViewModel(logId: logId, logic: logic)
            tagResolverViewModel = AdaptyUITagResolverViewModel(tagResolver: tagResolver)
            customElementsViewModel = AdaptyUICustomElementsViewModel(customElementsResolver: customElementsResolver)
            flowViewModel = AdaptyUIFlowViewModel(
                logId: logId,
                logic: logic,
                viewConfiguration: viewConfiguration
            )
            productsViewModel = AdaptyUIProductsViewModel(
                logId: logId,
                logic: logic,
                presentationViewModel: presentationViewModel,
                flowViewModel: flowViewModel,
                products: products
            )
            screensViewModel = AdaptyUIScreensViewModel(
                logId: logId,
                viewConfiguration: viewConfiguration
            )
            actionHandler = AdaptyUIStateActionHandler(
                productsViewModel: productsViewModel,
                screensViewModel: screensViewModel,
                flowViewModel: flowViewModel,
                logic: logic
            )
            let stateHolder = AdaptyUIStateHolder(
                logId: logId,
                actionHandler: actionHandler,
                viewConfiguration: viewConfiguration,
                profile: Adapty.profileLatest?.asUIBuilderProfile(),
                isInspectable: false
            )
            profileUpdatesTask = Task { [weak stateHolder] in
                for await profile in Adapty.profileUpdates {
                    guard let stateHolder else { return }
                    stateHolder.updateProfile(profile.asUIBuilderProfile())
                }
            }
            stateViewModel = AdaptyUIStateViewModel(
                logId: logId,
                logic: logic,
                stateHolder: stateHolder
            )
            actionHandler.stateViewModel = stateViewModel
            let timerViewModel = AdaptyUITimerViewModel(
                logId: logId,
                timerResolver: timerResolver ?? AdaptyUIDefaultTimerResolver(),
                stateViewModel: stateViewModel,
                flowViewModel: flowViewModel,
                productsViewModel: productsViewModel,
                screensViewModel: screensViewModel
            )
            self.timerViewModel = timerViewModel
            actionHandler.timerViewModel = timerViewModel
            timerViewModel.callbackHandler = actionHandler
            actionHandler.systemRequestsHandler = systemRequestsHandler
            assetsViewModel = AdaptyUIAssetsViewModel(
                logId: logId,
                assetsResolver: assetsResolver ?? AdaptyUIDefaultAssetsResolver(),
                stateHolder: stateHolder
            )
            actionHandler.assetsViewModel = assetsViewModel
            actionHandler.tagResolverViewModel = tagResolverViewModel

            productsViewModel.onProductsLoaded = { [weak self, weak stateHolder] resolvers in
                let constants = resolvers.compactMap { $0 as? AdaptyPaywallProduct }.asUIBuilderFlowProducts()
                stateHolder?.setProducts(constants)
                self?.tryEmitLegacyAutoSelect()
            }

            stateHolder.start(startPayload: startPayload)

            if let products, !products.isEmpty {
                stateHolder.setProducts(products.asUIBuilderFlowProducts())
            }

            productsViewModel.loadProductsIfNeeded()
        }

        deinit {
            profileUpdatesTask.cancel()
        }

        func reportOnAppear() {
            appeared = true
            tryEmitLegacyAutoSelect()
            presentationViewModel.viewDidAppear()
            flowViewModel.logShowFlow()
            timerViewModel.resumeTimers()
        }

        /// Emits the legacy default-product selection (`didSelectProduct`) once per
        /// product group — but only after the view has appeared (so the event listeners
        /// are already attached) and the products have been resolved. Mirrors the pre-v4
        /// behavior where the auto-selection was reported natively at render time, and
        /// avoids losing the event when products finish loading before the listeners are
        /// wired up in `viewDidLoad` / SwiftUI `body`.
        private func tryEmitLegacyAutoSelect() {
            guard appeared else { return }

            guard let legacySelected = flowViewModel.viewConfiguration.legacySelectedProducts,
                  !legacySelected.isEmpty else { return }

            for (groupId, productId) in legacySelected {
                guard !legacyAutoNotified.contains(groupId) else { continue }
                guard let product = productsViewModel.productInfo(by: productId) else { continue }
                legacyAutoNotified.insert(groupId)
                logic.reportDidSelectProduct(product)
            }
        }

        func reportOnDisappear() {
            presentationViewModel.viewDidDisappear()
            timerViewModel.pauseTimers()
        }

        /// Sends a message from the app to the script of this flow.
        ///
        /// The script receives it in `handleSDKEvent` as an SDK event named
        /// `applicationMsg` and decides what to do with it — set a variable, fire flow
        /// events, anything else. Unlike a message from a custom element, this
        /// one carries neither a screen instance nor an element identity, so a
        /// script that needs to reach a specific screen has to name it itself;
        /// `SDK.sendEvents` without an `instanceId` reaches every navigator.
        ///
        /// Arguments cross into JavaScript as JSON: a string and a boolean stay
        /// themselves, every number becomes a JS number, `nil` and `NSNull`
        /// become `null`, arrays and nested dictionaries are carried through,
        /// and a value of any other type becomes `null`.
        ///
        /// Delivery does not depend on the flow being on screen: the script
        /// runs from the moment this configuration is created.
        public func sendAppMessage(_ arguments: [String: any Sendable]) {
            stateViewModel.sendAppMessage(arguments)
        }

        /// Same as ``sendAppMessage(_:)``, with the message id chosen by the
        /// caller: cross-platform SDKs pass the id their wrapper generated.
        package func sendAppMessage(id: String, _ arguments: [String: any Sendable]) {
            stateViewModel.sendAppMessage(id: id, arguments)
        }

        /// Resets the transient runtime state so this configuration can be
        /// presented again as a fresh flow. Intended for cross-platform SDKs
        /// that reuse a cached `FlowConfiguration`; otherwise prefer creating
        /// a new one.
        ///
        /// - Parameter startPayload: replaces the payload the flow script gets
        ///   in `SDKEnv.startPayload`; `nil` keeps the current one.
        public func prepareForReuse(startPayload: [String: any Sendable]? = nil) {
            Log.ui.verbose("#\(logId)# prepareForReuse")
            appeared = false
            legacyAutoNotified.removeAll()
            screensViewModel.prepareForReuse()
            productsViewModel.prepareForReuse()
            assetsViewModel.prepareForReuse()
            presentationViewModel.prepareForReuse()
            timerViewModel.prepareForReuse()
            stateViewModel.prepareForReuse(startPayload: startPayload)
            flowViewModel.prepareForReuse()
        }
    }
}

#endif
