@testable import Adapty
import Foundation
import Testing

@Suite("Profile updates stream")
@AdaptyActor
struct ProfileUpdatesTests {
    @Test("Every subscriber gets each profile and a new one starts with the latest")
    func multicastAndReplay() async throws {
        let updates = ProfileUpdates()
        var first = updates.subscribe().makeAsyncIterator()
        var second = updates.subscribe().makeAsyncIterator()

        updates.send(try profile("a"))
        #expect(await first.next()?.profileId == "a")
        #expect(await second.next()?.profileId == "a")

        updates.send(try profile("b"))
        #expect(await first.next()?.profileId == "b")

        var late = updates.subscribe().makeAsyncIterator()
        #expect(await late.next()?.profileId == "b")
        #expect(await second.next()?.profileId == "b")
    }

    @Test("A slow subscriber skips to the newest profile")
    func slowSubscriber() async throws {
        let updates = ProfileUpdates()
        var iterator = updates.subscribe().makeAsyncIterator()

        updates.send(try profile("a"))
        updates.send(try profile("b"))
        updates.send(try profile("c"))
        #expect(await iterator.next()?.profileId == "c")
    }

    @Test("A reset forgets the latest profile, so a new subscriber does not start with it")
    func resetForgetsLatest() throws {
        let updates = ProfileUpdates()
        updates.send(try profile("a"))
        updates.reset()
        #expect(updates.latest == nil)
    }

    private func profile(_ id: String) throws -> AdaptyProfile {
        try Json(data: Data(#"{"profile_id": "\#(id)", "segment_hash": "segment"}"#.utf8)).decode(AdaptyProfile.self)
    }
}
