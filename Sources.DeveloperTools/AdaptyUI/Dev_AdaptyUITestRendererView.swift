//
//  Dev_AdaptyUIRendererView.swift
//  AdaptyDeveloperTools
//
//  Created by Aleksei Valiano on 24.09.2025.
//

#if canImport(UIKit)
import AdaptyUI
import AdaptyUIBuilder
import SwiftUI

public extension AdaptyUI {
    @MainActor
    final class Dev_GalleryPreviewConfiguration: ObservableObject {
        package let eventsHandler: AdaptyUIEventsHandler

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

        private let logic: AdaptyUIBuilderLogic

        fileprivate let logId: String
        fileprivate let observerModeResolver: AdaptyObserverModeResolver?
        fileprivate let tagResolver: AdaptyUITagResolver?
        fileprivate let timerResolver: AdaptyTimerResolver?
        fileprivate let assetsResolver: AdaptyUIAssetsResolver?
        fileprivate let customElementsResolver: (any AdaptyUICustomElementsResolver)?

        package init(
            logId: String,
            viewConfiguration: AdaptyUIConfiguration,
            previewProducts: [Dev_PreviewProduct],
            observerModeResolver: AdaptyObserverModeResolver?,
            tagResolver: AdaptyUITagResolver?,
            timerResolver: AdaptyTimerResolver?,
            assetsResolver: AdaptyUIAssetsResolver?,
            customElementsResolver: (any AdaptyUICustomElementsResolver)?,
            systemRequestsHandler: AdaptyUISystemRequestsHandler?,
            rtlOverride: Bool?,
            mockResponseDelay: TimeInterval = 1.5,
            startPayload: [String: any Sendable]? = nil,
            virtualCurrencies: [String: UInt]? = nil
        ) {
            self.logId = logId
            self.observerModeResolver = observerModeResolver
            self.tagResolver = tagResolver
            self.timerResolver = timerResolver
            self.assetsResolver = assetsResolver
            self.customElementsResolver = customElementsResolver

            eventsHandler = AdaptyUIEventsHandler(logId: logId)
            logic = Dev_AdaptyUILogic(
                logId: logId,
                events: eventsHandler,
                products: previewProducts.map(Dev_MockProduct.init(from:)),
                responseDelay: mockResponseDelay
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
                products: nil
            )
            screensViewModel = AdaptyUIScreensViewModel(
                logId: logId,
                viewConfiguration: viewConfiguration,
                rtlOverride: rtlOverride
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
                profile: virtualCurrencies.map { VC.ProfileVariables(virtualCurrencies: $0) },
                isInspectable: true
            )
            stateViewModel = AdaptyUIStateViewModel(
                logId: logId,
                logic: logic,
                stateHolder: stateHolder
            )
            actionHandler.stateViewModel = stateViewModel
            actionHandler.systemRequestsHandler = systemRequestsHandler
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
            assetsViewModel = AdaptyUIAssetsViewModel(
                logId: logId,
                assetsResolver: assetsResolver ?? AdaptyUIDefaultAssetsResolver(),
                stateHolder: stateHolder
            )
            actionHandler.assetsViewModel = assetsViewModel
            actionHandler.tagResolverViewModel = tagResolverViewModel

            productsViewModel.onProductsLoaded = { [weak stateHolder, previewProducts] _ in
                stateHolder?.setProducts(previewProducts.asProductConstants())
            }

            stateHolder.start(startPayload: startPayload)
            productsViewModel.loadProductsIfNeeded()
        }

        /// Sends a message from the app to the script of the previewed flow.
        ///
        /// Mirrors `sendAppMessage(_:)` of a production flow configuration, so
        /// a devtool can exercise the same channel a host app uses.
        public func sendAppMessage(_ arguments: [String: any Sendable]) {
            stateViewModel.sendAppMessage(arguments)
        }

        public func dev_setVirtualCurrencies(_ virtualCurrencies: [String: UInt]) {
            stateViewModel.updateProfile(
                virtualCurrencies: virtualCurrencies
            )
        }
    }
}

@available(iOS 16.0, macOS 13.0, visionOS 1.0, *)
public struct Dev_AdaptyUIRendererView: View {
    let viewConfiguration: AdaptyUIConfiguration
    @StateObject private var galleryConfiguration: AdaptyUI.Dev_GalleryPreviewConfiguration

    private let didAppear: () -> Void
    private let didDisappear: () -> Void
    private let didPerformAction: (AdaptyUIBuilder.Action) -> Void
    private let didSelectProduct: (String) -> Void
    private let didStartPurchase: (String) -> Void
    private let didFinishPurchase: (String, String) -> Void
    private let didStartRestore: () -> Void
    private let didFinishRestore: (String) -> Void
    private let didReceiveError: (AdaptyUIBuilderError) -> Void
    private let didReceiveAnalyticEvent: (String, [String: any Sendable]) -> Void
    private let didCreateConfiguration: ((AdaptyUI.Dev_GalleryPreviewConfiguration) -> Void)?

    private let safeAreaOverride: EdgeInsets?
    private let showDebugOverlay: Bool
    private let showsDebugPlaceholders: Bool
    private let interfaceOrientationOverride: Dev_InterfaceOrientation?

