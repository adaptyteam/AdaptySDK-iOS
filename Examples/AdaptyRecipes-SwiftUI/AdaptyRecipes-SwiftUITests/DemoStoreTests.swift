@testable import AdaptyRecipes_SwiftUI
import AdaptyUI
import Foundation
import Testing

@MainActor
struct DemoStoreTests {
    let client = FakeAdaptyClient()

    func makeStore(
        settings: DemoSettings = .test(),
        memory: IntroMemory = .empty(),
        links: LinkOpener = .none,
        fallbackFile: URL? = nil,
        flowGoneGracePeriod: Duration = .seconds(2)
    ) -> DemoStore {
        DemoStore(
            client: client, settings: settings, memory: memory, links: links,
            fallbackFile: fallbackFile, flowGoneGracePeriod: flowGoneGracePeriod
        )
    }

    // MARK: - Key

    @Test func keyWithSurroundingSpacesIsUsedTrimmed() async {
        let key = "public_live_" + String(repeating: "b", count: 30)
        let store = makeStore(settings: .test(key: "  \(key)\n"))

        #expect(store.connection == .ready)
        await store.start()

        #expect(client.activatedKeys == [key])
    }

    @Test func emptyKeyNeverActivatesTheSDK() async {
        let store = makeStore(settings: .test(key: ""))

        await store.start()
        await store.loadIntro()
        await store.openOffer()

        #expect(store.connection == .notConfigured)
        #expect(client.activatedKeys.isEmpty)
        #expect(client.loadedPlacements.isEmpty)
        #expect(store.message == nil)
    }

    @Test func invalidKeyNeverShowsTheIntro() async {
        let store = makeStore(settings: .test(key: "public_live_short"))

        await store.start()

        #expect(store.connection == .invalidKey)
        #expect(store.introState == .hidden)
        #expect(client.activatedKeys.isEmpty)
    }

    // MARK: - Activation

    /// The app starts the store once. A second call, such as when the root view appears again after a flow, starts nothing new.
    @Test func startOnceStartsOnlyOnce() async {
        let store = makeStore()

        let first = store.startOnce()
        let second = store.startOnce()
        await first.value
        await second.value

        #expect(first == second)
        #expect(client.activatedKeys.count == 1)
        #expect(client.loadedPlacements == ["intro"])
    }

    /// The busy guard: the second and third calls return before they reach the SDK.
    @Test func startRetakeAndOfferTogetherOpenOneFlow() async {
        client.holdsActivation = true
        let store = makeStore()

        Task { await store.start() }
        Task { await store.loadIntro() }
        Task { await store.openOffer() }
        await settle()
        client.releaseActivation()
        await settle()

        #expect(client.activatedKeys.count == 1)
        #expect(client.loadedPlacements == ["intro"])
        #expect(store.isFlowPresented)
    }

    @Test func failedActivationOnFirstLaunchShowsTheFullScreenError() async {
        client.activationError = FakeError()
        let store = makeStore()

        await store.start()

        #expect(store.introState == .failed("fake error"))
        #expect(client.loadedPlacements.isEmpty)
    }

    @Test func failedActivationOnTheOfferShowsAnAlert() async {
        client.activationError = FakeError()
        let store = makeStore()

        await store.openOffer()

        #expect(store.message?.title.en == "Could not load the offer")
        #expect(client.loadedPlacements.isEmpty)
        #expect(!store.isOfferLoading)
    }

    /// The launch and the offer both need the SDK: it activates once, and the fallback file is set once.
    @Test func callersWaitingTogetherShareOneActivation() async {
        let memory = IntroMemory.empty()
        memory.isIntroFinished = true
        client.holdsActivation = true
        let store = makeStore(memory: memory, fallbackFile: URL(fileURLWithPath: "/demo/fallback.json"))

        // With the quiz done, the launch only activates, so the offer is not blocked and waits for the same activation.
        Task { await store.start() }
        Task { await store.openOffer() }
        await settle()
        client.releaseActivation()
        await settle()

        #expect(client.activatedKeys.count == 1)
        #expect(client.events.filter { $0 == "fallback" }.count == 1)
        #expect(store.isFlowPresented)
    }

    @Test func laterCallersReuseTheActivation() async {
        let store = makeStore()
        await store.loadIntro()
        store.closeFlow()
        store.flowDidDisappear()

        await store.openOffer()

        #expect(client.activatedKeys.count == 1)
        #expect(store.activeFlow?.isIntro == false)
    }

