//
//  Event.Priority.swift
//  AdaptySDK
//
//  Created by Aleksei Valiano on 23.12.2026.
//

extension Event {
    /// rawValue is the sending order and the `priority` field sent to the backend: changing it changes the API.
    enum Priority: Int, CaseIterable {
        case high = 0
        case normal = 1
        case low = 2
        case system = 3
    }

    var priority: Priority {
        switch self {
        case .setExternalAttributionData,
             .setIntegrationIdentifiers: .high
        case .flowAnalytics: .low
        case .system: .system
        default: .normal
        }
    }
}
