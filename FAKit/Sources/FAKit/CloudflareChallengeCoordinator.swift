//
//  CloudflareChallengeCoordinator.swift
//  FAKit
//
//  Created by Ceylo on 29/05/2026.
//

import Foundation
#if canImport(UIKit)
import UIKit
#endif
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if os(Android)
// Not `import Observation`: only SkipAndroidBridge's `Observation` *struct*, which
// SkipSwiftUI re-exports, gives the @Observable below a registrar Compose can see.
// The module of the same name leaves it silently inert.
import SwiftUI
#else
import Observation
#endif
import FAPages

/// Coordinates the in-app CloudFlare challenge flow:
///
/// - The network layer calls `awaitResolution()` when a request comes back with
///   `cf-mitigated: challenge`. The call suspends until the UI signals resolution.
/// - Resolution happens in two stages:
///   1. **Background** (`backgroundResolutionPending == true`): a passive attempt.
///      Cloudflare frequently resolves a *managed* challenge for an authenticated
///      session with no user interaction, so this clears it with no visible sheet.
///      On iOS it is `foregroundResolve`, a headless WebView; on Android the UI
///      mounts a hidden `FAChallengeView`. Escalates to stage 2 when the challenge
///      declares itself interactive, the attempt fails, or
///      `backgroundResolutionSafetyTimeout` expires.
///   2. **Interactive** (`pending == true`): the UI presents `FAChallengeView`
///      in a visible sheet so the user can complete the check.
/// - Either stage calls `markResolved()` once a fresh `cf_clearance` has landed
///   in `HTTPCookieStorage.shared`; the visible sheet calls `markFailed()` if
///   the user dismisses it without solving the challenge.
/// - In a non-interactive context (app in background) the wait short-circuits
///   so background tasks fail fast instead of hanging on a sheet that can't
///   be presented.
@MainActor
@Observable
public final class CloudflareChallengeCoordinator {
    public static let shared = CloudflareChallengeCoordinator()

    /// `true` while the visible interactive challenge sheet should be presented.
    public private(set) var pending: Bool = false
    public private(set) var backgroundResolutionPending: Bool = false

    private func setStages(pending: Bool, backgroundResolution: Bool) {
        guard pending != self.pending || backgroundResolution != backgroundResolutionPending else {
            return
        }
        self.pending = pending
        self.backgroundResolutionPending = backgroundResolution
    }

    /// Safety-net backstop: if neither passive resolution nor checkbox detection
    /// fires within this window, we still escalate to the visible sheet.
    private var backgroundResolutionSafetyTimeout: Duration
    private var backgroundTimeoutTask: Task<Void, Never>?
    private var resolveTask: Task<Void, Never>?

    // Injected dependencies (defaulted to production behavior on `shared`).
    private var isInBackground: @Sendable @MainActor () -> Bool
    private var backgroundResolve: @Sendable @MainActor () async -> Bool
    /// Stage 1 when set; nil leaves stage 1 to a UI-mounted hidden `FAChallengeView`.
    private var foregroundResolve: (@Sendable @MainActor () async -> Bool)?
    private var cookieProvider: @Sendable @MainActor () -> [HTTPCookie]

    // Only the *defaults* are platform-specific; the state machine below is not,
    // so it stays shared rather than being duplicated for Android.
    //
    // Android has no UIApplication, no WKWebView to resolve headlessly in, and keeps
    // its cookies in the WebView's own jar, which only reads async. So the defaults
    // here are inert and `AndroidRootView` installs the real ones via `configure(…)`.
    #if os(Android)
    private static let defaultIsInBackground: @Sendable @MainActor () -> Bool = { false }
    private static let defaultBackgroundResolve: @Sendable @MainActor () async -> Bool = { false }
    private static let defaultForegroundResolve: (@Sendable @MainActor () async -> Bool)? = nil
    private static let defaultCookieProvider: @Sendable @MainActor () -> [HTTPCookie] = { [] }
    #else
    private static let defaultIsInBackground: @Sendable @MainActor () -> Bool = {
        UIApplication.shared.applicationState == .background
    }
    private static let defaultBackgroundResolve: @Sendable @MainActor () async -> Bool =
        headlessResolve(label: "background", holdsPendingCall: true)
    // A visible 1×1 view never cleared a challenge passively (0 of 36), while this
    // headless one clears most.
    private static let defaultForegroundResolve: (@Sendable @MainActor () async -> Bool)? =
        headlessResolve(label: "foreground")

