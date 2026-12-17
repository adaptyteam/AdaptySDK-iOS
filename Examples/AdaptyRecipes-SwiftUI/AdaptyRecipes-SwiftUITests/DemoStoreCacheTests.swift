@testable import AdaptyRecipes_SwiftUI
import Foundation
import Testing

/// The fallback file and the offer cache keep the demo working on a bad network.
@MainActor
struct DemoStoreCacheTests {
    let client = FakeAdaptyClient()
    let fallbackFile = URL(fileURLWithPath: "/demo/fallback.json")

    // MARK: - Fallback file

    @Test func bundledFallbackFileReachesTheSdkBeforeTheFirstFlow() async throws {
        let store = DemoStore.test(client: client, fallbackFile: fallbackFile)

        await store.start()

        let fallback = try #require(client.events.firstIndex(of: "fallback"))
        let quiz = try #require(client.events.firstIndex(of: "load intro from server"))
        #expect(fallback < quiz)
        // By the values, not the name: the name is in the device language.
        #expect(store.log.entries.contains { $0.kind == .note && $0.values == "file: fallback.json" })
    }

    @Test func withoutAFallbackFileNothingIsSet() async {
        let store = DemoStore.test(client: client)

        await store.start()

        #expect(!client.events.contains("fallback"))
    }

    @Test func brokenFallbackFileIsReportedAndTheQuizStillOpens() async {
        client.fallbackError = FakeError()
        let store = DemoStore.test(client: client, fallbackFile: fallbackFile)

        await store.start()

        #expect(store.log.entries.contains { $0.kind == .problem && $0.name == "fallback" })
        #expect(store.isFlowPresented)
    }

    @Test func fallbackFileIsSetOnlyAfterASuccessfulActivation() async {
        client.activationError = FakeError()
        let store = DemoStore.test(client: client, fallbackFile: fallbackFile)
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
        let store = DemoStore.test(client: client, memory: memory, fallbackFile: fallbackFile)
        let start = Task { await store.start() }
        let offerTap = Task { await store.openOffer() }
        await settle()

        client.releaseFallback()
        await start.value
        await offerTap.value

        let fallback = client.events.firstIndex(of: "fallback")
        let offer = client.events.firstIndex(of: "load home_offer from cache")
        #expect(fallback != nil && offer != nil)
        #expect((fallback ?? .max) < (offer ?? .min))
    }

    // MARK: - Offer cache

    @Test func offerIsPreloadedAfterTheQuizHasLoaded() async {
        client.holdsFlow = true
        let store = DemoStore.test(client: client)
        let start = Task { await store.start() }
        await settle()
        #expect(!client.events.contains("preload home_offer"))

        client.releaseFlow()
        await start.value

        #expect(client.events.last == "preload home_offer")
    }

    @Test func offerIsPreloadedWhenTheQuizIsAlreadyDone() async {
        let memory = IntroMemory.empty()
        memory.isIntroFinished = true
        let store = DemoStore.test(client: client, memory: memory)

        await store.start()

        #expect(client.events == ["activate", "preload home_offer"])
    }

    /// A launch without a network activates the SDK later, from Try again or a retake. The offer is preloaded then, once.
    @Test func offerIsPreloadedOnceAfterALateActivation() async throws {
        client.activationError = FakeError()
        let store = DemoStore.test(client: client)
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

    /// A preload that failed, for example on a bad network, is tried again at the next chance, and then not again.
    @Test func failedPreloadIsTriedAgainLater() async {
        client.preloadError = FakeError()
        let memory = IntroMemory.empty()
        memory.isIntroFinished = true
        let store = DemoStore.test(client: client, memory: memory)
        await store.start()

        client.preloadError = nil
        await store.loadIntro()
        store.closeFlow()
        store.flowDidDisappear()
        await store.loadIntro()

        #expect(client.events.filter { $0 == "preload home_offer" }.count == 2)
    }

    /// A preload that still runs is not started a second time.
    @Test func twoPreloadsNeverRunAtOnce() async {
        client.holdsPreload = true
        let memory = IntroMemory.empty()
        memory.isIntroFinished = true
        let store = DemoStore.test(client: client, memory: memory)
        let start = Task { await store.start() }
        await settle()
        #expect(client.events.last == "preload home_offer")

        let retake = Task { await store.loadIntro() }
        await settle()
        #expect(store.isFlowPresented)

        client.releasePreload()
        await start.value
        await retake.value
        #expect(client.events.filter { $0 == "preload home_offer" }.count == 1)
    }

    /// After a launch without a network, the offer can be the first call that reaches Adapty.
    @Test func offerOpenedAfterALateActivationPreloadsTheOffer() async {
        client.activationError = FakeError()
        let memory = IntroMemory.empty()
        memory.isIntroFinished = true
        let store = DemoStore.test(client: client, memory: memory)
        await store.start()

        client.activationError = nil
        await store.openOffer()

        #expect(client.events == ["activate", "activate", "load home_offer from cache", "preload home_offer"])
    }

    /// After a launch without a network, a restore can be the first call that reaches Adapty.
    @Test func restoreAfterALateActivationPreloadsTheOffer() async {
        client.activationError = FakeError()
        let memory = IntroMemory.empty()
        memory.isIntroFinished = true
        let store = DemoStore.test(client: client, memory: memory)
        await store.start()

        client.activationError = nil
        await store.restorePurchases()

        #expect(client.restoreCalls == 1)
        #expect(client.events == ["activate", "activate", "preload home_offer"])
        #expect(!store.isRestoring)
    }

    @Test func withoutAnOfferNothingIsPreloaded() async {
        let store = DemoStore.test(client: client, settings: .test(offerPlacementId: ""))

        await store.start()

        #expect(!client.events.contains { $0.hasPrefix("preload") })
    }

    @Test func failedActivationPreloadsNothing() async {
        client.activationError = FakeError()
        let store = DemoStore.test(client: client)

        await store.start()

        #expect(!client.events.contains { $0.hasPrefix("preload") })
    }

    @Test func failedPreloadIsReportedAndTheOfferStillOpens() async {
        client.preloadError = FakeError()
        let memory = IntroMemory.empty()
        memory.isIntroFinished = true
        let store = DemoStore.test(client: client, memory: memory)
        await store.start()

        await store.openOffer()

        #expect(store.log.entries.contains { $0.kind == .problem && $0.name == "home_offer" })
        #expect(store.isFlowPresented)
    }

    @Test func offerIsReadFromTheCacheFirst() async {
        let memory = IntroMemory.empty()
        memory.isIntroFinished = true
        let store = DemoStore.test(client: client, memory: memory)

        await store.openOffer()

        // Not `last`: the offer preload can come after the offer.
        #expect(client.events.contains("load home_offer from cache"))
        #expect(!client.events.contains("load home_offer from server"))
    }

    /// The live edit on stage needs the newest version of the quiz.
    @Test func quizIsAlwaysLoadedFromTheServer() async {
        let memory = IntroMemory.empty()
        memory.isIntroFinished = true
        let store = DemoStore.test(client: client, memory: memory)

        await store.loadIntro()

        // Not `last`: the offer preload comes after the quiz. The quiz must come from the server, never from the cache.
        #expect(client.events.contains("load intro from server"))
        #expect(!client.events.contains("load intro from cache"))
    }
}
