//
//  DemoStore.swift
//  AdaptyRecipes-SwiftUI
//
//  Loads the flows, answers their messages and keeps what the screens show.
//

import AdaptyUI
import SwiftUI

@MainActor
final class DemoStore: ObservableObject {
    enum IntroState: Equatable {
        case hidden
        case loading
        case failed(String)
    }

    struct ActiveFlow {
        /// Tells this flow from the next one, even when both come from the same placement.
        let id = UUID()
        let flow: LoadedFlow
        let isIntro: Bool
        /// Set by `quiz_completed`. From then on, the wheel updates the answers: it may still be settling after the tap,
        /// or the user may come back and change it. A value changed and left without a new tap is kept too.
        var hasQuizAnswer = false
        var configuration: AdaptyUI.FlowConfiguration? { flow.configuration }
    }

    struct Message: Identifiable {
        let id = UUID()
        let title: LocalizedText
        let text: String
    }

    enum PurchaseOutcome {
        case success(ProfileSnapshot)
        case pending
        case cancelled
    }

    let log: ExchangeLog
    let settings: DemoSettings
    var connection: DemoSettings.Connection { settings.connection }

    @Published private(set) var introState: IntroState = .hidden
    @Published private(set) var isFlowPresented = false
    /// Stays after the flow closes: the SDK still needs it during the closing animation.
    @Published private(set) var activeFlow: ActiveFlow?
    /// The placement whose flow is loading, if any. Only one flow loads at a time.
    @Published private(set) var loadingPlacementId: String?
    @Published private(set) var profile: ProfileSnapshot?
    @Published private(set) var answers: QuizAnswers?
    @Published private(set) var isRestoring = false
    @Published var message: Message?
    /// An alert on top of the open flow.
    @Published var flowMessage: Message?

    private let client: AdaptyClient
    private let memory: IntroMemory
    private let links: LinkOpener
    /// The launch work of `startOnce()`.
    private var launch: Task<Void, Never>?
    /// Shared by everything that needs the SDK, so it activates once.
    private var activation: Task<String?, Never>?
    private var isActivated = false
    /// Set once a preload has worked: a preload that failed is tried again at the next chance.
    private var didPreloadOffer = false
    /// One preload at a time: a second one would ask the server for the same flow again.
    private var isPreloadingOffer = false
    private let fallbackFile: URL?
    /// How long a closed flow may wait for SwiftUI to report it gone before the store lets it go anyway.
    private let flowGoneGracePeriod: Duration
    private var flowGoneFallback: Task<Void, Never>?
    private var profileListener: Task<Void, Never>?
    private var productFailures = 0
    /// The SDK retries every 2 seconds while the answer is true.
    private static let productRetries = 3
    /// Prints to the Xcode console. The presenter copies the profile ID from there to mark a test device.
    private let console: @MainActor (String) -> Void

    /// Waits until the flow is gone: SwiftUI drops an alert shown while a full screen cover is closing.
    /// It holds one alert, and the first one stays: it says why the flow closed.
    private var messageAfterFlow: Message?

    init(
        client: AdaptyClient, settings: DemoSettings, memory: IntroMemory, log: ExchangeLog = ExchangeLog(), links: LinkOpener,
        console: @escaping @MainActor (String) -> Void = { print($0) },
        fallbackFile: URL? = nil,
        flowGoneGracePeriod: Duration = .seconds(2)
    ) {
        self.flowGoneGracePeriod = flowGoneGracePeriod
        self.client = client
        self.settings = settings
        self.memory = memory
        self.log = log
        self.links = links
        self.console = console
        self.fallbackFile = fallbackFile
        if settings.connection == .ready {
            answers = memory.answers
            if !memory.isIntroFinished { introState = .loading }
        }
    }

    var selection: Selection { Selection(answers: answers) }
    var hasAnswers: Bool { answers != nil }
    var isPremium: Bool { profile?.isPremium ?? false }
    var isOfferLoading: Bool { loadingPlacementId == settings.offerPlacementId }
    var showsOffer: Bool { canShowOffer && !isPremium }
    /// The quiz buttons are off while another flow or a restore runs: a tap then would do nothing.
    var canStartFlow: Bool { connection == .ready && !isBusy }
    /// A restore waits for the flow: its alert would be dropped under the flow's cover.
    var canRestore: Bool { canStartFlow }

