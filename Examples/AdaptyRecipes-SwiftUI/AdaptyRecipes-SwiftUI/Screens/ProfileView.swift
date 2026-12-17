//
//  ProfileView.swift
//  AdaptyRecipes-SwiftUI
//

import SwiftUI
import UIKit

struct ProfileView: View {
    @EnvironmentObject private var store: DemoStore
    @State private var isIdCopied = false
    @State private var copyCount = 0

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent(LocalizedText(en: "Premium", zh: "高级版").value) {
                        Text(store.isPremium
                            ? .init(en: "Active", zh: "已开通")
                            : .init(en: "Not active", zh: "未开通"))
                    }
                    Button {
                        Task { await store.restorePurchases() }
                    } label: {
                        HStack {
                            Text(.init(en: "Restore purchases", zh: "恢复购买"))
                            if store.isRestoring {
                                Spacer()
                                ProgressView()
                            }
                        }
                    }
                    .disabled(!store.canRestore)
                    Button { Task { await store.loadIntro() } } label: {
                        Text(store.hasAnswers
                            ? .init(en: "Retake the quiz", zh: "重新答题")
                            : .init(en: "Take the quiz", zh: "开始答题"))
                    }
                    .disabled(!store.canStartFlow)
                }

                Section {
                    NavigationLink {
                        ExchangeLogView(log: store.log)
                    } label: {
                        Text(.init(en: "Data exchange", zh: "数据交换"))
                    }
                } footer: {
                    Text(.init(
                        en: "What the flow and the app told each other.",
                        zh: "流程与应用之间传递的数据。"
                    ))
                }

                if let profileId = store.profile?.profileId {
                    Section {
                        Button {
                            UIPasteboard.general.string = profileId
                            isIdCopied = true
                            copyCount += 1
                            UIAccessibility.post(notification: .announcement, argument: LocalizedText(en: "Copied", zh: "已复制").value)
                        } label: {
                            Text(verbatim: profileId).font(.footnote.monospaced())
                        }
                        // A new copy restarts the wait: SwiftUI cancels the previous task when the id changes.
                        .task(id: copyCount) {
                            guard copyCount > 0 else { return }
                            do { try await Task.sleep(for: .seconds(2)) } catch { return }
                            isIdCopied = false
                        }
                    } header: {
                        Text(.init(en: "Adapty profile ID", zh: "Adapty 用户 ID"))
                    } footer: {
                        Text(isIdCopied
                            ? .init(en: "Copied", zh: "已复制")
                            : .init(en: "Tap to copy", zh: "点击复制"))
                    }
                }
            }
            .navigationTitle(LocalizedText(en: "Profile", zh: "我的").value)
        }
    }
}
