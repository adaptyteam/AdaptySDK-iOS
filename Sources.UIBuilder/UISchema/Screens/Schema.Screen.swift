//
//  Schema.Screen.swift
//  AdaptyUIBuilder
//
//  Created by Aleksei Valiano on 28.03.2024
//

import Foundation

extension Schema {
    struct Screen: Sendable {
        let id: String
        let background: [AlignedElement]?
        let overlay: [AlignedElement]?
        let screenActions: ScreenActions

        let mainPane: Pane?
        let footerPane: Pane?
        let layoutBehaviour: LayoutBehaviour
        let footerMaxHeight: Unit
        let contentScrollValue: Variable?
        let footerScrollValue: Variable?
    }
}

extension Schema.Screen {
    static let defaultFooterMaxHeight = Schema.Unit.screen(1)
}

extension Schema.ConfigurationBuilder {
    @inlinable
    func convertScreen(_ from: Schema.Screen) throws(Schema.Error) -> VC.Screen {
        var taskStack: TasksStack = []
        if let pane = from.mainPane {
            planPane(pane, &taskStack)
        }
        if let pane = from.footerPane {
            planPane(pane, &taskStack)
        }

        if let array = from.background {
            for overlay in array.reversed() {
                taskStack.append(.planElement(overlay.content))
            }
        }

        if let array = from.overlay {
            for overlay in array.reversed() {
                taskStack.append(.planElement(overlay.content))
            }
        }
        var result = try startTasks(&taskStack)
        return try buildScreen(from, &result)
    }

    private func buildScreen(
        _ from: Schema.Screen,
        _ result: inout BuildResult
    ) throws(Schema.Error) -> VC.Screen {
        var elementIndices = result.elementIndices

        var mainPane: VC.Screen.Pane?
        if let pane = from.mainPane {
            mainPane = try buildPane(pane, &elementIndices)
        }

        var footerPane: VC.Screen.Pane?
        if let pane = from.footerPane {
            footerPane = try buildPane(pane, &elementIndices)
        }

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
            id: from.id,
            poolElements: result.poolElements,
            background: background,
            overlay: overlay,
            screenActions: from.screenActions,
            mainPane: mainPane,
            footerPane: footerPane,
            layoutBehaviour: from.layoutBehaviour,
            footerMaxHeight: from.footerMaxHeight,
            contentScrollValue: from.contentScrollValue,
            footerScrollValue: from.footerScrollValue
        )
    }
}

extension Schema.Screen: DecodableWithConfiguration {
    enum CodingKeys: String, CodingKey {
        case layoutBehaviour = "layout_behaviour"
        case mainPane = "main"
        case footerPane = "footer"
        case footerMaxHeight = "footer_max_height"
        case background
        case overlay

        case contentScrollValue = "content_scroll_value"
        case footerScrollValue = "footer_scroll_value"
    }

    init(from decoder: any Decoder, configuration: Schema.InternalDecodingConfiguration) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        let screenId =
            if let value = configuration.insideScreenId {
                value
            } else {
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Unknown screen id"))
            }

        let mainPane = try container.decodeIfExist(Pane.self, forKey: .mainPane, configuration: configuration)
        let footerPane = try container.decodeIfExist(Pane.self, forKey: .footerPane, configuration: configuration)

        guard mainPane != nil || footerPane != nil else {
            throw DecodingError.dataCorrupted(.init(
                codingPath: decoder.codingPath,
                debugDescription: "Screen must define at least one of `main` or `footer`"
            ))
        }

        try self.init(
            id: screenId,
            background: container.decodeIfExist([Schema.AlignedElement].self, forKey: .background, configuration: configuration),
            overlay: container.decodeIfExist([Schema.AlignedElement].self, forKey: .overlay, configuration: configuration),
            screenActions: Schema.ScreenActions(from: decoder),
            mainPane: mainPane,
            footerPane: footerPane,
            layoutBehaviour: container.decode(LayoutBehaviour.self, forKey: .layoutBehaviour),
            footerMaxHeight: container.decodeIfPresent(Schema.Unit.self, forKey: .footerMaxHeight) ?? Self.defaultFooterMaxHeight,
            contentScrollValue: container.decodeIfPresent(Schema.Variable.self, forKey: .contentScrollValue),
            footerScrollValue: container.decodeIfPresent(Schema.Variable.self, forKey: .footerScrollValue)
        )
    }
}
