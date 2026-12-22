//
//  GlobalResolver.swift
//  AdaptyTests
//

#if canImport(UIKit)

@testable import AdaptyUIBuilder

@MainActor
private var isGlobalResolverHeld = false

/// Runs `body` with `resolver` as the process-wide global one. Suites run in parallel, so tests
/// that keep it across a suspension take turns.
@MainActor
func withGlobalResolver(
    _ resolver: (any AdaptyUICustomElementsResolver)?,
    _ body: () async throws -> Void
) async throws {
    while isGlobalResolverHeld {
        try await Task.sleep(for: .milliseconds(10))
    }
    isGlobalResolverHeld = true
    let saved = AdaptyUIBuilder.customElementsResolver
    AdaptyUIBuilder.setCustomElementsResolver(resolver)
    defer {
        AdaptyUIBuilder.setCustomElementsResolver(saved)
        isGlobalResolverHeld = false
    }
    try await body()
}

#endif