    @Test func retryAfterFailedActivationStartsListeningToTheProfile() async {
        client.activationError = FakeError()
        let store = makeStore()
        await store.start()

        client.activationError = nil
        await store.loadIntro()
        client.sendProfile(ProfileSnapshot(profileId: "p", isPremium: true))
        await settle()

        #expect(client.activatedKeys.count == 2)
        #expect(store.isPremium)
    }

    // MARK: - Intro

    @Test func firstLaunchPresentsTheIntro() async {
        let store = makeStore()
        #expect(store.introState == .loading)

        await store.start()

        #expect(client.loadedPlacements == ["intro"])
        #expect(store.isFlowPresented)
    }

    @Test func errorTextNeverShowsTheKey() async {
        struct KeyInURL: Error, CustomStringConvertible {
            var description: String { "GET /sdk/in-apps/public_live_FAKEKEY0.abcdef/flow/ 404" }
        }
        client.flowError = KeyInURL()
        let store = makeStore()

        await store.start()

        guard case let .failed(text) = store.introState else {
            Issue.record("expected the error screen")
            return
        }
        #expect(!text.contains("FAKEKEY0"))
        #expect(text.contains("public_live_…"))
        #expect(!store.log.entries.contains { $0.values?.contains("FAKEKEY0") == true })
    }

    @Test func failedFirstLaunchShowsTheFullScreenError() async {
        client.flowError = FakeError()
        let store = makeStore()

        await store.start()

        #expect(store.introState == .failed("fake error"))
    }

    @Test func failedActivationOnARetakeShowsAnAlertAndKeepsTheMainScreen() async {
        let memory = IntroMemory.empty()
        memory.isIntroFinished = true
        client.activationError = FakeError()
        let store = makeStore(memory: memory)

        await store.loadIntro()

        #expect(store.introState == .hidden)
        #expect(store.message != nil)
    }

    @Test func failedRetakeShowsAnAlertAndKeepsTheMainScreen() async {
        let memory = IntroMemory.empty()
        memory.isIntroFinished = true
        client.flowError = FakeError()
        let store = makeStore(memory: memory)

        await store.loadIntro()

        #expect(store.introState == .hidden)
        #expect(store.message != nil)
    }

    @Test func retakeShowsTheSplashWhileTheQuizLoads() async {
        let memory = IntroMemory.empty()
        memory.isIntroFinished = true
        client.holdsFlow = true
        let store = makeStore(memory: memory)
        Task { await store.loadIntro() }
        await settle()

        #expect(store.introState == .loading)
        client.releaseFlow()
    }

    @Test func skippingTheIntroShowsTheMainScreen() {
        let store = makeStore()

        store.skipIntro()

        #expect(store.introState == .hidden)
    }

    @Test func closeWithoutAnOpenFlowChangesNothing() {
        let memory = IntroMemory.empty()
        let store = makeStore(memory: memory)

        store.closeFlow()
        store.flowReportedError(AdaptyUIError.adaptyUINotActivated)

        #expect(!memory.isIntroFinished)
        #expect(store.introState == .loading)
    }

    @Test func closingTheIntroRemembersItForTheNextLaunch() async {
        let memory = IntroMemory.empty()
        let store = makeStore(memory: memory)
        await store.loadIntro()

        store.handle(.close)

        #expect(memory.isIntroFinished)
        #expect(!store.isFlowPresented)
        #expect(store.introState == .hidden)
    }

    @Test func finishedIntroIsNotShownAgainButTheSDKStarts() async {
        let memory = IntroMemory.empty()
        memory.isIntroFinished = true
        memory.answers = QuizAnswers(goalId: "healthy", minutes: 30)
        let store = makeStore(memory: memory)

        await store.start()

        #expect(store.introState == .hidden)
        #expect(store.answers == QuizAnswers(goalId: "healthy", minutes: 30))
        #expect(client.loadedPlacements.isEmpty)
        #expect(client.activatedKeys.count == 1)
    }

    // MARK: - Offer

    @Test func offerOpensItsOwnFlow() async {
        let memory = IntroMemory.empty()
        let store = makeStore(memory: memory)

        await store.openOffer()
        store.handle(.close)

        #expect(client.loadedPlacements == ["home_offer"])
        #expect(store.activeFlow?.isIntro == false)
        #expect(!memory.isIntroFinished)
    }

