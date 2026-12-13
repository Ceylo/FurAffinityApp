//
//  ExclusiveDefaults.swift
//  FurAffinityTests
//

import FAKit
import Testing

/// Runs one test at a time, for whatever writes `Defaults` or creates a `Model`.
/// Android needs it even for unrelated keys: in its Foundation, a write made during the
/// settings store's first use reads back as the default.
struct ExclusiveDefaults: SuiteTrait, TestTrait, TestScoping {
    var isRecursive: Bool { true }

    @MainActor private static var last: Task<Void, Never>?

    @MainActor
    func provideScope(
        for test: Test, testCase: Test.Case?, performing function: @Sendable () async throws -> Void
    ) async throws {
        let previous = Self.last
        let (released, release) = AsyncStream<Void>.makeStream()
        Self.last = Task { for await _ in released {} }
        defer { release.finish() }
        await previous?.value

        #if FA_SKIP_MODULE
        // FurAffinityUIRoot sets it at app launch, which a test process never runs.
        FAAppVersion.override = "0.0"
        #endif
        try await function()
    }
}

extension Trait where Self == ExclusiveDefaults {
    static var exclusiveDefaults: Self { Self() }
}
