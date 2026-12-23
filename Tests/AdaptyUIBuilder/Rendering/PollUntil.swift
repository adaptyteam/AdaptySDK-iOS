//
//  PollUntil.swift
//  AdaptyTests
//

import Testing

/// Lets SwiftUI and the main queue run until `condition` holds.
///
/// `timeout` counts progress, not only time: in the full run another suite can hold the main actor
/// for a minute, and nothing the condition waits for happens meanwhile. One turn therefore costs at
/// most `longestTurn`, so a wait of 3 s has at least 60 turns and still ends.
@MainActor
func pollUntil(
    timeout: Duration = .seconds(3),
    sourceLocation: SourceLocation = #_sourceLocation,
    _ condition: () -> Bool
) async throws {
    let longestTurn = Duration.milliseconds(50)
    var waited = Duration.zero
    while !condition() {
        guard waited < timeout else {
            // Thrown so that a test does not go on to index into state that never arrived.
            throw PollTimeout(timeout: timeout, sourceLocation: sourceLocation)
        }
        let start = ContinuousClock.now
        try await Task.sleep(for: .milliseconds(10))
        waited += min(ContinuousClock.now - start, longestTurn)
    }
}

private struct PollTimeout: Error, CustomStringConvertible {
    let timeout: Duration
    let sourceLocation: SourceLocation
    var description: String { "condition not met within \(timeout) of main actor turns at \(sourceLocation)" }
}
