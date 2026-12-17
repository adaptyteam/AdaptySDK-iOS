@testable import AdaptyRecipes_SwiftUI
import Foundation
import Testing

/// The fallback file and the offer cache keep the demo working on a bad network.
@MainActor
struct DemoStoreCacheTests {
    let client = FakeAdaptyClient()
    let fallbackFile = URL(fileURLWithPath: "/demo/fallback.json")

    func makeStore(
        settings: DemoSettings = .test(),
        memory: IntroMemory = .empty(),
        fallbackFile: URL? = nil
    ) -> DemoStore {
        DemoStore(
            client: client, settings: settings, memory: memory,
            links: .none,
            fallbackFile: fallbackFile
        )
    }

    // MARK: - Fallback file

    @Test func bundledFallbackFileReachesTheSdkBeforeTheFirstFlow() async throws {
        let store = makeStore(fallbackFile: fallbackFile)

        await store.start()

        let fallback = try #require(client.events.firstIndex(of: "fallback"))
        let quiz = try #require(client.events.firstIndex(of: "load intro from server"))
        #expect(fallback < quiz)
        #expect(store.log.entries.contains { $0.kind == .note && $0.name == "Fallback file loaded" })
    }

    @Test func withoutAFallbackFileNothingIsSet() async {
        let store = makeStore()

        await store.start()

        #expect(!client.events.contains("fallback"))
    }

    @Test func brokenFallbackFileIsReportedAndTheQuizStillOpens() async {
        client.fallbackError = FakeError()
        let store = makeStore(fallbackFile: fallbackFile)

        await store.start()

        #expect(store.log.entries.contains { $0.kind == .problem && $0.name == "fallback" })
        #expect(store.isFlowPresented)
    }

    @Test func fallbackFileIsSetOnlyAfterASuccessfulActivation() async {
        client.activationError = FakeError()
        let store = makeStore(fallbackFile: fallbackFile)
        await store.start()

        client.activationError = nil
        await store.loadIntro()

        #expect(client.events.filter { $0 == "fallback" }.count == 1)
    }

    /// The offer can be opened while the launch is still activating the SDK.
    @Test func offerOpenedDuringLaunchWaitsForTheFallbackFile() async {
        client.holdsFallback = true
        let memory = IntroMemory.empty()
        memory.isIntroFinished = true
        let store = makeStore(memory: memory, fallbackFile: fallbackFile)
        Task { await store.start() }
        Task { await store.openOffer() }
        await settle()

        client.releaseFallback()
        await settle()

        let fallback = client.events.firstIndex(of: "fallback")
        let offer = client.events.firstIndex(of: "load home_offer from cache")
        #expect(fallback != nil && offer != nil)
        #expect((fallback ?? .max) < (offer ?? .min))
    }

    // MARK: - Offer cache

    @Test func offerIsPreloadedAfterTheQuizHasLoaded() async {
        client.holdsFlow = true
        let store = makeStore()
        Task { await store.start() }
        await settle()
        #expect(!client.events.contains("preload home_offer"))

        client.releaseFlow()
        await settle()

        #expect(client.events.last == "preload home_offer")
    }

    @Test func offerIsPreloadedWhenTheQuizIsAlreadyDone() async {
        let memory = IntroMemory.empty()
        memory.isIntroFinished = true
        let store = makeStore(memory: memory)

        await store.start()

        #expect(client.events == ["activate", "preload home_offer"])
    }

    /// A launch without a network activates the SDK later, from Try again or a retake. The offer is preloaded then, once.
    @Test func offerIsPreloadedOnceAfterALateActivation() async throws {
        client.activationError = FakeError()
        let store = makeStore()
        await store.start()
        #expect(!client.events.contains("preload home_offer"))

        client.activationError = nil
        await store.loadIntro()
        store.closeFlow()
        store.flowDidDisappear()
        await store.loadIntro()

        #expect(client.events.filter { $0 == "preload home_offer" }.count == 1)
        let quiz = try #require(client.events.firstIndex(of: "load intro from server"))
        let preload = try #require(client.events.firstIndex(of: "preload home_offer"))
        #expect(quiz < preload)
    }

    @Test func withoutAnOfferNothingIsPreloaded() async {
        let store = makeStore(settings: .test(offerPlacementId: ""))

        await store.start()

        #expect(!client.events.contains { $0.hasPrefix("preload") })
    }

    @Test func failedActivationPreloadsNothing() async {
        client.activationError = FakeError()
        let store = makeStore()

        await store.start()

        #expect(!client.events.contains { $0.hasPrefix("preload") })
    }

    @Test func failedPreloadIsReportedAndTheOfferStillOpens() async {
        client.preloadError = FakeError()
        let memory = IntroMemory.empty()
        memory.isIntroFinished = true
        let store = makeStore(memory: memory)
        await store.start()

        await store.openOffer()

        #expect(store.log.entries.contains { $0.kind == .problem && $0.name == "home_offer" })
        #expect(store.isFlowPresented)
    }

    @Test func offerIsReadFromTheCacheFirst() async {
        let memory = IntroMemory.empty()
        memory.isIntroFinished = true
        let store = makeStore(memory: memory)

        await store.openOffer()

        #expect(client.events.last == "load home_offer from cache")
    }

    /// The live edit on stage needs the newest version of the quiz.
    @Test func quizIsAlwaysLoadedFromTheServer() async {
        let memory = IntroMemory.empty()
        memory.isIntroFinished = true
        let store = makeStore(memory: memory)

        await store.loadIntro()

        // Not `last`: the offer preload comes after the quiz. The quiz must come from the server, never from the cache.
        #expect(client.events.contains("load intro from server"))
        #expect(!client.events.contains("load intro from cache"))
    }
}