    @Test func failedOfferShowsAnAlert() async {
        client.flowError = FakeError()
        let store = makeStore()

        await store.openOffer()

        #expect(store.message != nil)
        #expect(!store.isOfferLoading)
        #expect(!store.isFlowPresented)
    }

    // MARK: - Answer to the quiz

    @Test func quizAnswerIsRepliedToAtOnce() async throws {
        let store = makeStore()
        await store.loadIntro()

        store.handle(.custom(id: "quiz_completed", arguments: ["goal": TestContent.goal, "minutes": 15]))

        let values = try #require(client.sentMessages.first?["values"] as? [String: any Sendable])
        #expect(client.sentMessages.first?["type"] as? String == "set_variables")
        #expect(values["match_count"] as? Int == Selection(answers: QuizAnswers(goalId: TestContent.goal, minutes: 15)).items.count)
        #expect(values["plan_ready"] as? Bool == true)
        #expect(values["minutes_applied"] as? Bool == true)
        #expect(values["is_premium"] as? Bool == false)
        #expect(store.answers == QuizAnswers(goalId: TestContent.goal, minutes: 15))
    }

    @Test func replyTellsTheFlowWhenTheTimeLimitWasDropped() async throws {
        let store = makeStore()
        await store.loadIntro()

        store.handle(.custom(id: "quiz_completed", arguments: ["goal": TestContent.goal, "minutes": TestContent.impossibleMinutes]))

        let values = try #require(client.sentMessages.first?["values"] as? [String: any Sendable])
        #expect(values["minutes_applied"] as? Bool == false)
    }

    @Test func replyTellsThePremiumUserToSkipThePaywall() async throws {
        let store = makeStore()
        await store.start()
        client.sendProfile(ProfileSnapshot(profileId: "p", isPremium: true))
        await settle()

        let sentBefore = client.sentMessages.count

        store.handle(.custom(id: "quiz_completed", arguments: ["goal": TestContent.goal, "minutes": 15]))

        #expect(client.sentMessages.count == sentBefore + 1)
        let values = try #require(client.sentMessages.last?["values"] as? [String: any Sendable])
        #expect(values["plan_ready"] as? Bool == true)
        #expect(values["is_premium"] as? Bool == true)
    }

    @Test func quizAnswersAreKeptForTheNextLaunch() async {
        let memory = IntroMemory.empty()
        let store = makeStore(memory: memory)
        await store.loadIntro()

        store.handle(.custom(id: "quiz_completed", arguments: ["goal": TestContent.otherGoal, "minutes": 30]))

        #expect(memory.answers == QuizAnswers(goalId: TestContent.otherGoal, minutes: 30))
    }

    @Test func unknownGoalIsReportedInTheLog() async {
        let store = makeStore()
        await store.loadIntro()

        store.handle(.custom(id: "quiz_completed", arguments: ["goal": TestContent.unknownGoal]))

        #expect(store.log.entries.contains { $0.kind == .problem && $0.name == "quiz_completed" })
    }

    @Test func otherCustomActionsAreOnlyLogged() async {
        let store = makeStore()
        await store.loadIntro()

        store.handle(.custom(id: "sign_in", arguments: nil))

        #expect(client.sentMessages.isEmpty)
        #expect(store.answers == nil)
        #expect(store.log.entries.first?.name == "sign_in")
    }

    // MARK: - Profile

    /// The presenter copies the profile ID from the Xcode console to mark the simulator as a test device.
    @Test func writesTheProfileIdToTheConsoleWhenItChanges() async {
        let console = ConsoleLines()
        let store = DemoStore(
            client: client, settings: .test(), memory: .empty(),
            links: .none,
            console: { console.lines.append($0) }
        )
        await store.start()

        client.sendProfile(ProfileSnapshot(profileId: "p1", isPremium: false))
        client.sendProfile(ProfileSnapshot(profileId: "p1", isPremium: true))
        client.sendProfile(ProfileSnapshot(profileId: "p2", isPremium: true))
        await settle()

        #expect(console.lines == ["Adapty profile ID: p1", "Adapty profile ID: p2"])
    }

    @Test func premiumBoughtWhileTheFlowIsOpenReachesTheFlow() async {
        let store = makeStore()
        await store.loadIntro()
        await settle()

        client.sendProfile(ProfileSnapshot(profileId: "p", isPremium: true))
        await settle()

        #expect(client.sentMessages.contains { ($0["values"] as? [String: any Sendable])?["is_premium"] as? Bool == true })
    }