    /// A premium card is locked only while the offer can unlock it.
    func isLocked(_ item: DemoItem) -> Bool {
        item.isPremium && !isPremium && canShowOffer
    }

    private var canShowOffer: Bool { connection == .ready && settings.hasOffer }
    /// One flow at a time: a closing flow counts until SwiftUI reports it gone, and a restore blocks the quiz.
    private var isBusy: Bool { isFlowPresented || activeFlow != nil || loadingPlacementId != nil || isRestoring }

    // MARK: - Start

    /// Starts the store once, in a task the store owns: a view's `.task` is cancelled by a full screen cover
    /// and runs again after it closes.
    @discardableResult
    func startOnce() -> Task<Void, Never> {
        if let launch { return launch }
        let task = Task { [weak self] () -> Void in await self?.start() }
        launch = task
        return task
    }

    func start() async {
        guard connection == .ready else { return }
        if introState == .loading {
            // Preloads the offer once the quiz has loaded.
            await loadIntro()
        } else if await activate() == nil {
            await preloadOffer()
        }
    }

    /// Returns nil once the SDK is active, or the reason it is not.
    private func activate() async -> String? {
        if let activation { return await activation.value }

        let client = client
        let settings = settings
        let task = Task { [weak self] () -> String? in
            do {
                try await client.activate(settings)
            } catch {
                return Self.describe(error)
            }
            // Inside the task, so every caller that waits for the activation also gets the fallback file.
            await self?.didActivate()
            return nil
        }
        activation = task

        let failure = await task.value
        if let failure {
            log.problem("activate", failure)
            activation = nil
        }
        return failure
    }

    private func didActivate() async {
        isActivated = true
        log.add(.note, LocalizedText(en: "Adapty SDK activated", zh: "Adapty SDK 已激活").value)
        listenToProfile()
        await setFallbackFile()
    }

    /// The SDK shows a flow from this file when the Adapty servers do not answer and nothing is cached yet.
    private func setFallbackFile() async {
        guard let fallbackFile else { return }
        do {
            try await client.setFallback(fileURL: fallbackFile)
            log.add(.note, LocalizedText(en: "Fallback file loaded", zh: "备用文件已加载").value, ["file": fallbackFile.lastPathComponent])
        } catch {
            log.problem("fallback", Self.describe(error))
        }
    }

    /// Warms the cache with the offer's flow, so it opens quickly. The layout comes from the disk cache or the fallback file.
    /// Runs after the launch, a quiz, an opened offer and a restore from the Profile screen, once the SDK is active,
    /// until one preload works: then not again in this launch.
    private func preloadOffer() async {
        guard settings.hasOffer, isActivated, !didPreloadOffer, !isPreloadingOffer else { return }
        isPreloadingOffer = true
        defer { isPreloadingOffer = false }
        do {
            try await client.preloadFlows(placementIds: [settings.offerPlacementId])
            didPreloadOffer = true
            log.add(.note, LocalizedText(en: "Offer preloaded", zh: "优惠已预加载").value, ["placement": settings.offerPlacementId])
        } catch {
            log.problem(settings.offerPlacementId, Self.describe(error))
        }
    }

    private func listenToProfile() {
        guard profileListener == nil else { return }
        let updates = client.profileUpdates()
        profileListener = Task { [weak self] in
            for await profile in updates {
                self?.profileChanged(profile)
            }
        }
    }

    /// A purchase or a restore can change premium while a flow is open: the result screen reads it.
    private func profileChanged(_ newProfile: ProfileSnapshot) {
        if newProfile.profileId != profile?.profileId {
            console("Adapty profile ID: \(newProfile.profileId)")
        }
        let wasPremium = isPremium
        profile = newProfile
        guard isFlowPresented, isPremium != wasPremium, let flow = activeFlow?.flow else { return }
        let values: [String: any Sendable] = [FlowContract.PlanReady.isPremium: isPremium]
        flow.sendAppMessage(FlowContract.SetVariables.message(values))
        log.add(.toFlow, FlowContract.SetVariables.type, values)
    }

    // MARK: - Intro

    /// Loads the flow from the server every time, so a new published version shows up without a restart.
    func loadIntro() async {
        guard canStartFlow else { return }
        await presentIntro()
        // After the quiz, so the two requests do not compete.
        await preloadOffer()
    }

