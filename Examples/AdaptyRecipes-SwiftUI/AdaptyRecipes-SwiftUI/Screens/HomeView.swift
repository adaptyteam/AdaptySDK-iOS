//
//  HomeView.swift
//  AdaptyRecipes-SwiftUI
//

import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var store: DemoStore
    @State private var path: [String] = []

    var body: some View {
        let selection = store.selection

        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HomeHeader(selection: selection)

                    if store.connection != .ready {
                        ConnectCard(isKeyInvalid: store.connection == .invalidKey).padding(.horizontal, 20)
                    }
                    if store.hasAnswers {
                        SelectionCards(items: selection.items)
                    }
                    if store.showsOffer {
                        OfferBanner().padding(.horizontal, 20)
                    }
                    AllItems().padding(.horizontal, 20)
                }
                .padding(.bottom, 24)
            }
            .navigationTitle(DemoContent.appName.value)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(DemoContent.accentColor, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .navigationDestination(for: String.self) { id in
                if let item = DemoContent.items.first(where: { $0.id == id }) {
                    ItemDetailView(item: item)
                }
            }
        }
        // New quiz answers give a new main screen: a recipe opened before is no longer what the user expects.
        .onChange(of: store.answers) { _ in path = [] }
    }
}

/// The answer of the quiz, large enough to see from the last row.
private struct HomeHeader: View {
    @EnvironmentObject private var store: DemoStore
    let selection: Selection

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .lastTextBaseline, spacing: 12) {
                Text(verbatim: "\(selection.items.count)")
                    .font(.system(size: 104, weight: .bold))
                    .contentTransition(.numericText())
                VStack(alignment: .leading, spacing: 0) {
                    Text(selection.items.count == 1 ? DemoContent.itemOne : DemoContent.itemMany)
                    if let minutes = selection.minutes {
                        Text(.init(en: "up to \(minutes) min", zh: "\(minutes) 分钟以内"))
                    }
                }
                .font(.title2.weight(.semibold))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            // Trims the empty space under the large number.
            .padding(.bottom, -14)
            .accessibilityElement(children: .combine)

            if let goal = selection.goal {
                Text(.init(en: "Your goal: \(goal.title.en)", zh: "你的目标：\(goal.title.zh)"))
            }

            if store.connection == .ready {
                Button { Task { await store.loadIntro() } } label: {
                    Text(store.hasAnswers
                        ? .init(en: "Retake the quiz", zh: "重新答题")
                        : .init(en: "Take the quiz", zh: "开始答题"))
                        .font(.body.weight(.semibold))
                        .foregroundColor(DemoContent.accentColor)
                        .padding(.horizontal, 18)
                        .frame(minHeight: 44)
                        .background(Capsule().fill(.white))
                }
                .disabled(!store.canStartFlow)
                // The white capsule does not dim by itself.
                .opacity(store.canStartFlow ? 1 : 0.5)
            }
        }
        .foregroundColor(.white)
        .padding(.horizontal, 20)
        .padding(.top, 4)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity, alignment: .leading)
        // Extends the color above the content for overscroll.
        .background(DemoContent.accentColor.padding(.top, -1000))
        .animation(.default, value: selection.items.count)
    }
}

private struct SelectionCards: View {
    let items: [DemoItem]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(items) { item in
                    ItemLink(item: item) {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(alignment: .top) {
                                Text(item.emoji).font(.system(size: 52)).accessibilityHidden(true)
                                Spacer()
                                LockIcon(item: item)
                            }
                            Spacer(minLength: 8)
                            Text(item.title).font(.callout.bold()).fixedSize(horizontal: false, vertical: true)
                            MinutesText(minutes: item.minutes)
                        }
                        .multilineTextAlignment(.leading)
                        .padding(14)
                        .frame(width: 156, alignment: .leading)
                        .frame(minHeight: 172)
                        .background(RoundedRectangle(cornerRadius: 20).fill(DemoContent.accentColor.opacity(0.1)))
                    }
                }
            }
            .padding(.horizontal, 20)
        }
    }
}

private struct OfferBanner: View {
    @EnvironmentObject private var store: DemoStore