    private static func headlessResolve(
        label: String,
        holdsPendingCall: Bool = false
    ) -> @Sendable @MainActor () async -> Bool {
        {
            let start = ContinuousClock.now
            let resolver = BackgroundCFChallengeResolver(label: label, holdsPendingCall: holdsPendingCall)
            let resolved = await resolver.resolve()
            let summary = resolver.probe?.summary() ?? ""
            logger.debug("[CFPROBE] \(label) resolved=\(resolved) after \(ContinuousClock.now - start) \(summary)")
            return resolved
        }
    }
    private static let defaultCookieProvider: @Sendable @MainActor () -> [HTTPCookie] = {
        HTTPCookieStorage.shared.cookies ?? []
    }
    #endif

    /// Installs platform wiring on an already-built coordinator — the only way to
    /// reach `shared`, whose dependencies are otherwise fixed at first access.
    /// Each argument left nil keeps whatever is already installed.
    public func configure(
        isInBackground: (@Sendable @MainActor () -> Bool)? = nil,
        backgroundResolve: (@Sendable @MainActor () async -> Bool)? = nil,
        cookieProvider: (@Sendable @MainActor () -> [HTTPCookie])? = nil,
        safetyTimeout: Duration? = nil
    ) {
        if let isInBackground { self.isInBackground = isInBackground }
        if let backgroundResolve { self.backgroundResolve = backgroundResolve }
        if let cookieProvider { self.cookieProvider = cookieProvider }
        if let safetyTimeout { self.backgroundResolutionSafetyTimeout = safetyTimeout }
    }

    private enum Outcome { case resolved, unchanged, failed, cancelled }
    private struct Waiter {
        let id: UUID
        let continuation: CheckedContinuation<Outcome, Never>
    }
    private var waiters: [Waiter] = []

    /// Internal initializer with injectable dependencies. The class stays `public`
    /// but the init is internal, so external modules still only reach it via
    /// `.shared` (which uses the production defaults below). Tests construct
    /// instances with overridden closures and a short timeout, never touching
    /// `UIApplication` or `HTTPCookieStorage`.
    init(
        isInBackground: @escaping @Sendable @MainActor () -> Bool = defaultIsInBackground,
        backgroundResolve: @escaping @Sendable @MainActor () async -> Bool = defaultBackgroundResolve,
        foregroundResolve: (@Sendable @MainActor () async -> Bool)? = defaultForegroundResolve,
        cookieProvider: @escaping @Sendable @MainActor () -> [HTTPCookie] = defaultCookieProvider,
        safetyTimeout: Duration = .seconds(8)
    ) {
        self.isInBackground = isInBackground
        self.backgroundResolve = backgroundResolve
        self.foregroundResolve = foregroundResolve
        self.cookieProvider = cookieProvider
        self.backgroundResolutionSafetyTimeout = safetyTimeout
    }

