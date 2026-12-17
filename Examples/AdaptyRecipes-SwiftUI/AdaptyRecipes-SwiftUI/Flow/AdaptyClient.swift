//
//  AdaptyClient.swift
//  AdaptyRecipes-SwiftUI
//
//  The few Adapty SDK calls the app makes, behind a protocol so the logic can be tested.
//

import Adapty
import AdaptyUI
import AdaptyUIBuilder
import Foundation

/// What the app reads from AppConfig, with the key cleaned up.
struct DemoSettings: Equatable, Sendable {
    let publicKey: String
    let introPlacementId: String
    let offerPlacementId: String
    let accessLevelId: String
    let useChinaCluster: Bool

    init(publicKey: String, introPlacementId: String, offerPlacementId: String, accessLevelId: String, useChinaCluster: Bool) {
        self.publicKey = publicKey.trimmingCharacters(in: .whitespacesAndNewlines)
        self.introPlacementId = introPlacementId.trimmingCharacters(in: .whitespacesAndNewlines)
        self.offerPlacementId = offerPlacementId.trimmingCharacters(in: .whitespacesAndNewlines)
        self.accessLevelId = accessLevelId.trimmingCharacters(in: .whitespacesAndNewlines)
        self.useChinaCluster = useChinaCluster
    }

    static let app = DemoSettings(
        publicKey: AppConfig.adaptyPublicKey,
        introPlacementId: AppConfig.introPlacementId,
        offerPlacementId: AppConfig.offerPlacementId,
        accessLevelId: AppConfig.accessLevelId,
        useChinaCluster: AppConfig.useChinaCluster
    )

    enum Connection {
        case notConfigured
        case invalidKey
        case ready
    }

    var connection: Connection {
        if publicKey.isEmpty { return .notConfigured }
        // The SDK stops a debug build if the key has another format.
        return publicKey.hasPrefix("public_live_") && publicKey.count >= 41 ? .ready : .invalidKey
    }

    var hasOffer: Bool { !offerPlacementId.isEmpty }
}

/// The part of the user's profile the app shows.
struct ProfileSnapshot: Equatable, Sendable {
    let profileId: String
    let isPremium: Bool
}

/// A loaded flow. `configuration` is what the SDK draws; tests have none.
@MainActor
final class LoadedFlow {
    let name: String
    let configuration: AdaptyUI.FlowConfiguration?
    private let send: @MainActor ([String: any Sendable]) -> Void

    init(name: String, configuration: AdaptyUI.FlowConfiguration?, send: @escaping @MainActor ([String: any Sendable]) -> Void) {
        self.name = name
        self.configuration = configuration
        self.send = send
    }

    func sendAppMessage(_ message: [String: any Sendable]) {
        send(message)
    }
}

@MainActor
protocol AdaptyClient: AnyObject {
    func activate(_ settings: DemoSettings) async throws
    func loadFlow(placementId: String, fromCache: Bool) async throws -> LoadedFlow
    func setFallback(fileURL: URL) async throws
    func preloadFlows(placementIds: [String]) async throws
    func restorePurchases() async throws -> ProfileSnapshot
    func profileUpdates() -> AsyncStream<ProfileSnapshot>
}

/// The placement shows something that is not a Flow Builder flow, so there is nothing to render.
struct NotABuilderFlow: Error, Equatable, CustomStringConvertible {
    let placementId: String

    static func check(hasViewConfiguration: Bool, placementId: String) throws {
        if !hasViewConfiguration { throw NotABuilderFlow(placementId: placementId) }
    }

    var text: LocalizedText {
        LocalizedText(
            en: "The placement \(placementId) has no Flow Builder layout. Add a flow made in Flow Builder to it.",
            zh: "版位 \(placementId) 中没有 Flow Builder 流程。请为它添加一个用 Flow Builder 制作的流程。"
        )
    }

    var description: String { text.value }
}

/// The real SDK.
@MainActor
final class LiveAdaptyClient: AdaptyClient {
    private let accessLevelId: String
    private let elementsResolver: any AdaptyUICustomElementsResolver
    /// Each SDK can be activated only once, so a retry skips the steps that already worked.
    private var isAdaptyActive = false
    private var isAdaptyUIActive = false