    @Test func premiumLostWhileTheFlowIsOpenReachesTheFlow() async {
        let store = makeStore()
        await store.loadIntro()
        await settle()
        client.sendProfile(ProfileSnapshot(profileId: "p", isPremium: true))
        await settle()

        client.sendProfile(ProfileSnapshot(profileId: "p", isPremium: false))
        await settle()

        let values = client.sentMessages.last?["values"] as? [String: any Sendable]
        #expect(values?["is_premium"] as? Bool == false)
    }

    @Test func unchangedPremiumSendsNothing() async {
        let store = makeStore()
        await store.loadIntro()
        await settle()
        #expect(client.isListeningToProfile)

        client.sendProfile(ProfileSnapshot(profileId: "p", isPremium: false))
        await settle()
        #expect(store.profile != nil)
        #expect(client.sentMessages.isEmpty)

        client.sendProfile(ProfileSnapshot(profileId: "p", isPremium: true))
        await settle()
        let sent = client.sentMessages.count
        client.sendProfile(ProfileSnapshot(profileId: "p", isPremium: true))
        await settle()

        #expect(client.sentMessages.count == sent)
    }

    @Test func premiumChangeWithTheFlowClosedIsOnlyKept() async {
        let memory = IntroMemory.empty()
        memory.isIntroFinished = true
        let store = makeStore(memory: memory)
        await store.start()

        client.sendProfile(ProfileSnapshot(profileId: "p", isPremium: true))
        await settle()

        #expect(store.isPremium)
        #expect(client.sentMessages.isEmpty)
    }

    // MARK: - One flow at a time

    @Test func offerTappedWhileTheIntroLoadsDoesNotLoadASecondFlow() async {
        client.holdsFlow = true
        let store = makeStore()

        Task { await store.loadIntro() }
        await settle()
        Task { await store.openOffer() }
        await settle()
        client.releaseFlow()
        await settle()

        #expect(client.loadedPlacements == ["intro"])
    }

    @Test func doubleTapOnTheOfferLoadsItOnce() async {
        let memory = IntroMemory.empty()
        memory.isIntroFinished = true
        client.holdsFlow = true
        let store = makeStore(memory: memory)
        Task { await store.openOffer() }
        Task { await store.openOffer() }
        await settle()
        #expect(store.isOfferLoading)

        client.releaseFlow()
        await settle()
        #expect(client.loadedPlacements == ["home_offer"])
        #expect(!store.isOfferLoading)
    }

    @Test func closedFlowIsReleasedAfterItDisappears() async {
        let store = makeStore()
        await store.loadIntro()
        store.handle(.close)
        #expect(store.activeFlow != nil)

        store.flowDidDisappear()

        #expect(store.activeFlow == nil)
    }

    @Test func disappearWhileTheFlowIsShownKeepsIt() async {
        let store = makeStore()
        await store.loadIntro()

        store.flowDidDisappear()

        #expect(store.activeFlow != nil)
    }

    /// SwiftUI still needs the old flow while its cover slides away.
    @Test func closingFlowBlocksANewOneUntilItIsGone() async {
        let memory = IntroMemory.empty()
        memory.isIntroFinished = true
        let store = makeStore(memory: memory)
        await store.loadIntro()
        store.closeFlow()

        await store.openOffer()
        #expect(client.loadedPlacements == ["intro"])

        store.flowDidDisappear()
        await store.openOffer()
        #expect(client.loadedPlacements == ["intro", "home_offer"])
    }

    /// If SwiftUI never reports the closed flow gone, the buttons come back after a grace period.
    @Test func closedFlowStopsBlockingAfterTheGracePeriod() async {
        let memory = IntroMemory.empty()
        memory.isIntroFinished = true
        let store = makeStore(memory: memory, flowGoneGracePeriod: .milliseconds(10))
        await store.loadIntro()
        store.closeFlow()
        #expect(!store.canStartFlow)

        #expect(await eventually { store.canStartFlow })
        await store.openOffer()

        #expect(client.loadedPlacements == ["intro", "home_offer"])
    }