    public init(
        viewConfiguration: Dev_AdaptyUIConfiguration,
        assetsResolver: AdaptyUIAssetsResolver?,
        customElementsResolver: (any AdaptyUICustomElementsResolver)? = nil,
        systemRequestsHandler: AdaptyUISystemRequestsHandler? = nil,
        tagResolver: AdaptyUITagResolver? = ["TEST_TAG": "Adapty"],
        showDebugOverlay: Bool = false,
        showsDebugPlaceholders: Bool = true,
        safeAreaOverride: EdgeInsets? = nil,
        interfaceOrientationOverride: Dev_InterfaceOrientation? = nil,
        rtlOverride: Bool? = nil,
        mockResponseDelay: TimeInterval = 1.5,
        startPayload: [String: any Sendable]? = nil,
        virtualCurrencies: [String: UInt]? = nil,
        didAppear: @escaping () -> Void,
        didDisappear: @escaping () -> Void,
        didPerformAction: @escaping (AdaptyUIBuilder.Action) -> Void,
        didSelectProduct: @escaping (String) -> Void,
        didStartPurchase: @escaping (String) -> Void,
        didFinishPurchase: @escaping (String, String) -> Void,
        didStartRestore: @escaping () -> Void,
        didFinishRestore: @escaping (String) -> Void,
        didReceiveError: @escaping (AdaptyUIBuilderError) -> Void,
        didReceiveAnalyticEvent: @escaping (String, [String: any Sendable]) -> Void,
        didCreateConfiguration: ((AdaptyUI.Dev_GalleryPreviewConfiguration) -> Void)? = nil
    ) {
        self.safeAreaOverride = safeAreaOverride
        self.showDebugOverlay = showDebugOverlay
        self.showsDebugPlaceholders = showsDebugPlaceholders
        self.interfaceOrientationOverride = interfaceOrientationOverride
        self.viewConfiguration = viewConfiguration.wrapped
        // @StateObject so the configuration (and its JS state) survives
        // parent body recomputes. Use `.id(...)` at the call site to force a
        // fresh configuration when the bundle changes.
        let previewProducts = viewConfiguration.previewProducts
        let wrapped = viewConfiguration.wrapped
        _galleryConfiguration = StateObject(
            wrappedValue: AdaptyUI.Dev_GalleryPreviewConfiguration(
                logId: "test",
                viewConfiguration: wrapped,
                previewProducts: previewProducts,
                observerModeResolver: nil,
                tagResolver: tagResolver,
                timerResolver: nil,
                assetsResolver: assetsResolver,
                customElementsResolver: customElementsResolver,
                systemRequestsHandler: systemRequestsHandler,
                rtlOverride: rtlOverride,
                mockResponseDelay: mockResponseDelay,
                startPayload: startPayload,
                virtualCurrencies: virtualCurrencies
            )
        )

        self.didAppear = didAppear
        self.didDisappear = didDisappear
        self.didPerformAction = didPerformAction
        self.didSelectProduct = didSelectProduct
        self.didStartPurchase = didStartPurchase
        self.didFinishPurchase = didFinishPurchase
        self.didStartRestore = didStartRestore
        self.didFinishRestore = didFinishRestore
        self.didReceiveError = didReceiveError
        self.didReceiveAnalyticEvent = didReceiveAnalyticEvent
        self.didCreateConfiguration = didCreateConfiguration
    }

    public var body: some View {
        galleryConfiguration.eventsHandler.didAppear = didAppear
        galleryConfiguration.eventsHandler.didDisappear = didDisappear
        galleryConfiguration.eventsHandler.didPerformAction = didPerformAction
        galleryConfiguration.eventsHandler.didSelectProduct = { [didSelectProduct] product in
            didSelectProduct(product.flowId)
        }
        galleryConfiguration.eventsHandler.didStartPurchase = { [didStartPurchase] product in
            didStartPurchase(product.flowId)
        }
        galleryConfiguration.eventsHandler.didFinishPurchase = { [didFinishPurchase] product, result in
            didFinishPurchase(product.flowId, result.rawValue)
        }
        galleryConfiguration.eventsHandler.didStartRestore = didStartRestore
        galleryConfiguration.eventsHandler.didFinishRestore = { [didFinishRestore] result in
            didFinishRestore(result.rawValue)
        }
        galleryConfiguration.eventsHandler.didReceiveError = didReceiveError
        galleryConfiguration.eventsHandler.didReceiveAnalyticEvent = didReceiveAnalyticEvent

        return AdaptyUIPaywallView_Internal(
            showDebugOverlay: showDebugOverlay,
            showsDebugPlaceholders: showsDebugPlaceholders,
            safeAreaOverride: safeAreaOverride,
            interfaceOrientationOverride: interfaceOrientationOverride.map { override in
                switch override {
                case .portrait: .portrait
                case .landscape: .landscape
                }
            }
        )
        .environmentObjects(
            stateViewModel: galleryConfiguration.stateViewModel,
            flowViewModel: galleryConfiguration.flowViewModel,
            productsViewModel: galleryConfiguration.productsViewModel,
            tagResolverViewModel: galleryConfiguration.tagResolverViewModel,
            timerViewModel: galleryConfiguration.timerViewModel,
            screensViewModel: galleryConfiguration.screensViewModel,
            assetsViewModel: galleryConfiguration.assetsViewModel,
            customElementsViewModel: galleryConfiguration.customElementsViewModel
        )
        .onAppear { [galleryConfiguration, didCreateConfiguration] in
            didCreateConfiguration?(galleryConfiguration)
        }
    }
}

#endif
