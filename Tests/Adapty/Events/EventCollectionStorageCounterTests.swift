//
//  EventCollectionStorageCounterTests.swift
//  AdaptyTests
//

@testable import Adapty
import Foundation
import Testing

extension EventsTests {
    /// Serialized: both tests use the persisted `.high` events storage.
    @Suite("Counter of taken events", .serialized)
    @EventsManagerActor
    struct EventCollectionStorageCounterTests {
        private let storage = EventsStorage.byPriority[.high]!

        private func unpacked() async -> Event.Unpacked {
            await Event.Unpacked(
                event: .setIntegrationIdentifiers(.init(identifiers: [.appsflyerId("af")])),
                userId: AdaptyUserId(profileId: "profile-counter", customerId: nil),
                environment: Environment.initialTestEnvironment.value
            )
        }

        @Test("after a restart lastCounter is the counter returned by add, not the queue position")
        func lastCounterSurvivesRestart() async throws {
            storage.clear()
            defer { storage.clear() }

            // Previous launch: three events tracked and delivered.
            let previousLaunch = EventCollectionStorage(with: storage)
            for _ in 0 ..< 3 { try previousLaunch.add(await unpacked()) }
            let delivered = try #require(previousLaunch.getEvents(limit: 10, blackList: []))
            previousLaunch.subtract(newStartIndex: delivered.endIndex + 1)

            // New launch: the queue is empty, positions start from 0 again, counters do not.
            let currentLaunch = EventCollectionStorage(with: storage)
            let counter = try currentLaunch.add(await unpacked())
            let taken = try #require(currentLaunch.getEvents(limit: 10, blackList: []))

            #expect(counter == 3)
            #expect(taken.lastCounter == counter)
            #expect(taken.endIndex == 0)
        }

        @Test("clear drops events from memory too, so the next add does not persist them again")
        func clearDropsMemory() async throws {
            storage.clear()
            defer { storage.clear() }

            let collection = EventCollectionStorage(with: storage)
            for _ in 0 ..< 2 { try collection.add(await unpacked()) }
            let inFlight = try #require(collection.getEvents(limit: 10, blackList: []))

            collection.clear()
            #expect(collection.isEmpty)
            #expect(storage.events == nil)

            let counter = try collection.add(await unpacked())
            #expect(counter == 0)
            #expect(storage.events?.count == 1)

            // A send started before clear finishes: its indexes must not remove the new event.
            collection.subtract(newStartIndex: inFlight.endIndex + 1)
            let taken = try #require(collection.getEvents(limit: 10, blackList: []))
            #expect(taken.elements.count == 1)
            #expect(taken.lastCounter == counter)
        }

        @Test("a blacklisted last event still counts as taken")
        func lastCounterIncludesBlacklisted() async throws {
            storage.clear()
            defer { storage.clear() }

            let collection = EventCollectionStorage(with: storage)
            try collection.add(await unpacked())
            let last = try collection.add(await unpacked())
            let blackList: Set = [Event.setIntegrationIdentifiers(.init(identifiers: [])).name]
            let taken = try #require(collection.getEvents(limit: 10, blackList: blackList))

            #expect(taken.elements.isEmpty)
            #expect(taken.lastCounter == last)
        }
    }
}
