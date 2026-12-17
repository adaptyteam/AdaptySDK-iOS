//
//  ItemDetailView.swift
//  AdaptyRecipes-SwiftUI
//

import SwiftUI

struct ItemDetailView: View {
    let item: DemoItem

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(item.emoji).font(.system(size: 96)).accessibilityHidden(true)
                    Text(item.title).font(.largeTitle.bold())
                    MinutesText(minutes: item.minutes)
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text(DemoContent.detailsTitle).font(.title2.bold())
                    ForEach(Array(item.details.enumerated()), id: \.offset) { _, detail in
                        Text(detail)
                    }
                }

                VStack(alignment: .leading, spacing: 14) {
                    Text(DemoContent.stepsTitle).font(.title2.bold())
                    ForEach(Array(item.steps.enumerated()), id: \.offset) { index, step in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text(verbatim: "\(index + 1)")
                                .font(.title3.bold().monospacedDigit())
                                .foregroundColor(.accentForeground)
                            Text(step)
                        }
                    }
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationBarTitleDisplayMode(.inline)
    }
}