    private func presentIntro() async {
        let isRetake = memory.isIntroFinished
        introState = .loading
        loadingPlacementId = settings.introPlacementId
        defer { loadingPlacementId = nil }

        if let failure = await activate() {
            introFailed(failure, isRetake: isRetake)
            return
        }
        do {
            present(try await loadFlow(placementId: settings.introPlacementId, fromCache: false), isIntro: true)
        } catch {
            log.problem(settings.introPlacementId, Self.describe(error))
            introFailed(Self.describe(error), isRetake: isRetake)
        }
    }

    func skipIntro() {
        introState = .hidden
    }

    /// On the first launch the error replaces the splash. On a retake the main screen stays.
    private func introFailed(_ reason: String, isRetake: Bool) {
        guard isRetake else {
            introState = .failed(reason)
            return
        }
        introState = .hidden
        message = Message(
            title: .init(en: "Could not load the quiz", zh: "无法加载问答"),
            text: Self.seeDataExchange(placementId: settings.introPlacementId)
        )
    }

    // MARK: - Offer

    /// The banner and the locked cards that call it exist only while the offer can open.
    func openOffer() async {
        guard connection == .ready, settings.hasOffer, !isBusy else { return }
        await presentOffer()
        // After a launch without a network, this can be the first activation that worked.
        await preloadOffer()
    }

    private func presentOffer() async {
        loadingPlacementId = settings.offerPlacementId
        defer { loadingPlacementId = nil }

        // A failed activation is already in the log.
        guard await activate() == nil else {
            offerFailed()
            return
        }
        do {
            present(try await loadFlow(placementId: settings.offerPlacementId, fromCache: true), isIntro: false)
        } catch {
            log.problem(settings.offerPlacementId, Self.describe(error))
            offerFailed()
        }
    }

    private func offerFailed() {
        message = Message(
            title: .init(en: "Could not load the offer", zh: "无法加载优惠"),
            text: Self.seeDataExchange(placementId: settings.offerPlacementId)
        )
    }

    // MARK: - The open flow

    /// The quiz comes from the server, so a live edit shows up. The offer comes from the cache first.
    private func loadFlow(placementId: String, fromCache: Bool) async throws -> LoadedFlow {
        let flow = try await client.loadFlow(placementId: placementId, fromCache: fromCache)
        log.add(.note, LocalizedText(en: "Flow loaded", zh: "流程已加载").value, ["placement": placementId, "flow": flow.name])
        return flow
    }

    private func present(_ flow: LoadedFlow, isIntro: Bool) {
        activeFlow = ActiveFlow(flow: flow, isIntro: isIntro)
        // An alert left from the last flow must not show up over this one.
        flowMessage = nil
        productFailures = 0
        isFlowPresented = true
    }

    func handle(_ action: AdaptyUI.Action) {
        switch action {
        case .close:
            log.add(.fromFlow, "close")
            closeFlow()
        case let .openURL(url, presentation):
            log.add(.fromFlow, "open_url", ["url": url.absoluteString])
            switch presentation {
            case .inAppBrowser: links.inApp(url)
            case .externalBrowser: links.external(url)
            }
        case let .custom(id, arguments):
            log.add(.fromFlow, id, arguments)
            if id == FlowContract.QuizCompleted.actionId {
                finishQuiz(FlowContract.QuizCompleted.answers(from: arguments))
            }
        }
    }

    /// Answers at once: the flow applies a value sent during its own actions once they finish.
    private func finishQuiz(_ newAnswers: QuizAnswers) {
        if Selection(answers: newAnswers).goal == nil {
            let known = DemoContent.goals.map(\.id).joined(separator: ", ")
            log.problem(
                FlowContract.QuizCompleted.actionId,
                "goal is \(newAnswers.goalId ?? "missing"), expected one of: \(known)"
            )
        }
        activeFlow?.hasQuizAnswer = true
        reply(to: newAnswers)
    }

    /// The wheel reports `minutes` only once it stops. A quick tap on the flow's button sends `quiz_completed`
    /// with the old minutes, and the new ones come a moment later: the app then answers again with the new count,
    /// so the result screen and the main screen agree. The same happens when the user goes back to the wheel and turns it,
    /// even if they then close the quiz without a new tap. Before `quiz_completed` the element's own message is enough.
    func minutesPicked(_ minutes: Int) {
        guard isFlowPresented, activeFlow?.hasQuizAnswer == true,
              var newAnswers = answers, newAnswers.minutes != minutes else { return }
        newAnswers.minutes = minutes
        reply(to: newAnswers)
    }

