//
//  RootView.swift
//  AdaptyRecipes-SwiftUI
//

import Adapty
import AdaptyUI
import SwiftUI

struct RootView: View {
    @EnvironmentObject private var store: DemoStore

    var body: some View {
        ZStack {
            TabView {
                HomeView()
                    .tabItem { Label(DemoContent.appName.value, systemImage: "square.grid.2x2.fill") }
                ProfileView()
                    .tabItem { Label(LocalizedText(en: "Profile", zh: "我的").value, systemImage: "person.fill") }
            }
            // The splash and the error cover the tabs: VoiceOver must not reach what is under them.
            .accessibilityHidden(store.introState != .hidden)

            switch store.introState {
            case .hidden:
                EmptyView()
            case .loading:
                SplashView().accessibilityAddTraits(.isModal)
            case let .failed(error):
                IntroErrorView(error: error).accessibilityAddTraits(.isModal)
            }
        }
        .flow(
            isPresented: Binding(
                get: { store.isFlowPresented },
                set: { if !$0 { store.closeFlow() } }
            ),
            flowConfiguration: store.activeFlow?.configuration,
            didDisappear: { store.flowDidDisappear() },
            didPerformAction: { store.handle($0) },
            didFinishPurchase: { _, result in store.purchaseFinished(DemoStore.PurchaseOutcome(result, accessLevelId: store.settings.accessLevelId)) },
            didFailPurchase: { _, error in store.flowActionFailed("purchase", error) },
            didFinishRestore: { store.restoreFinished(ProfileSnapshot($0, accessLevelId: store.settings.accessLevelId)) },
            didFailRestore: { store.flowActionFailed("restore", $0) },
            didReceiveError: { store.flowReportedError($0) },
            didFailLoadingProducts: { store.productsFailedToLoad($0) },
            showAlertItem: $store.flowMessage,
            showAlertBuilder: { $0.alert }
        )
        .alert(item: $store.message) {
            $0.alert
        }
    }
}

struct SplashView: View {
    var body: some View {
        ZStack {
            DemoContent.accentColor.ignoresSafeArea()
            VStack(spacing: 16) {
                Text(DemoContent.appEmoji).font(.system(size: 96)).accessibilityHidden(true)
                Text(DemoContent.appName).font(.largeTitle.bold())
                ProgressView().tint(.white).padding(.top, 8)
            }
            .foregroundColor(.white)
        }
    }
}

/// Tells exactly what the app asked for, so that a wrong key or placement is easy to fix.
struct IntroErrorView: View {
    @EnvironmentObject private var store: DemoStore
    let error: String

    private let checks: [LocalizedText] = [
        .init(en: "The device is online.", zh: "设备已联网。"),
        .init(
            en: "The placement type is Flow, and its ID is exactly the same as in AppConfig.swift.",
            zh: "版位类型为 Flow，且 ID 与 AppConfig.swift 中完全一致。"
        ),
        .init(
            en: "The SDK key is from the same Adapty app as the placement.",
            zh: "SDK 公钥与版位属于同一个 Adapty 应用。"
        ),
        .init(
            en: "A Flow Builder flow is published and added to the placement.",
            zh: "版位中已添加并发布了 Flow Builder 流程。"
        ),
        .init(
            en: "In mainland China, set useChinaCluster to true in AppConfig.swift.",
            zh: "如在中国大陆运行，请在 AppConfig.swift 中将 useChinaCluster 设为 true。"
        ),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text(.init(en: "The flow did not load", zh: "流程加载失败")).font(.largeTitle.bold())

                VStack(alignment: .leading, spacing: 4) {
                    Text(.init(en: "Placement ID", zh: "版位 ID")).foregroundColor(.mutedForeground)
                    Text(verbatim: store.settings.introPlacementId).font(.title3.monospaced().bold())
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text(.init(en: "Check that:", zh: "请检查：")).font(.headline)
                    ForEach(checks, id: \.en) { check in
                        Label { Text(check) } icon: { Image(systemName: "circle").foregroundColor(.secondary) }
                    }
                }

                VStack(spacing: 10) {
                    Button { Task { await store.loadIntro() } } label: {
                        Text(.init(en: "Try again", zh: "重试")).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    Button { store.skipIntro() } label: {
                        Text(.init(en: "Continue without the quiz", zh: "跳过问答")).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
                .controlSize(.large)

                Text(verbatim: error)
                    .font(.footnote.monospaced())
                    .foregroundColor(.mutedForeground)
                    .textSelection(.enabled)
            }
            .padding(24)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .background(Color(.systemBackground).ignoresSafeArea())
    }
}

private extension DemoStore.Message {
    /// The button is set here: the app bundle has no Chinese localization, so the system "OK" stays English.
    var alert: Alert {
        Alert(title: Text(title), message: Text(text), dismissButton: .default(Text(.init(en: "OK", zh: "好"))))
    }
}
