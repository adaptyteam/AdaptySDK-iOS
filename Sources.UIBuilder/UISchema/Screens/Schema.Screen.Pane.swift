//
//  Schema.Screen.Pane.swift
//  AdaptyUIBuilder
//
//  Created by Aleksei Valiano on 09.12.2026.
//

import Foundation

extension Schema.Screen {
    struct Pane: Sendable {
        let background: [Schema.AlignedElement]?
        let content: Schema.AlignedElement
        let overlay: [Schema.AlignedElement]?
        let scrollBehaviour: ScrollBehaviour
    }
}

extension Schema.ConfigurationBuilder {
    /// Plans the elements in the order `buildPane` pops them.
    @inlinable
    func planPane(_ from: Schema.Screen.Pane, _ taskStack: inout TasksStack) {
        taskStack.append(.planElement(from.content.content))

        if let array = from.background {
            for item in array.reversed() {
                taskStack.append(.planElement(item.content))
            }
        }

        if let array = from.overlay {
            for item in array.reversed() {
                taskStack.append(.planElement(item.content))
            }
        }
    }

    func buildPane(
        _ from: Schema.Screen.Pane,
        _ elementIndices: inout [VC.ElementIndex]
    ) throws(Schema.Error) -> VC.Screen.Pane {
        let content = try VC.AlignedElement(
            horizontalAlignment: from.content.horizontalAlignment,
            verticalAlignment: from.content.verticalAlignment,
            content: elementIndices.pop()
        )

        var background: [VC.AlignedElement]?
        if let from = from.background, from.isNotEmpty {
            background = try convertAlignedElements(
                from,
                elementIndices.pop(from.count)
            )
            if background.isEmpty {
                background = nil
            }
        }

        var overlay: [VC.AlignedElement]?
        if let from = from.overlay, from.isNotEmpty {
            overlay = try convertAlignedElements(
                from,
                elementIndices.pop(from.count)
            )
            if overlay.isEmpty {
                overlay = nil
            }
        }

        return .init(
            background: background,
            content: content,
            overlay: overlay,
            scrollBehaviour: from.scrollBehaviour
        )
    }
}

extension Schema.Screen.Pane: DecodableWithConfiguration {
    enum CodingKeys: String, CodingKey {
        case background
        case content
        case overlay
        case scrollBehaviour = "scroll_behaviour"
    }

    init(from decoder: any Decoder, configuration: Schema.InternalDecodingConfiguration) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        // `content` may be a bare Element (it always has `type`, an AlignedElement never does).
        let content: Schema.AlignedElement =
            if try container.nestedContainer(keyedBy: Schema.Element.CodingKeys.self, forKey: .content).contains(.type) {
                try Schema.AlignedElement(
                    horizontalAlignment: Schema.AlignedElement.default.horizontalAlignment,
                    verticalAlignment: Schema.AlignedElement.default.verticalAlignment,
                    content: container.decode(Schema.Element.self, forKey: .content, configuration: configuration)
                )
            } else {
                try container.decode(Schema.AlignedElement.self, forKey: .content, configuration: configuration)
            }

        try self.init(
            background: container.decodeIfExist([Schema.AlignedElement].self, forKey: .background, configuration: configuration),
            content: content,
            overlay: container.decodeIfExist([Schema.AlignedElement].self, forKey: .overlay, configuration: configuration),
            scrollBehaviour: container.decodeIfPresent(Schema.Screen.ScrollBehaviour.self, forKey: .scrollBehaviour) ?? .auto
        )
    }
}