    /// Keeps the answers and sends the flow the count for them.
    private func reply(to newAnswers: QuizAnswers) {
        answers = newAnswers
        memory.answers = newAnswers

        let values = FlowContract.PlanReady.values(for: Selection(answers: newAnswers), isPremium: isPremium)
        activeFlow?.flow.sendAppMessage(FlowContract.SetVariables.message(values))
        log.add(.toFlow, FlowContract.SetVariables.type, values)
    }

    /// The flow asked to close, or the user finished it.
    func closeFlow() {
        dismissFlow(finishesIntro: true)
    }

    func flowDidDisappear() {
        guard !isFlowPresented else { return }
        flowGoneFallback?.cancel()
        flowGoneFallback = nil
        activeFlow = nil
        if let messageAfterFlow {
            message = messageAfterFlow
            self.messageAfterFlow = nil
        }
    }

    func flowReportedError(_ error: AdaptyUIError) {
        log.problem("flow", Self.describe(error))
        guard error.closesFlow, isFlowPresented else { return }
        dismissFlow(finishesIntro: false)
        messageAfterFlow = Message(
            title: .init(en: "The flow stopped", zh: "流程已停止"),
            text: LocalizedText(en: "Open it again. The details are in Profile > Data exchange.", zh: "请重新打开。详情见“我的 > 数据交换”。").value
        )
    }

    /// Asks the SDK to try again a few times per flow, and writes the problem once.
    func productsFailedToLoad(_ error: any Error) -> Bool {
        productFailures += 1
        if productFailures == 1 {
            log.problem("products", Self.describe(error))
        }
        return productFailures <= Self.productRetries
    }

    private func dismissFlow(finishesIntro: Bool) {
        guard isFlowPresented else { return }
        if finishesIntro, activeFlow?.isIntro == true {
            memory.isIntroFinished = true
        }
        // The splash stays under the flow until now, so the main screen does not flash while the flow opens.
        introState = .hidden
        isFlowPresented = false
        expectFlowGone()
    }

    /// A closed flow blocks the next one until SwiftUI reports it gone. If that report never comes,
    /// the store lets the flow go after a grace period, so the flow buttons do not stay dead until a relaunch.
    private func expectFlowGone() {
        guard let id = activeFlow?.id else { return }
        let gracePeriod = flowGoneGracePeriod
        flowGoneFallback?.cancel()
        flowGoneFallback = Task { [weak self] in
            do { try await Task.sleep(for: gracePeriod) } catch { return }
            // Defence in depth: flowDidDisappear cancels this task, and no new flow opens while the closed one is kept,
            // so the ID check only matters if the cancellation comes after the sleep has already ended.
            guard let self, !self.isFlowPresented, self.activeFlow?.id == id else { return }
            // Shows in Data exchange which path let the flow go.
            self.log.add(.note, LocalizedText(en: "Flow released after the grace period", zh: "宽限期后已释放流程").value)
            self.flowDidDisappear()
        }
    }

    // MARK: - Purchases

    func purchaseFinished(_ outcome: PurchaseOutcome) {
        switch outcome {
        case let .success(profile):
            log.add(.fromFlow, "purchase", ["result": "success"])
            self.profile = profile
            if !profile.isPremium {
                log.problem("purchase", "The purchase did not unlock the access level \(settings.accessLevelId). Link the product to it in Adapty, or check AppConfig.accessLevelId.")
                let notActive = Message(title: .init(en: "Premium is not active", zh: "高级版未开通"), text: Self.premiumNotUnlocked)
                // A flow on screen or still closing shows it once it is gone: SwiftUI drops an alert shown while the cover
                // is closing. Without a flow, a pending message would wait for the next one, so it is shown at once.
                if activeFlow != nil {
                    messageAfterFlow = messageAfterFlow ?? notActive
                } else {
                    message = notActive
                }
            }
            closeFlow()
        case .pending:
            log.add(.fromFlow, "purchase", ["result": "pending"])
        case .cancelled:
            log.add(.fromFlow, "purchase", ["result": "cancelled"])
        }
    }

    func restoreFinished(_ profile: ProfileSnapshot) {
        self.profile = profile
        log.add(.fromFlow, "restore", ["premium": isPremium])
        if isPremium {
            closeFlow()
        } else {
            showFromFlow(Self.nothingToRestore)
        }
    }

