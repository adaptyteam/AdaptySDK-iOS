//
//  DemoStore.swift
//  AdaptyRecipes-SwiftUI
//
//  Loads the flows, answers their messages and keeps what the screens show.
//

import Adapty
import AdaptyUI
import SwiftUI
import UIKit

@MainActor
final class DemoStore: ObservableObject {
    enum Connection {
        case notConfigured
        case invalidKey
        case ready
    }

    enum IntroState: Equatable {
        case hidden
        case loading
        case failed(String)
    }

    struct ActiveFlow {
        let configuration: AdaptyUI.FlowConfiguration
        let isIntro: Bool
    }

    struct Message: Identifiable {
        let id = UUID()
        let title: LocalizedText
        let text: String
    }

    let log = ExchangeLog()
    let connection: Connection

    @Published private(set) var introState: IntroState = .hidden
    @Published private(set) var isFlowPresented = false
    /// Stays after the flow closes: the SDK still needs it during the closing animation.
    @Published private(set) var activeFlow: ActiveFlow?
    @Published private(set) var isOfferLoading = false
    @Published private(set) var profile: AdaptyProfile?
    @Published private(set) var answers: QuizAnswers?
    @Published var message: Message?
    /// An alert on top of the open flow.
    @Published var flowMessage: Message?

    private let memory: IntroMemory
    private var isActivated = false
    private var replyTask: Task<Void, Never>?

    init() {
        connection = Self.checkConnection()
        memory = IntroMemory()
        answers = connection == .ready ? memory.answers : nil
        if connection == .ready, !memory.isIntroFinished {
            introState = .loading
        }
    }

    var selection: Selection { Selection(answers: answers) }
    var hasAnswers: Bool { answers != nil }
    var isPremium: Bool { profile?.accessLevels[AppConfig.accessLevelId]?.isActive ?? false }
    var showsOffer: Bool { connection == .ready && !AppConfig.offerPlacementId.isEmpty && !isPremium }

    // MARK: - Start

    func start() async {
        guard connection == .ready, !isActivated else { return }

        guard await activate() else { return }
        if introState == .loading {
            await loadIntro()
        }
        // The stream also delivers the profile after purchases.
        for await profile in Adapty.profileUpdates {
            self.profile = profile
        }
    }

    private func activate() async -> Bool {
        guard !isActivated else { return true }
        do {
            let configuration = AdaptyConfiguration
                .builder(withAPIKey: AppConfig.adaptyPublicKey)
                .with(serverCluster: AppConfig.useChinaCluster ? .cn : .default)
                .with(logLevel: .info)
                .build()

            try await Adapty.activate(with: configuration)
            try await AdaptyUI.activate()
            AdaptyUI.setCustomElementsResolver(DemoElementsResolver(log: log))
            isActivated = true
            log.add(.note, "Adapty SDK \(Adapty.SDKVersion)")
            return true
        } catch {
            fail("activate", error)
            return false
        }
    }

    private static func checkConnection() -> Connection {
        let key = AppConfig.adaptyPublicKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if key.isEmpty { return .notConfigured }
        // The SDK stops a debug build if the key has another format.
        return key.hasPrefix("public_live_") && key.count >= 41 ? .ready : .invalidKey
    }

    // MARK: - Intro

    /// Loads the flow from the server every time, so a new published version shows up without a restart.
    func loadIntro() async {
        guard connection == .ready, !isFlowPresented else { return }
        introState = .loading
        guard await activate() else { return }
        do {
            activeFlow = try await ActiveFlow(
                configuration: loadFlow(placementId: AppConfig.introPlacementId),
                isIntro: true
            )
            isFlowPresented = true
        } catch {
            fail(AppConfig.introPlacementId, error)
        }
    }

    func skipIntro() {
        introState = .hidden
    }

    private func fail(_ name: String, _ error: any Error) {
        let text = Self.describe(error)
        log.problem(name, text)
        introState = .failed(text)
    }

    // MARK: - Offer

    func openOffer() async {
        guard connection == .ready else {
            message = Message(
                title: .init(en: "Adapty is not connected", zh: "尚未连接 Adapty"),
                text: LocalizedText(
                    en: "Add your public SDK key to AppConfig.swift to show an offer here.",
                    zh: "在 AppConfig.swift 中填写你的 SDK 公钥，即可在此展示优惠。"
                ).value
            )
            return
        }
        guard !AppConfig.offerPlacementId.isEmpty else {
            message = Message(
                title: .init(en: "No offer placement", zh: "未设置优惠版位"),
                text: LocalizedText(
                    en: "Add offerPlacementId to AppConfig.swift.",
                    zh: "请在 AppConfig.swift 中填写 offerPlacementId。"
                ).value
            )
            return
        }
        guard !isOfferLoading, !isFlowPresented else { return }

        isOfferLoading = true
        defer { isOfferLoading = false }
        do {
            activeFlow = try await ActiveFlow(
                configuration: loadFlow(placementId: AppConfig.offerPlacementId),
                isIntro: false
            )
            isFlowPresented = true
        } catch {
            log.problem(AppConfig.offerPlacementId, Self.describe(error))
            message = Message(
                title: .init(en: "Could not load the offer", zh: "无法加载优惠"),
                text: LocalizedText(
                    en: "Check the placement \(AppConfig.offerPlacementId). The details are in Profile > Data exchange.",
                    zh: "请检查版位 \(AppConfig.offerPlacementId)。详情见“我的 > 数据交换”。"
                ).value
            )
        }
    }