    /// The grace period of a closed flow must not drop the flow that opened after it.
    @Test func gracePeriodKeepsAFlowThatOpenedMeanwhile() async throws {
        let memory = IntroMemory.empty()
        memory.isIntroFinished = true
        let store = makeStore(memory: memory, flowGoneGracePeriod: .milliseconds(10))
        await store.loadIntro()
        store.closeFlow()
        store.flowDidDisappear()
        await store.openOffer()

        // Nothing to poll for: the test waits 50 times the grace period, so a timer that wrongly fired would have run.
        try await Task.sleep(for: .milliseconds(500))

        #expect(store.isFlowPresented)
        #expect(store.activeFlow?.isIntro == false)
    }

    /// The quiz buttons are off while a flow loads, is open or is closing, and while a restore runs: a tap would do nothing.
    @Test func flowCanStartOnlyWhenNothingElseRuns() async {
        let memory = IntroMemory.empty()
        memory.isIntroFinished = true
        client.holdsFlow = true
        let store = makeStore(memory: memory)
        #expect(store.canStartFlow)

        Task { await store.loadIntro() }
        await settle()
        #expect(!store.canStartFlow)

        client.releaseFlow()
        await settle()
        #expect(store.isFlowPresented)
        #expect(!store.canStartFlow)

        store.closeFlow()
        #expect(!store.canStartFlow)
        store.flowDidDisappear()
        #expect(store.canStartFlow)

        client.holdsRestore = true
        Task { await store.restorePurchases() }
        await settle()
        #expect(!store.canStartFlow)

        client.releaseRestore()
        await settle()
        #expect(store.canStartFlow)
    }

    @Test func flowCannotStartWithoutAKey() {
        #expect(!makeStore(settings: .test(key: "")).canStartFlow)
        #expect(!makeStore(settings: .test(key: "public_live_short")).canStartFlow)
    }

    /// The restore alert would be dropped under the flow's cover.
    @Test func restoreWaitsWhileAFlowLoadsOrIsOpen() async {
        let memory = IntroMemory.empty()
        memory.isIntroFinished = true
        client.holdsFlow = true
        let store = makeStore(memory: memory)
        #expect(store.canRestore)
        Task { await store.openOffer() }
        await settle()

        #expect(!store.canRestore)
        await store.restorePurchases()
        #expect(client.restoreCalls == 0)

        client.releaseFlow()
        await settle()
        #expect(store.isFlowPresented)
        #expect(!store.canRestore)
        await store.restorePurchases()
        #expect(client.restoreCalls == 0)

        store.closeFlow()
        store.flowDidDisappear()
        #expect(store.canRestore)
        await store.restorePurchases()
        #expect(client.restoreCalls == 1)
    }

    @Test func restoreCannotStartTwice() async {
        client.holdsRestore = true
        let store = makeStore()
        Task { await store.restorePurchases() }
        await settle()

        #expect(!store.canRestore)
        await store.restorePurchases()
        #expect(client.restoreCalls == 1)

        client.releaseRestore()
        await settle()
        #expect(store.canRestore)
    }

    /// The restore alert must not land on top of a quiz that opened meanwhile.
    @Test func retakeWaitsWhileARestoreRuns() async {
        let memory = IntroMemory.empty()
        memory.isIntroFinished = true
        client.holdsRestore = true
        let store = makeStore(memory: memory)
        Task { await store.restorePurchases() }
        await settle()
        #expect(store.isRestoring)

        await store.loadIntro()
        #expect(!client.loadedPlacements.contains("intro"))

        client.releaseRestore()
        await settle()
        #expect(!store.isRestoring)
    }

    // MARK: - Products

    /// A wrong product ID would otherwise retry every 2 seconds while the flow is open.
    @Test func productsAreRetriedAFewTimesPerFlow() async {
        let store = makeStore()
        await store.loadIntro()

        let answers = (1 ... 4).map { _ in store.productsFailedToLoad(FakeError()) }

        #expect(answers == [true, true, true, false])
        #expect(store.log.entries.filter { $0.name == "products" }.count == 1)
    }

    @Test func eachFlowGetsItsOwnProductRetries() async {
        let store = makeStore()
        await store.loadIntro()
        (1 ... 4).forEach { _ in _ = store.productsFailedToLoad(FakeError()) }
        store.closeFlow()
        store.flowDidDisappear()

        await store.openOffer()

        #expect(store.productsFailedToLoad(FakeError()))
        // The new flow writes its own problem.
        #expect(store.log.entries.filter { $0.name == "products" }.count == 2)
    }

    // MARK: - Errors from the open flow

