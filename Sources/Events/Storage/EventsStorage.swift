//
//  EventsStorage.swift
//  AdaptySDK
//
//  Created by Aleksei Valiano on 07.10.2022.
//

import Foundation

private let log = Log.storage

@EventsManagerActor
final class EventsStorage {
    static let byPriority = Dictionary(uniqueKeysWithValues: Event.Priority.allCases.map {
        ($0, EventsStorage(priority: $0))
    })

    private static let userDefaults = Storage.userDefaults

    private let priority: Event.Priority

    var eventsCount: Int
    var events: [Data]?

    private init(priority: Event.Priority) {
        self.priority = priority
        self.eventsCount = Self.userDefaults.integer(forKey: priority.counterKey)
        self.events = Self.userDefaults.object(forKey: priority.eventsKey) as? [Data]
    }

    func incrementEventCount() {
        let nextValue = eventsCount + 1
        Self.userDefaults.set(nextValue, forKey: priority.counterKey)
        eventsCount = nextValue
        log.debug("Save \(priority.prefix)Event Counter = \(nextValue) success.")
    }

    func setEvents(_ value: [Data]) {
        Self.userDefaults.set(value, forKey: priority.eventsKey)
        events = value
        log.debug("Save \(priority.prefix)Events success.")
    }

    func clear() {
        Self.userDefaults.removeObject(forKey: priority.counterKey)
        Self.userDefaults.removeObject(forKey: priority.eventsKey)
        events = nil
        eventsCount = 0
    }
}

private extension Event.Priority {
    var prefix: String {
        switch self {
        case .high: "High"
        case .normal: ""
        case .low: "Low"
        case .system: "SysLog"
        }
    }

    var eventsKey: String {
        "AdaptySDK_Cached_\(prefix)Events"
    }

    var counterKey: String {
        "AdaptySDK_\(prefix)Event_Counter"
    }
}

