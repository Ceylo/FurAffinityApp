//
//  CloudflareChallengeCoordinatorTests.swift
//  FAKitTests
//
//  Created by Ceylo on 31/05/2026.
//

import Testing
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import FAKit

/// Drives the coordinator's two-stage state machine deterministically: the parked
/// `awaitResolution()` runs in a child `Task` and observable flags are polled with
/// `Task.yield()` rather than slept on (everything is `@MainActor`, so the child
/// and the poller cooperate on one executor). The only timer is the injected
/// safety timeout, set to ~50 ms in the one test that exercises it.
@MainActor
struct CloudflareChallengeCoordinatorTests {
    private static func authCookies() -> [HTTPCookie] {
        [HTTPCookie(properties: [
            .name: "a",
            .value: "v",
            .domain: ".furaffinity.net",
            .path: "/",
        ])!]
    }

    private static func foregroundCoordinator(
        foregroundResolve: (@Sendable @MainActor () async -> Bool)? = nil,
        safetyTimeout: Duration
    ) -> CloudflareChallengeCoordinator {
        CloudflareChallengeCoordinator(
            isInBackground: { false },
            foregroundResolve: foregroundResolve,
            cookieProvider: authCookies,
            safetyTimeout: safetyTimeout
        )
    }

    @Test func loggedOutFailsFast() async {
        let coordinator = CloudflareChallengeCoordinator(
            isInBackground: { false },
            cookieProvider: { [] }
        )
        await #expect(throws: CloudflareChallengeRequired.self) {
            try await coordinator.awaitResolution()
        }
    }

    @Test func backgroundResolveSuccessReturns() async throws {
        let coordinator = CloudflareChallengeCoordinator(
            isInBackground: { true },
            backgroundResolve: { true }
        )
        try await coordinator.awaitResolution()
    }

    @Test func backgroundResolveFailureThrows() async {
        let coordinator = CloudflareChallengeCoordinator(
            isInBackground: { true },
            backgroundResolve: { false }
        )
        await #expect(throws: CloudflareChallengeRequired.self) {
            try await coordinator.awaitResolution()
        }
    }

    @Test func markInteractionRequiredEscalatesToSheet() async throws {
        let coordinator = Self.foregroundCoordinator(safetyTimeout: .seconds(60))
        let task = Task { try await coordinator.awaitResolution() }
        while !coordinator.backgroundResolutionPending { await Task.yield() }

        coordinator.markInteractionRequired()
        #expect(coordinator.backgroundResolutionPending == false)
        #expect(coordinator.pending == true)

        coordinator.markResolved()
        try await task.value
    }

    @Test func safetyTimeoutEscalatesToSheet() async throws {
        let coordinator = Self.foregroundCoordinator(safetyTimeout: .milliseconds(50))
        let task = Task { try await coordinator.awaitResolution() }
        while !coordinator.pending { await Task.yield() }

        #expect(coordinator.pending == true)
        #expect(coordinator.backgroundResolutionPending == false)

        coordinator.markResolved()
        try await task.value
    }

    @Test func markResolvedReleasesParkedWaiter() async throws {
        let coordinator = Self.foregroundCoordinator(safetyTimeout: .seconds(60))
        let task = Task { try await coordinator.awaitResolution() }
        while !coordinator.backgroundResolutionPending { await Task.yield() }

        coordinator.markResolved()
        try await task.value
        #expect(coordinator.pending == false)
        #expect(coordinator.backgroundResolutionPending == false)
    }

    @Test func markFailedMakesParkedWaiterThrow() async {
        let coordinator = Self.foregroundCoordinator(safetyTimeout: .seconds(60))
        let task = Task { try await coordinator.awaitResolution() }
        while !coordinator.backgroundResolutionPending { await Task.yield() }

        coordinator.markFailed()
        await #expect(throws: CloudflareChallengeRequired.self) {
            try await task.value
        }
    }

    /// What makes "every challenged worker calls `awaitResolution()`" safe: six image
    /// fetches plus a page fetch or two all park on the same challenge, and one
    /// solve releases the lot. If any of them could be stranded, the image layer
    /// would hold its permits forever.
    @Test func concurrentWaitersAllReleasedByOneResolution() async throws {
        let coordinator = Self.foregroundCoordinator(safetyTimeout: .seconds(60))

        let waiters = (0..<8).map { _ in Task { try await coordinator.awaitResolution() } }
        while !coordinator.backgroundResolutionPending { await Task.yield() }
        // Let every one of them reach the park before anything is resolved.
        for _ in 0..<64 { await Task.yield() }

        coordinator.markResolved()
        for waiter in waiters {
            try await waiter.value
        }
        #expect(coordinator.pending == false)
        #expect(coordinator.backgroundResolutionPending == false)
    }

    @Test func markResolvedWithoutNewClearanceThrowsUnchanged() async throws {
        let coordinator = Self.foregroundCoordinator(safetyTimeout: .seconds(60))

        let waiters = (0..<3).map { _ in Task { try await coordinator.awaitResolution() } }
        while !coordinator.backgroundResolutionPending { await Task.yield() }
        for _ in 0..<64 { await Task.yield() }

        coordinator.markResolvedWithoutNewClearance()
        for waiter in waiters {
            await #expect(throws: CloudflareClearanceUnchanged.self) {
                try await waiter.value
            }
        }
        #expect(coordinator.pending == false)
        #expect(coordinator.backgroundResolutionPending == false)
    }

    @Test func cancellationThrowsAndClearsFlags() async {
        let coordinator = Self.foregroundCoordinator(safetyTimeout: .seconds(60))
        let task = Task { try await coordinator.awaitResolution() }
        while !coordinator.backgroundResolutionPending { await Task.yield() }

        task.cancel()
        await #expect(throws: CancellationError.self) {
            try await task.value
        }

        while coordinator.backgroundResolutionPending { await Task.yield() }
        #expect(coordinator.backgroundResolutionPending == false)
        #expect(coordinator.pending == false)
    }

    @MainActor final class PendingResolve {
        var outcome: Bool?
        var wasCancelled = false

        func run() async -> Bool {
            while outcome == nil {
                if Task.isCancelled {
                    wasCancelled = true
                    return false
                }
                await Task.yield()
            }
            return outcome!
        }
    }

    @Test func foregroundResolveSuccessSkipsSheet() async throws {
        let resolve = PendingResolve()
        let coordinator = Self.foregroundCoordinator(foregroundResolve: { await resolve.run() }, safetyTimeout: .seconds(60))
        let task = Task { try await coordinator.awaitResolution() }
        while !coordinator.backgroundResolutionPending { await Task.yield() }
        #expect(coordinator.pending == false)

        resolve.outcome = true
        try await task.value
        #expect(coordinator.pending == false)
        #expect(coordinator.backgroundResolutionPending == false)
    }

    @Test func pillTapCancelsForegroundResolve() async throws {
        let resolve = PendingResolve()
        let coordinator = Self.foregroundCoordinator(foregroundResolve: { await resolve.run() }, safetyTimeout: .seconds(60))
        let task = Task { try await coordinator.awaitResolution() }
        while !coordinator.backgroundResolutionPending { await Task.yield() }

        coordinator.markInteractionRequired()
        while !resolve.wasCancelled { await Task.yield() }
        #expect(coordinator.pending == true)

        coordinator.markResolved()
        try await task.value
    }

    @Test func foregroundResolveFailureEscalatesToSheet() async throws {
        let coordinator = Self.foregroundCoordinator(foregroundResolve: { false }, safetyTimeout: .seconds(60))
        let task = Task { try await coordinator.awaitResolution() }
        while !coordinator.pending { await Task.yield() }
        #expect(coordinator.backgroundResolutionPending == false)

        coordinator.markResolved()
        try await task.value
    }

    @Test func foregroundResolveOutlivesSafetyTimeoutAndDismissesSheet() async throws {
        let resolve = PendingResolve()
        let coordinator = Self.foregroundCoordinator(foregroundResolve: { await resolve.run() }, safetyTimeout: .milliseconds(50))
        let task = Task { try await coordinator.awaitResolution() }
        while !coordinator.pending { await Task.yield() }

        resolve.outcome = true
        try await task.value
        #expect(coordinator.pending == false)
        #expect(resolve.wasCancelled == false)
    }

    @Test func sheetResolutionCancelsForegroundResolve() async throws {
        let resolve = PendingResolve()
        let coordinator = Self.foregroundCoordinator(foregroundResolve: { await resolve.run() }, safetyTimeout: .seconds(60))
        let task = Task { try await coordinator.awaitResolution() }
        while !coordinator.backgroundResolutionPending { await Task.yield() }

        coordinator.markResolved()
        try await task.value
        while !resolve.wasCancelled { await Task.yield() }
        #expect(coordinator.pending == false)
    }
}