    init(accessLevelId: String, elementsResolver: any AdaptyUICustomElementsResolver) {
        self.accessLevelId = accessLevelId
        self.elementsResolver = elementsResolver
    }

    func activate(_ settings: DemoSettings) async throws {
        let configuration = AdaptyConfiguration
            .builder(withAPIKey: settings.publicKey)
            .with(serverCluster: settings.useChinaCluster ? .cn : .default)
            .with(logLevel: .verbose)
            .build()
        if !isAdaptyActive {
            try await Adapty.activate(with: configuration)
            isAdaptyActive = true
        }
        if !isAdaptyUIActive {
            try await AdaptyUI.activate()
            isAdaptyUIActive = true
            AdaptyUI.setCustomElementsResolver(elementsResolver)
        }
    }

    func loadFlow(placementId: String, fromCache: Bool) async throws -> LoadedFlow {
        let flow = try await Adapty.getFlow(
            placementId: placementId,
            fetchPolicy: fromCache ? .returnCacheDataElseLoad : .reloadRevalidatingCacheData
        )
        try NotABuilderFlow.check(hasViewConfiguration: flow.hasViewConfiguration, placementId: placementId)
        let configuration = try await AdaptyUI.getFlowConfiguration(
            forFlow: flow,
            preferredLocales: [LocalizedText.flowLocale]
        )
        return LoadedFlow(name: flow.name, configuration: configuration) { configuration.sendAppMessage($0) }
    }

    func setFallback(fileURL: URL) async throws {
        try await Adapty.setFallback(fileURL: fileURL)
    }

    func preloadFlows(placementIds: [String]) async throws {
        try await Adapty.preloadFlows(placementIds: placementIds)
    }

    func restorePurchases() async throws -> ProfileSnapshot {
        snapshot(try await Adapty.restorePurchases())
    }

    func profileUpdates() -> AsyncStream<ProfileSnapshot> {
        let accessLevelId = accessLevelId
        return AsyncStream { continuation in
            let task = Task {
                for await profile in Adapty.profileUpdates {
                    continuation.yield(ProfileSnapshot(profile, accessLevelId: accessLevelId))
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    func snapshot(_ profile: AdaptyProfile) -> ProfileSnapshot {
        ProfileSnapshot(profile, accessLevelId: accessLevelId)
    }
}

extension ProfileSnapshot {
    init(_ profile: AdaptyProfile, accessLevelId: String) {
        self.init(profileId: profile.profileId, isPremium: profile.accessLevels[accessLevelId]?.isActive ?? false)
    }
}

/// Remembers the finished intro and the answers for each key and placement.
/// After you change the key, the app shows the intro again.
struct IntroMemory: @unchecked Sendable {
    private let defaults: UserDefaults
    private let prefix: String

    init(defaults: UserDefaults = .standard, scope: String) {
        self.defaults = defaults
        prefix = "demo.\(scope)"
    }

    init(settings: DemoSettings) {
        self.init(scope: Self.scope(for: settings))
    }

    static func scope(for settings: DemoSettings) -> String {
        "\(settings.publicKey.suffix(12)).\(settings.introPlacementId)"
    }

    var isIntroFinished: Bool {
        get { defaults.bool(forKey: prefix + ".finished") }
        nonmutating set { defaults.set(newValue, forKey: prefix + ".finished") }
    }

    var answers: QuizAnswers? {
        get {
            defaults.data(forKey: prefix + ".answers")
                .flatMap { try? JSONDecoder().decode(QuizAnswers.self, from: $0) }
        }
        nonmutating set {
            defaults.set(try? JSONEncoder().encode(newValue), forKey: prefix + ".answers")
        }
    }
}

extension DemoStore.PurchaseOutcome {
    init(_ result: AdaptyPurchaseResult, accessLevelId: String) {
        switch result {
        case let .success(profile, _): self = .success(ProfileSnapshot(profile, accessLevelId: accessLevelId))
        case .pending: self = .pending
        case .userCancelled: self = .cancelled
        }
    }
}