    /// Suspend the caller until the UI signals resolution.
    /// - Throws `CloudflareChallengeRequired` if the challenge can't be presented
    ///   (background) or the user dismisses the sheet without solving it.
    /// - Throws `CloudflareClearanceUnchanged` if the solve kept the same clearance.
    /// - Throws `CancellationError` if the calling task is cancelled while parked.
    public func awaitResolution() async throws {
        let inBackground = isInBackground()
        logger.debug("[CFDIAG] awaitResolution decision: isInBackground=\(inBackground), branch=\(inBackground ? "headless" : "foreground two-stage")")
        guard !inBackground else {
            logger.debug("[CFDIAG] CF challenge in background; attempting headless resolution")
            if await backgroundResolve() {
                logger.debug("[CFDIAG] CF background-task resolution succeeded")
                return
            }
            logger.debug("[CFDIAG] CF background-task resolution failed; throwing")
            throw CloudflareChallengeRequired()
        }

        let id = UUID()
        let outcome = await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Outcome, Never>) in
                waiters.append(Waiter(id: id, continuation: continuation))
                startResolutionIfNeeded()
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.cancelWaiter(id: id)
            }
        }

        switch outcome {
        case .resolved:
            return
        case .unchanged:
            throw CloudflareClearanceUnchanged()
        case .failed:
            throw CloudflareChallengeRequired()
        case .cancelled:
            throw CancellationError()
        }
    }

    /// Kick off resolution for the first waiter. Tries a passive resolution first
    /// (for an authenticated session, where passive resolution is likely).
    private func startResolutionIfNeeded() {
        guard !pending && !backgroundResolutionPending else { return }

        guard isLoggedIn else {
            // No FA auth cookies → the CF challenge resolves naturally inside
            // FALoginView's own WebView when the user logs in. Fail fast so
            // callers throw CloudflareChallengeRequired immediately.
            logger.info("CloudFlare challenge: not logged in, failing fast")
            let toResume = waiters
            waiters.removeAll()
            for waiter in toResume {
                waiter.continuation.resume(returning: .failed)
            }
            return
        }

        logger.info("CloudFlare challenge: starting background resolution (safety timeout \(self.backgroundResolutionSafetyTimeout))")
        setStages(pending: false, backgroundResolution: true)
        let timeout = backgroundResolutionSafetyTimeout
        backgroundTimeoutTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: timeout)
            guard !Task.isCancelled else { return }
            logger.info("CloudFlare background resolution safety-net timeout; escalating to interactive sheet")
            self?.escalateToInteractive()
        }
        if let foregroundResolve {
            resolveTask = Task { @MainActor [weak self] in
                let resolved = await foregroundResolve()
                guard !Task.isCancelled, let self else { return }
                if resolved {
                    markResolved()
                } else {
                    escalateToInteractive()
                }
            }
        }
    }

    public func markInteractionRequired() {
        guard backgroundResolutionPending else { return }
        resolveTask?.cancel()
        resolveTask = nil
        logger.info("CloudFlare: interaction required detected; escalating to interactive sheet")
        escalateToInteractive()
    }

    private func escalateToInteractive() {
        guard backgroundResolutionPending else { return }
        backgroundTimeoutTask?.cancel()
        backgroundTimeoutTask = nil
        setStages(pending: true, backgroundResolution: false)
    }

    /// Whether `HTTPCookieStorage.shared` holds FA auth cookies (anything for the
    /// FA domain other than `cf_clearance`) — i.e. there is a logged-in session.
    private var isLoggedIn: Bool {
        !cookieProvider().faAuthCookies.isEmpty
    }

    /// Called by the UI (either stage) once a fresh `cf_clearance` has been
    /// deposited in `HTTPCookieStorage.shared`. Releases all parked callers.
    public func markResolved() {
        complete(with: .resolved)
    }

    public func markResolvedWithoutNewClearance() {
        complete(with: .unchanged)
    }

    /// Called by the UI when the challenge sheet is dismissed without solving
    /// the challenge. Released callers will throw `CloudflareChallengeRequired`.
    public func markFailed() {
        complete(with: .failed)
    }

    private func complete(with outcome: Outcome) {
        guard !waiters.isEmpty || pending || backgroundResolutionPending else { return }
        cancelStageTasks()
        setStages(pending: false, backgroundResolution: false)
        let toResume = waiters
        waiters.removeAll()
        for waiter in toResume {
            waiter.continuation.resume(returning: outcome)
        }
    }

    private func cancelWaiter(id: UUID) {
        guard let idx = waiters.firstIndex(where: { $0.id == id }) else { return }
        let waiter = waiters.remove(at: idx)
        if waiters.isEmpty {
            cancelStageTasks()
            setStages(pending: false, backgroundResolution: false)
        }
        waiter.continuation.resume(returning: .cancelled)
    }

    private func cancelStageTasks() {
        backgroundTimeoutTask?.cancel()
        backgroundTimeoutTask = nil
        resolveTask?.cancel()
        resolveTask = nil
    }
}

extension HTTPURLResponse {
    public var isCloudflareChallenge: Bool {
        value(forHTTPHeaderField: "cf-mitigated") == "challenge"
    }
}