    /// `name` is "purchase" or "restore".
    func flowActionFailed(_ name: String, _ error: any Error) {
        log.problem(name, Self.describe(error))
        showFromFlow(name == "restore" ? Self.restoreFailed : Self.purchaseFailed)
    }

    /// Over the flow while it is open. A purchase or a restore can end after the user closed the flow: the alert then
    /// waits until the flow is gone, as SwiftUI drops an alert shown while the cover is closing, or shows at once without a flow.
    private func showFromFlow(_ alert: Message) {
        if isFlowPresented {
            flowMessage = alert
        } else if activeFlow != nil {
            messageAfterFlow = messageAfterFlow ?? alert
        } else {
            message = alert
        }
    }

    func restorePurchases() async {
        guard canRestore else { return }
        await restore()
        // After a launch without a network, this can be the first activation that worked.
        await preloadOffer()
    }

    private func restore() async {
        isRestoring = true
        defer { isRestoring = false }
        // A failed activation is already in the log.
        guard await activate() == nil else {
            message = Self.restoreFailed
            return
        }
        do {
            profile = try await client.restorePurchases()
            log.add(.note, "restore", ["premium": isPremium])
            message = isPremium ? Self.restored : Self.nothingToRestore
        } catch {
            log.problem("restore", Self.describe(error))
            message = Self.restoreFailed
        }
    }

    // MARK: - Texts

    private static let restored = Message(
        title: .init(en: "Purchases restored", zh: "购买已恢复"),
        text: LocalizedText(en: "Premium is active.", zh: "高级版已开通。").value
    )

    private static let nothingToRestore = Message(
        title: .init(en: "Nothing to restore", zh: "没有可恢复的购买"),
        text: LocalizedText(en: "There is no active subscription.", zh: "当前没有生效中的订阅。").value
    )

    /// The raw error is hard to read on a projector: the alerts point to the log, which keeps it.
    private static let tryAgain = LocalizedText(
        en: "Try again. The details are in Profile > Data exchange.",
        zh: "请重试。详情见“我的 > 数据交换”。"
    ).value

    private static let restoreFailed = Message(title: .init(en: "Could not restore purchases", zh: "无法恢复购买"), text: tryAgain)

    private static let purchaseFailed = Message(title: .init(en: "Could not complete the purchase", zh: "无法完成购买"), text: tryAgain)

    private static let premiumNotUnlocked = LocalizedText(
        en: "The purchase went through, but it did not unlock Premium. The details are in Profile > Data exchange.",
        zh: "购买已完成，但高级版未能开通。详情见“我的 > 数据交换”。"
    ).value

    private static func seeDataExchange(placementId: String) -> String {
        LocalizedText(
            en: "Check the placement “\(placementId)” in Adapty. The details are in Profile > Data exchange.",
            zh: "请在 Adapty 中检查版位“\(placementId)”。详情见“我的 > 数据交换”。"
        ).value
    }

    /// The text of an error, with the SDK key cut short: the screen and the log can end up on a projector.
    static func describe(_ error: any Error) -> String {
        String(describing: error).replacingOccurrences(
            of: #"public_live_[A-Za-z0-9._-]+"#,
            with: "public_live_…",
            options: .regularExpression
        )
    }
}

extension AdaptyUIError {
    /// Whether the flow can no longer be used. Other errors leave a working flow on screen.
    var closesFlow: Bool {
        switch self {
        case .platformNotSupported, .adaptyNotActivated, .adaptyUINotActivated, .activateOnce, .webKit, .navigatorNotFound:
            true
        case .wrongComponentType, .wrongAssetType, .jsException, .invalidActionURL, .unsupportedURLScheme:
            false
        }
    }
}

extension DemoStore {
    /// The store the app runs with: the real SDK and the settings from AppConfig.
    static func live() -> DemoStore {
        let log = ExchangeLog()
        let settings = DemoSettings.app
        let resolver = DemoElementsResolver(log: log)
        let store = DemoStore(
            client: LiveAdaptyClient(accessLevelId: settings.accessLevelId, elementsResolver: resolver),
            settings: settings,
            memory: IntroMemory(settings: settings),
            log: log,
            links: .live,
            fallbackFile: Bundle.main.url(forResource: "fallback", withExtension: "json")
        )
        // The SDK client needs the resolver before the store exists, so the store is set afterwards.
        resolver.store = store
        return store
    }
}
