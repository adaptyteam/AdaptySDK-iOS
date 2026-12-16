//
//  Adapty+ProfileUpdates.swift
//  AdaptySDK
//

import Foundation

public extension Adapty {
    /// A stream of `AdaptyProfile` updates.
    ///
    /// Each access returns a new independent stream, so any number of subscribers on any actors can listen at once.
    /// A new stream starts with the latest known profile, if there is one; a slow subscriber skips to the newest profile.
    ///
    /// ```swift
    /// for await profile in Adapty.profileUpdates { ... }
    /// ```
    nonisolated static var profileUpdates: AsyncStream<AdaptyProfile> {
        ProfileUpdates.shared.subscribe()
    }

    /// The latest profile sent to `profileUpdates`, `nil` until the first one.
    package nonisolated static var profileLatest: AdaptyProfile? {
        ProfileUpdates.shared.latest
    }
}

final class ProfileUpdates: @unchecked Sendable {
    static let shared = ProfileUpdates()

    private let lock = NSLock()
    private var _latest: AdaptyProfile?
    private var _continuations: [UUID: AsyncStream<AdaptyProfile>.Continuation] = [:]

    var latest: AdaptyProfile? {
        lock.withLock { _latest }
    }

    func subscribe() -> AsyncStream<AdaptyProfile> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let id = UUID()
            continuation.onTermination = { [weak self] _ in
                guard let self else { return }
                lock.withLock { _ = _continuations.removeValue(forKey: id) }
            }
            // yield under the lock so a concurrent send cannot be overtaken by the older `latest`
            lock.withLock {
                _continuations[id] = continuation
                if let _latest { continuation.yield(_latest) }
            }
        }
    }


    func reset() {
        lock.withLock { _latest = nil }
    }

    @AdaptyActor
    func send(_ profile: AdaptyProfile) {
        Adapty.callDelegate { $0.didLoadLatestProfile(profile) }
        lock.withLock {
            _latest = profile
            for continuation in _continuations.values {
                continuation.yield(profile)
            }
        }
    }
}