    var body: some View {
        Button { Task { await store.openOffer() } } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(DemoContent.offerTitle).font(.headline)
                    Text(DemoContent.offerSubtitle).font(.subheadline)
                }
                Spacer()
                if store.isOfferLoading {
                    ProgressView().tint(.black)
                } else {
                    Text(.init(en: "Open", zh: "查看"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .background(Capsule().fill(Color.black.opacity(0.88)))
                }
            }
            .multilineTextAlignment(.leading)
            .foregroundColor(.black)
            .padding(18)
            .frame(minHeight: 76)
            .background(RoundedRectangle(cornerRadius: 20).fill(DemoContent.offerColor))
        }
        .buttonStyle(.plain)
        // Off while a flow loads, is open or is closing, or a restore runs: a tap would do nothing. The spinner still shows.
        .disabled(!store.canStartFlow)
    }
}

private struct AllItems: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(DemoContent.allItemsTitle).font(.title2.bold()).padding(.bottom, 6)
            ForEach(DemoContent.items) { item in
                ItemLink(item: item) {
                    HStack(spacing: 12) {
                        Text(item.emoji).font(.title).accessibilityHidden(true)
                        Text(item.title).multilineTextAlignment(.leading)
                        Spacer()
                        MinutesText(minutes: item.minutes)
                        LockIcon(item: item)
                    }
                    .frame(minHeight: 52)
                    .contentShape(Rectangle())
                }
            }
        }
    }
}

/// The steps to connect Adapty. Visible until there is a valid key in AppConfig.swift.
private struct ConnectCard: View {
    let isKeyInvalid: Bool

    private let steps: [LocalizedText] = [
        .init(
            en: "Copy the public SDK key from your Adapty app settings to AppConfig.swift.",
            zh: "从 Adapty 应用设置中复制 SDK 公钥，填入 AppConfig.swift。"
        ),
        .init(
            en: "Ask your AI agent to build a quiz flow for your product. AGENTS.md tells it how.",
            zh: "让 AI 助手为你的产品搭建问答流程，AGENTS.md 中有说明。"
        ),
        .init(en: "Run the app again.", zh: "重新运行应用。"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(isKeyInvalid
                ? .init(en: "This does not look like a public SDK key", zh: "这似乎不是 SDK 公钥")
                : .init(en: "Connect your Adapty account", zh: "连接你的 Adapty 账户"))
                .font(.title3.bold())
            if isKeyInvalid {
                Text(.init(
                    en: "Check that you copied the whole public key. It starts with public_live_.",
                    zh: "请确认复制了完整的公钥，它以 public_live_ 开头。"
                ))
            }
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(verbatim: "\(index + 1).").font(.body.bold().monospacedDigit()).foregroundColor(.accentForeground)
                    Text(step)
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 20).fill(DemoContent.accentColor.opacity(0.1)))
    }
}

/// Opens the card, or the offer if the card is premium and the user is not.
private struct ItemLink<Content: View>: View {
    @EnvironmentObject private var store: DemoStore
    let item: DemoItem
    @ViewBuilder let content: () -> Content

    var body: some View {
        Group {
            if store.isLocked(item) {
                Button { Task { await store.openOffer() } } label: { content() }
                    .disabled(!store.canStartFlow)
                    .accessibilityHint(LocalizedText(en: "Opens the offer", zh: "查看优惠").value)
            } else {
                NavigationLink(value: item.id) { content() }
            }
        }
        .buttonStyle(.plain)
    }
}

private struct LockIcon: View {
    @EnvironmentObject private var store: DemoStore
    let item: DemoItem

    var body: some View {
        if store.isLocked(item) {
            Image(systemName: "lock.fill")
                .foregroundColor(.mutedForeground)
                .accessibilityLabel(LocalizedText(en: "Premium", zh: "高级版").value)
        }
    }
}

struct MinutesText: View {
    let minutes: Int

    var body: some View {
        Text(.init(en: "\(minutes) min", zh: "\(minutes) 分钟"))
            .font(.subheadline)
            .foregroundColor(.mutedForeground)
    }
}
