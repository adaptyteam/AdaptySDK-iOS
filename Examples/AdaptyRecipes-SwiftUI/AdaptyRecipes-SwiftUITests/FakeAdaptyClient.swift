@testable import AdaptyRecipes_SwiftUI
import Foundation

/// Stands in for the Adapty SDK. Each call can be held until the test releases it.
@MainActor
final class FakeAdaptyClient: AdaptyClient {
    var activationError: Error?
    var flowError: Error?
    var restoreResult = ProfileSnapshot(profileId: "profile", isPremium: false)
    var restoreError: Error?

    private(set) var activatedKeys: [String] = []
    private(set) var loadedPlacements: [String] = []
    private(set) var sentMessages: [[String: any Sendable]] = []

    private var profileContinuation: AsyncStream<ProfileSnapshot>.Continuation?
    private var heldActivations: [CheckedContinuation<Void, Never>] = []
    private var heldFlows: [CheckedContinuation<Void, Never>] = []
    var holdsActivation = false
    var holdsFlow = false

    func activate(_ settings: DemoSettings) async throws {
        activatedKeys.append(settings.publicKey)
        if holdsActivation {
            await withCheckedContinuation { heldActivations.append($0) }
        }
        if let activationError { throw activationError }
    }

    func loadFlow(placementId: String) async throws -> LoadedFlow {
        loadedPlacements.append(placementId)
        if holdsFlow {
            await withCheckedContinuation { heldFlows.append($0) }
        }
        if let flowError { throw flowError }
        return LoadedFlow(name: "Flow for \(placementId)", configuration: nil) { [weak self] message in
            self?.sentMessages.append(message)
        }
    }

    func restorePurchases() async throws -> ProfileSnapshot {
        if let restoreError { throw restoreError }
        return restoreResult
    }

    func profileUpdates() -> AsyncStream<ProfileSnapshot> {
        AsyncStream { profileContinuation = $0 }
    }

    /// Lets every held activation finish, and stops holding new ones.
    func releaseActivation() {
        holdsActivation = false
        heldActivations.forEach { $0.resume() }
        heldActivations.removeAll()
    }

    /// Lets every held flow load finish, and stops holding new ones.
    func releaseFlow() {
        holdsFlow = false
        heldFlows.forEach { $0.resume() }
        heldFlows.removeAll()
    }

    func sendProfile(_ profile: ProfileSnapshot) {
        profileContinuation?.yield(profile)
    }

    var isListeningToProfile: Bool { profileContinuation != nil }
}

struct FakeError: Error, CustomStringConvertible {
    var description: String { "fake error" }
}

extension DemoSettings {
    static func test(
        key: String = "public_live_" + String(repeating: "a", count: 30),
        offerPlacementId: String = "home_offer"
    ) -> DemoSettings {
        DemoSettings(
            publicKey: key,
            introPlacementId: "intro",
            offerPlacementId: offerPlacementId,
            accessLevelId: "premium",
            useChinaCluster: false
        )
    }
}

extension IntroMemory {
    static func empty() -> IntroMemory {
        IntroMemory(defaults: UserDefaults(suiteName: UUID().uuidString)!, scope: "test")
    }
}

/// Lets queued tasks on the main actor run.
@MainActor
func settle() async {
    for _ in 0 ..< 20 { await Task.yield() }
}