    private func loadFlow(placementId: String) async throws -> AdaptyUI.FlowConfiguration {
        let flow = try await Adapty.getFlow(placementId: placementId)
        let configuration = try await AdaptyUI.getFlowConfiguration(
            forFlow: flow,
            preferredLocales: Locale.preferredLanguages
        )
        log.add(.note, "Flow loaded", ["placement": placementId, "flow": flow.name])
        return configuration
    }

    // MARK: - Messages from the open flow

    func handle(_ action: AdaptyUI.Action) {
        switch action {
        case .close:
            log.add(.fromFlow, "close")
            closeFlow()
        case let .openURL(url, _):
            log.add(.fromFlow, "open_url", ["url": url.absoluteString])
            UIApplication.shared.open(url)
        case let .custom(id, arguments):
            log.add(.fromFlow, id, arguments)
            if id == FlowContract.QuizCompleted.actionId {
                finishQuiz(FlowContract.QuizCompleted.answers(from: arguments))
            }
        }
    }

    private func finishQuiz(_ newAnswers: QuizAnswers) {
        if Selection(answers: newAnswers).goal == nil {
            let known = DemoContent.goals.map(\.id).joined(separator: ", ")
            log.problem(
                FlowContract.QuizCompleted.actionId,
                "goal is \(newAnswers.goalId ?? "missing"), expected one of: \(known)"
            )
        }
        answers = newAnswers
        memory.answers = newAnswers

        let values: [String: any Sendable] = [
            FlowContract.PlanReady.matchCount: Selection(answers: newAnswers).items.count,
            FlowContract.PlanReady.isReady: true,
        ]
        let configuration = activeFlow?.configuration
        replyTask?.cancel()
        replyTask = Task {
            try? await Task.sleep(for: FlowContract.PlanReady.delay)
            guard !Task.isCancelled else { return }
            configuration?.sendAppMessage(["type": "set_variables", "values": values])
            log.add(.toFlow, "set_variables", values)
        }
    }

    func closeFlow() {
        guard isFlowPresented else { return }
        replyTask?.cancel()
        if activeFlow?.isIntro == true {
            memory.isIntroFinished = true
        }
        // The splash stays under the flow until now, so the main screen does not flash while the flow opens.
        introState = .hidden
        isFlowPresented = false
    }

    func purchaseFinished(_ result: AdaptyPurchaseResult) {
        switch result {
        case let .success(profile, _):
            log.add(.fromFlow, "purchase", ["result": "success"])
            self.profile = profile
            closeFlow()
        case .pending:
            log.add(.fromFlow, "purchase", ["result": "pending"])
        case .userCancelled:
            log.add(.fromFlow, "purchase", ["result": "cancelled"])
        }
    }

    func restoreFinished(_ profile: AdaptyProfile) {
        self.profile = profile
        log.add(.fromFlow, "restore", ["premium": isPremium])
        if isPremium {
            closeFlow()
        } else {
            flowMessage = Self.nothingToRestore
        }
    }

    func flowActionFailed(_ name: String, _ error: any Error) {
        log.problem(name, Self.describe(error))
        flowMessage = Message(title: .init(en: "Something went wrong", zh: "出错了"), text: Self.describe(error))
    }

    func flowFailed(_ error: any Error) {
        log.problem("flow", Self.describe(error))
        replyTask?.cancel()
        isFlowPresented = false
        introState = .hidden
    }

    // MARK: - Profile

    func restorePurchases() async {
        guard connection == .ready else { return }
        do {
            profile = try await Adapty.restorePurchases()
            log.add(.note, "restore", ["premium": isPremium])
            if !isPremium { message = Self.nothingToRestore }
        } catch {
            log.problem("restore", Self.describe(error))
            message = Message(title: .init(en: "Could not restore", zh: "无法恢复购买"), text: Self.describe(error))
        }
    }

    private static let nothingToRestore = Message(
        title: .init(en: "Nothing to restore", zh: "没有可恢复的购买"),
        text: LocalizedText(en: "There is no active subscription.", zh: "没有有效的订阅。").value
    )

    private static func describe(_ error: any Error) -> String {
        (error as? AdaptyError)?.description ?? error.localizedDescription
    }
}

/// Remembers the finished intro for each key and placement.
/// After you change the key, the app shows the intro again.
private struct IntroMemory {
    private let prefix = "demo.\(AppConfig.adaptyPublicKey.suffix(12)).\(AppConfig.introPlacementId)"

    var isIntroFinished: Bool {
        get { UserDefaults.standard.bool(forKey: prefix + ".finished") }
        nonmutating set { UserDefaults.standard.set(newValue, forKey: prefix + ".finished") }
    }

    var answers: QuizAnswers? {
        get {
            UserDefaults.standard.data(forKey: prefix + ".answers")
                .flatMap { try? JSONDecoder().decode(QuizAnswers.self, from: $0) }
        }
        nonmutating set {
            UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: prefix + ".answers")
        }
    }
}
