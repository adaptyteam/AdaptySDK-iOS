//
//  AdaptyUI+Callbacks.swift
//
//
//  Created by Alexey Goncharov on 30.8.23..
//

import Adapty
import AdaptyUIBuilder
import Foundation

#if canImport(UIKit) && canImport(_Concurrency) && compiler(>=5.5.2)

public extension AdaptyUI {
    /// Use this method to initialize the AdaptyUI SDK.
    ///
    /// Call this method in the `application(_:didFinishLaunchingWithOptions:)` right after `Adapty.activate()`.
    ///
    /// - Parameter builder: `AdaptyUI.Configuration` which allows to configure AdaptyUI SDK
    static func activate(
        configuration: Configuration = .default,
        _ completion: AdaptyErrorCompletion? = nil
    ) {
        withCompletion(completion) {
            try await AdaptyUI.activate(configuration: configuration)
        }
    }

    /// If you are using the [Paywall Builder](https://docs.adapty.io/docs/paywall-builder-getting-started), you can use this method to get a configuration object for your paywall.
    ///
    /// - Parameters:
    ///   - forFlow: the ``AdaptyFlow`` for which you want to get a configuration.
    ///   - preferredLocales: locale identifiers in order of preference; usually `Locale.preferredLanguages`. The best matching flow localization is used. If the list is empty, the flow's default localization is used.
    ///   - localizationStrategy: how the flow localization is chosen from `preferredLocales`. Defaults to ``AdaptyUILocalizationStrategy/auto``.
    ///   - customLayoutId: the identifier of a custom layout to use instead of the one resolved automatically for the current device.
    ///   - loadTimeout: the `TimeInterval` value which limits the request time. Cached or Fallback result will be returned in case of timeout exceeds.
    ///   - assetsResolver: if you are going to use custom assets functionality, pass the resolver function here.
    ///   - startPayload: data the flow script gets in `SDKEnv.startPayload` when it starts.
    ///   - completion: A result containing the ``AdaptyUI.FlowConfiguration`` object. Use it with [AdaptyUI](https://github.com/adaptyteam/AdaptySDK-iOS-VisualPaywalls.git) library.
    @available(iOS 16.0, macOS 13.0, visionOS 1.0, *)
    static func getFlowConfiguration(
        forFlow flow: AdaptyFlow,
        preferredLocales: [String],
        localizationStrategy: AdaptyUILocalizationStrategy = .auto,
        customLayoutId: String? = nil,
        loadTimeout: TimeInterval? = nil,
        products: [AdaptyPaywallProduct]? = nil,
        observerModeResolver: AdaptyObserverModeResolver? = nil,
        tagResolver: AdaptyUITagResolver? = nil,
        timerResolver: AdaptyTimerResolver? = nil,
        assetsResolver: AdaptyUIAssetsResolver? = nil,
        systemRequestsHandler: AdaptyUISystemRequestsHandler? = nil,
        startPayload: [String: any Sendable]? = nil,
        _ completion: @escaping AdaptyResultCompletion<FlowConfiguration>
    ) {
        withCompletion(completion) {
            try await AdaptyUI.getFlowConfiguration(
                forFlow: flow,
                preferredLocales: preferredLocales,
                localizationStrategy: localizationStrategy,
                customLayoutId: customLayoutId,
                loadTimeout: loadTimeout,
                products: products,
                observerModeResolver: observerModeResolver,
                tagResolver: tagResolver,
                timerResolver: timerResolver,
                assetsResolver: assetsResolver,
                systemRequestsHandler: systemRequestsHandler,
                startPayload: startPayload
            )
        }
    }

    @available(iOS 16.0, macOS 13.0, visionOS 1.0, *)
    @available(*, unavailable, message: "Pass preferredLocales: Locale.preferredLanguages to show the flow in the device's language, or [] to use the flow's default localization.")
    static func getFlowConfiguration(
        forFlow flow: AdaptyFlow,
        locale: String? = nil,
        customLayoutId: String? = nil,
        loadTimeout: TimeInterval? = nil,
        products: [AdaptyPaywallProduct]? = nil,
        observerModeResolver: AdaptyObserverModeResolver? = nil,
        tagResolver: AdaptyUITagResolver? = nil,
        timerResolver: AdaptyTimerResolver? = nil,
        assetsResolver: AdaptyUIAssetsResolver? = nil,
        systemRequestsHandler: AdaptyUISystemRequestsHandler? = nil,
        _ completion: @escaping AdaptyResultCompletion<FlowConfiguration>
    ) {
        getFlowConfiguration(
            forFlow: flow,
            preferredLocales: locale.map { [$0] } ?? [],
            customLayoutId: customLayoutId,
            loadTimeout: loadTimeout,
            products: products,
            observerModeResolver: observerModeResolver,
            tagResolver: tagResolver,
            timerResolver: timerResolver,
            assetsResolver: assetsResolver,
            systemRequestsHandler: systemRequestsHandler,
            completion
        )
    }
}

private func withCompletion(
    _ completion: AdaptyErrorCompletion? = nil,
    from operation: @escaping @Sendable () async throws -> Void
) {
    Task {
        do {
            try await operation()
            await (AdaptyConfiguration.callbackDispatchQueue ?? .main).async {
                completion?(nil)
            }
        } catch {
            await (AdaptyConfiguration.callbackDispatchQueue ?? .main).async {
                completion?(error.asAdaptyError)
            }
        }
    }
}

private func withCompletion<T: Sendable>(
    _ completion: @escaping AdaptyResultCompletion<T>,
    from operation: @escaping @Sendable () async throws -> T
) {
    Task {
        do {
            let result = try await operation()
            await (AdaptyConfiguration.callbackDispatchQueue ?? .main).async {
                completion(.success(result))
            }
        } catch {
            await (AdaptyConfiguration.callbackDispatchQueue ?? .main).async {
                completion(.failure(error.asAdaptyError))
            }
        }
    }
}

#endif
