@testable import AdaptyRecipes_SwiftUI
import Foundation

/// Stands in for the Adapty SDK. Activation, flow loads, the fallback file, the preload and the restore
/// can be held until the test releases them.
@MainActor
final class FakeAdaptyClient: AdaptyClient {
    var activationError: Error?
    var flowError: Error?
    var restoreResult = ProfileSnapshot(profileId: "profile", isPremium: false)
    var restoreError: Error?
    var fallbackError: Error?
    var preloadError: Error?

    /// The SDK calls in order, such as "activate", "fallback", "load intro from server", "preload home_offer".
    /// Each call is written when it starts, except "fallback": it is written when the file is set, after a hold,
    /// so a test can tell whether a flow loaded before the file was ready. A restore is not here: see `restoreCalls`.
    private(set) var events: [String] = []

    private(set) var activatedKeys: [String] = []
    private(set) var loadedPlacements: [String] = []
    private(set) var sentMessages: [[String: any Sendable]] = []
    private(set) var restoreCalls = 0

    private var profileContinuation: AsyncStream<ProfileSnapshot>.Continuation?
    private var heldActivations: [CheckedContinuation<Void, Never>] = []
    private var heldFlows: [CheckedContinuation<Void, Never>] = []
    var holdsActivation = false
    var holdsFlow = false
    var holdsFallback = false
    var holdsRestore = false
    var holdsPreload = false
    private var heldRestores: [CheckedContinuation<Void, Never>] = []
    private var heldFallbacks: [CheckedContinuation<Void, Never>] = []
    private var heldPreloads: [CheckedContinuation<Void, Never>] = []

    func activate(_ settings: DemoSettings) async throws {
        activatedKeys.append(settings.publicKey)
        events.append("activate")
        if holdsActivation {
            await withCheckedContinuation { heldActivations.append($0) }
        }
        if let activationError { throw activationError }
    }

    func loadFlow(placementId: String, fromCache: Bool) async throws -> LoadedFlow {
        loadedPlacements.append(placementId)
        events.append("load \(placementId) from \(fromCache ? "cache" : "server")")
        if holdsFlow {
            await withCheckedContinuation { heldFlows.append($0) }
        }
        if let flowError { throw flowError }
        return LoadedFlow(name: "Flow for \(placementId)", configuration: nil) { [weak self] message in
            self?.sentMessages.append(message)
        }
    }

    func setFallback(fileURL: URL) async throws {
        if holdsFallback {
            await withCheckedContinuation { heldFallbacks.append($0) }
        }
        events.append("fallback")
        if let fallbackError { throw fallbackError }
    }

    func preloadFlows(placementIds: [String]) async throws {
        events.append("preload " + placementIds.joined(separator: ","))
        if holdsPreload {
            await withCheckedContinuation { heldPreloads.append($0) }
        }
        if let preloadError { throw preloadError }
    }

    func restorePurchases() async throws -> ProfileSnapshot {
        restoreCalls += 1
        if holdsRestore {
            await withCheckedContinuation { heldRestores.append($0) }
        }
        if let restoreError { throw restoreError }
        return restoreResult
    }

    /// Keeps only the newest profile, like the SDK's stream (which also replays the latest profile on subscribe).
    func profileUpdates() -> AsyncStream<ProfileSnapshot> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { profileContinuation = $0 }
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

    /// Lets every held restore finish, and stops holding new ones.
    func releaseRestore() {
        holdsRestore = false
        heldRestores.forEach { $0.resume() }
        heldRestores.removeAll()
    }

    /// Lets every held fallback call finish, and stops holding new ones.
    func releaseFallback() {
        holdsFallback = false
        heldFallbacks.forEach { $0.resume() }
        heldFallbacks.removeAll()
    }

    /// Lets every held preload finish, and stops holding new ones.
    func releasePreload() {
        holdsPreload = false
        heldPreloads.forEach { $0.resume() }
        heldPreloads.removeAll()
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

extension DemoStore {
    /// A store on the fake SDK. The console line goes nowhere.
    static func test(
        client: FakeAdaptyClient,
        settings: DemoSettings = .test(),
        memory: IntroMemory = .empty(),
        links: LinkOpener = .none,
        console: @escaping @MainActor (String) -> Void = { _ in },
        fallbackFile: URL? = nil,
        flowGoneGracePeriod: Duration = .seconds(2)
    ) -> DemoStore {
        DemoStore(
            client: client, settings: settings, memory: memory, links: links,
            console: console, fallbackFile: fallbackFile, flowGoneGracePeriod: flowGoneGracePeriod
        )
    }
}

extension IntroMemory {
    static func empty() -> IntroMemory {
        IntroMemory(defaults: UserDefaults(suiteName: UUID().uuidString)!, scope: "test")
    }
}

/// A message text is in the device language: the check holds on a device in either language.
func isText(_ text: String?, either en: String, or zh: String) -> Bool {
    text == en || text == zh
}

/// Lets queued tasks on the main actor run.
@MainActor
func settle() async {
    for _ in 0 ..< 20 { await Task.yield() }
}

/// Checks the condition until it holds or the timeout passes. For work that runs on a timer.
@MainActor
func eventually(timeout: Duration = .seconds(5), _ condition: () -> Bool) async -> Bool {
    let deadline = ContinuousClock.now + timeout
    while !condition() {
        guard ContinuousClock.now < deadline else { return false }
        try? await Task.sleep(for: .milliseconds(5))
    }
    return true
}

/// Values taken from DemoContent, so the tests hold for any content that follows the rules in AGENTS.md.
enum TestContent {
    static var goal: String { DemoContent.goals[0].id }
    static var otherGoal: String { DemoContent.goals[1].id }
    static let unknownGoal = "not-a-goal-\(UUID().uuidString)"
    /// Every goal has a card this short (DemoContentTests).
    static var shortestMinutes: Int { FlowContract.MinutesPicker.options.min()! }
    /// No card is this short (DemoContentTests), so the time limit is always dropped.
    static let impossibleMinutes = 0

    static func items(of goalId: String) -> [DemoItem] {
        DemoContent.items.filter { $0.goalId == goalId }
    }

    static let premiumCard = DemoItem(
        id: "premium", emoji: "🔒", title: "Premium", minutes: 10, goalId: "any",
        isPremium: true, details: [], steps: []
    )
}

extension LinkOpener {
    /// Opens nothing: for tests that don't follow links.
    static let none = LinkOpener(inApp: { _ in }, external: { _ in })
}
