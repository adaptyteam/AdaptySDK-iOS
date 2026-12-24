//
//  EventsManager.swift
//  AdaptySDK
//
//  Created by Aleksei Valiano on 13.10.2022.
//

import Foundation

private let log = Log.events

@EventsManagerActor
final class EventsManager {
    static var shared: EventsManager?

    private enum Constants {
        static let sendingLimitEvents = 500
        static let delayedSendInterval: AdaptyDuration = .seconds(1)
        static let nextBatchInterval: AdaptyDuration = .seconds(1)
        static let retryAfterErrorInterval: AdaptyDuration = .seconds(20)
    }

    private let eventStorageByPriority: [Event.Priority: EventCollectionStorage]
    private let allEventStorages: [EventCollectionStorage]
    private let highPriorityStorageIndex: Int?

    private var configuration = EventsBackendConfiguration()
    private var backendSession: Backend.EventsExecutor?
    private var sending: Bool = false
    private var delayedSendTask: Task<Void, Never>?
    /// Bumped by clear(): a send started before it must not signal counters from before the reset.
    private var generation = 0

    nonisolated let highPriorityEventsSentSignals: AsyncStream<Int>
    private nonisolated let highPriorityEventsSentSignalsContinuation: AsyncStream<Int>.Continuation

    init() {
        (highPriorityEventsSentSignals, highPriorityEventsSentSignalsContinuation) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
        eventStorageByPriority = EventsStorage.byPriority.mapValues { EventCollectionStorage(with: $0) }
        let sortedStorages = eventStorageByPriority.sorted { $0.key.rawValue < $1.key.rawValue }
        allEventStorages = sortedStorages.map(\.value)
        highPriorityStorageIndex = sortedStorages.firstIndex { $0.key == .high }
    }

    func set(backend: Backend) async {
        backendSession = backend.createEventsExecutor()
        let state = await backend.networkManager.currentState
        configuration = .init(state)
        guard allEventStorages.hasEvents || configuration.isExpired else { return }
        needSendEvents()
    }

    func clear() {
        generation += 1
        allEventStorages.forEach { $0.clear() }
    }

    @discardableResult
    func trackEvent(_ unpacked: Event.Unpacked) throws(EventsError) -> Int? {
        guard !configuration.blacklist.contains(unpacked.event.name) else {
            return nil
        }

        let counter: Int?
        do {
            let eventStorage = eventStorageByPriority[unpacked.event.priority]
            counter = try eventStorage?.add(unpacked)
        } catch {
            let error = EventsError.encoding(error)
            log.error(error.description)
            throw error
        }

        switch unpacked.event.priority {
        case .high, .normal, .low: needSendEvents()
        case .system: needSendEventsLater()
        }
        return unpacked.event.priority == .high ? counter : nil
    }

    private func hasEvents() -> Bool {
        allEventStorages.hasEvents
    }

    /// Waits for more events to send them in one request; an urgent event sends everything at once.
    private func needSendEventsLater() {
        guard backendSession != nil, !sending, delayedSendTask == nil else { return }
        delayedSendTask = Task { @EventsManagerActor [weak self] in
            try? await Task.sleep(duration: Constants.delayedSendInterval)
            guard !Task.isCancelled else { return }
            self?.needSendEvents()
        }
    }

    private func needSendEvents() {
        delayedSendTask?.cancel()
        delayedSendTask = nil
        guard let backendSession, !sending else { return }

        sending = true

        Task.detached(priority: .utility) { @EventsManagerActor @Sendable [weak self] in
            defer { self?.sending = false }
            while !Task.isCancelled {
                let interval: AdaptyDuration
                do throws(EventsError) {
                    try await self?.sendEvents(backendSession)

                    guard self?.hasEvents() ?? false else { return }
                    interval = Constants.nextBatchInterval

                } catch {
                    guard !error.isInterrupted else { return }
                    interval = Constants.retryAfterErrorInterval
                }

                try await Task.sleep(duration: interval)
            }
        }
    }

    private func sendEvents(_ session: Backend.EventsExecutor) async throws(EventsError) {
        let currentState = await session.manager.fetchCurrentState()
        configuration = .init(currentState)

        let events = allEventStorages.getEvents(
            limit: Constants.sendingLimitEvents,
            blackList: configuration.blacklist
        )
        let generation = generation

        if events.elements.isNotEmpty {
            try await session.sendEvents(
                userId: ProfileStorage.userId,
                events: events.elements
            )
        }

        allEventStorages.subtract(taken: events.taken)

        if generation == self.generation, let index = highPriorityStorageIndex, let high = events.taken[index] {
            highPriorityEventsSentSignalsContinuation.yield(high.lastCounter)
        }
    }
}

@EventsManagerActor
private extension [EventCollectionStorage] {
    var hasEvents: Bool {
        contains { $0.isNotEmpty }
    }

    typealias Taken = (endIndex: Int, lastCounter: Int)

    func getEvents(limit: Int, blackList: Set<String>) -> (elements: [Data], taken: [Taken?]) {
        var limit = limit
        let initResult = (elements: [Data](), taken: [Taken?]())
        return reduce(initResult) { result, storage in
            guard limit > 0,
                  let (elements, endIndex, lastCounter) = storage.getEvents(limit: limit, blackList: blackList)
            else {
                return (result.elements, result.taken + [nil])
            }

            limit -= elements.count
            return (result.elements + elements, result.taken + [(endIndex, lastCounter)])
        }
    }

    func subtract(taken: [Taken?]) {
        for (taken, storage) in zip(taken, self) {
            guard let taken else { continue }
            storage.subtract(newStartIndex: taken.endIndex + 1)
        }
    }
}
