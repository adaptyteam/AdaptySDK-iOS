//
//  ExchangeLogView.swift
//  AdaptyRecipes-SwiftUI
//

import SwiftUI

struct ExchangeLogView: View {
    @ObservedObject var log: ExchangeLog

    var body: some View {
        List(log.entries) { entry in
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: entry.kind.symbol)
                    .font(.title3.bold())
                    .foregroundColor(entry.kind.color)
                    .frame(width: 28)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(entry.kind.title).font(.subheadline).foregroundColor(.mutedForeground)
                    Text(verbatim: entry.name).font(.body.monospaced().bold())
                    if let values = entry.values {
                        Text(verbatim: values).font(.callout.monospaced())
                    }
                }
                Spacer(minLength: 0)
                Text(entry.date, format: .dateTime.hour().minute().second())
                    .font(.footnote.monospacedDigit())
                    .foregroundColor(.mutedForeground)
            }
            .padding(.vertical, 4)
            // One swipe reads one message.
            .accessibilityElement(children: .combine)
        }
        .overlay {
            if log.entries.isEmpty {
                Text(.init(
                    en: "Nothing yet. Open a flow to see the messages.",
                    zh: "暂无记录。打开流程后即可在这里看到消息。"
                ))
                .foregroundColor(.mutedForeground)
                .multilineTextAlignment(.center)
                .padding(32)
            }
        }
        .navigationTitle(LocalizedText(en: "Data exchange", zh: "数据交换").value)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private extension ExchangeEntry.Kind {
    var symbol: String {
        switch self {
        case .fromFlow: "arrow.right"
        case .toFlow: "arrow.left"
        case .note: "info.circle"
        case .problem: "exclamationmark.triangle.fill"
        }
    }

    var color: Color {
        switch self {
        case .fromFlow: .accentForeground
        case .toFlow: .blue
        case .note: .secondary
        case .problem: .red
        }
    }

    var title: LocalizedText {
        switch self {
        case .fromFlow: .init(en: "Flow to app", zh: "流程 → 应用")
        case .toFlow: .init(en: "App to flow", zh: "应用 → 流程")
        case .note: .init(en: "Info", zh: "信息")
        case .problem: .init(en: "Problem", zh: "错误")
        }
    }
}