    @Test func minorFlowErrorKeepsTheFlowOpen() async {
        let store = makeStore()
        await store.loadIntro()

        store.flowReportedError(AdaptyUIError.unsupportedURLScheme("ftp://x"))

        #expect(store.isFlowPresented)
        #expect(store.log.entries.first?.kind == .problem)
    }

    @Test(arguments: [
        (AdaptyUIError.adaptyUINotActivated, true),
        (AdaptyUIError.navigatorNotFound("main"), true),
        (AdaptyUIError.jsException("x"), false),
        (AdaptyUIError.invalidActionURL("x"), false),
        (AdaptyUIError.wrongAssetType("x"), false),
    ])
    func onlyErrorsThatBreakTheFlowCloseIt(error: AdaptyUIError, closes: Bool) {
        #expect(error.closesFlow == closes)
    }

    @Test func fatalFlowErrorClosesTheFlowAndSaysSo() async {
        let store = makeStore()
        await store.loadIntro()

        store.flowReportedError(AdaptyUIError.adaptyUINotActivated)

        #expect(!store.isFlowPresented)
        #expect(store.introState == .hidden)
        // An alert shown while the flow is still closing would be dropped.
        #expect(store.message == nil)

        store.flowDidDisappear()

        #expect(store.message != nil)
    }

    @Test func messageAfterAFlowIsShownOnce() async {
        let store = makeStore()
        await store.loadIntro()
        store.flowReportedError(AdaptyUIError.adaptyUINotActivated)

        store.flowDidDisappear()
        #expect(store.message?.title.en == "The flow stopped")

        store.message = nil
        store.flowDidDisappear()
        #expect(store.message == nil)
    }

    @Test func fatalErrorWithoutAnOpenFlowIsNotShownAfterTheNextOne() async {
        let store = makeStore()
        store.flowReportedError(AdaptyUIError.adaptyUINotActivated)

        await store.loadIntro()
        store.handle(.close)
        store.flowDidDisappear()

        #expect(store.message == nil)
    }

    @Test func fatalErrorInTheIntroBringsItBackOnTheNextLaunch() async {
        let memory = IntroMemory.empty()
        let store = makeStore(memory: memory)
        await store.loadIntro()

        store.flowReportedError(AdaptyUIError.adaptyUINotActivated)

        #expect(!memory.isIntroFinished)
    }

    @Test func fatalErrorInTheOfferLeavesTheIntroAlone() async {
        let memory = IntroMemory.empty()
        let store = makeStore(memory: memory)
        await store.openOffer()

        #expect(store.isFlowPresented)

        store.flowReportedError(AdaptyUIError.adaptyUINotActivated)

        #expect(!memory.isIntroFinished)
        #expect(!store.isFlowPresented)
    }

    // MARK: - Links

    @Test func inAppLinkOpensInsideTheApp() async throws {
        let url = try #require(URL(string: "https://example.com/terms"))
        var inApp: [URL] = []
        var external: [URL] = []
        let store = makeStore(links: LinkOpener(inApp: { inApp.append($0) }, external: { external.append($0) }))

        store.handle(.openURL(url: url, in: .inAppBrowser))
        #expect(inApp == [url])
        #expect(external.isEmpty)

        store.handle(.openURL(url: url, in: .externalBrowser))
        #expect(external == [url])
    }

    // MARK: - Premium content

    @Test func premiumCardsAreLockedOnlyWhenAnOfferCanUnlockThem() {
        let card = TestContent.premiumCard

        #expect(makeStore().isLocked(card))
        #expect(!makeStore(settings: .test(offerPlacementId: "")).isLocked(card))
        #expect(!makeStore(settings: .test(key: "")).isLocked(card))
    }

    @Test func offerBannerShowsOnlyWhenTheOfferCanOpen() {
        #expect(makeStore().showsOffer)
        #expect(!makeStore(settings: .test(offerPlacementId: "")).showsOffer)
        #expect(!makeStore(settings: .test(key: "")).showsOffer)
    }

    @Test func premiumUserSeesNoLocks() async {
        let card = TestContent.premiumCard
        let store = makeStore()
        await store.start()

        client.sendProfile(ProfileSnapshot(profileId: "p", isPremium: true))
        await settle()

        #expect(!store.isLocked(card))
        #expect(!store.showsOffer)
    }
}

@MainActor
final class ConsoleLines {
    var lines: [String] = []
}
