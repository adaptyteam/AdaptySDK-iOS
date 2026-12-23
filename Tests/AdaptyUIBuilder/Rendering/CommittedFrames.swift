//
//  CommittedFrames.swift
//  AdaptyTests
//

#if canImport(UIKit)

import Testing
import UIKit

/// What a user can see: the state after every Core Animation commit, and how many display frames
/// each state lasted. Never forces a layout. iOS 26 applies a pending SwiftUI update in
/// `layoutIfNeeded()`, iOS 18 only in a run loop observer before the commit.
@MainActor
final class CommittedFrames<State: Equatable>: NSObject {
    /// Distinct consecutive states in commit order; the first one is the state at the start.
    private(set) var states: [State]
    /// The committed state at every display frame since the start.
    private(set) var frames: [State] = []

    private let state: @MainActor () -> State
    private var observer: CFRunLoopObserver?
    private var link: CADisplayLink?

    init(_ state: @escaping @MainActor () -> State) {
        self.state = state
        states = [state()]
        super.init()
        // Core Animation commits in an observer of order 2000000: this one runs after it.
        let activities = CFRunLoopActivity.beforeWaiting.rawValue | CFRunLoopActivity.exit.rawValue
        observer = CFRunLoopObserverCreateWithHandler(nil, activities, true, .max) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.committed() }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        link = CADisplayLink(target: self, selector: #selector(tick))
        link?.add(to: .main, forMode: .common)
    }

    func stop() {
        CFRunLoopObserverInvalidate(observer)
        link?.invalidate()
    }

    /// Runs until `count` more display frames came.
    func wait(frames count: Int) async throws {
        let target = frames.count + count
        try await pollUntil(timeout: .seconds(5)) { frames.count >= target }
    }

    private func committed() {
        let current = state()
        if current != states.last { states.append(current) }
    }

    @objc private func tick() {
        frames.append(states[states.count - 1])
    }
}

#endif
