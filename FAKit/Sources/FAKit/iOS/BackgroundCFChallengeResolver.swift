//
//  BackgroundCFChallengeResolver.swift
//  FAKit
//
//  Created by Ceylo on 31/05/2026.
//

#if !os(Android)

import Foundation
import WebKit
import FAPages

/// Loads the FA homepage in an off-screen WebView seeded with the current FA
/// auth cookies. If CF resolves the managed challenge passively (as it often
/// does for logged-in sessions), `FAHomePage` will parse successfully and the
/// fresh `cf_clearance` is propagated to `HTTPCookieStorage.shared`.
///
/// No interactive fallback is attempted — the resolver either succeeds within
/// the timeout or returns `false`.
@MainActor
final class BackgroundCFChallengeResolver: CFProbingNavigationDelegate {
    private var webView: WKWebView?
    private var continuation: CheckedContinuation<Bool, Never>?
    private var timeoutTask: Task<Void, Never>?
    private var tickTask: Task<Void, Never>?
    private var holdTask: Task<Void, Never>?
    private let holdsPendingCall: Bool

    init(label: String, holdsPendingCall: Bool = false) {
        self.holdsPendingCall = holdsPendingCall
        super.init(probe: CFChallengeProbe(label: label))
    }

    func resolve(timeout: Duration = .seconds(20)) async -> Bool {
        await withTaskCancellationHandler {
            await start(timeout: timeout)
        } onCancel: {
            Task { @MainActor [weak self] in self?.finish(success: false) }
        }
    }

    private func start(timeout: Duration) async -> Bool {
        await withCheckedContinuation { continuation in
            self.continuation = continuation

            let config = WKWebViewConfiguration()
            config.applicationNameForUserAgent = FAUserAgent.applicationName
            // Non-persistent store isolates this resolution from the global WebKit
            // cookie store; cf_clearance is extracted and written to
            // HTTPCookieStorage.shared explicitly on success.
            let dataStore = WKWebsiteDataStore.nonPersistent()
            config.websiteDataStore = dataStore
            config.userContentController.addUserScript(CFChallengeProbe.userScript)

            let wv = WKWebView(frame: .zero, configuration: config)
            wv.navigationDelegate = self
            self.webView = wv

            let authCookies = (HTTPCookieStorage.shared.cookies ?? []).faAuthCookies
            logger.debug("[CFDIAG] CF background resolver: starting headless resolution with \(authCookies.count) auth cookie(s), timeout \(timeout)")

            Task {
                for cookie in authCookies {
                    await dataStore.httpCookieStore.setCookie(cookie)
                }
                guard self.webView === wv else { return }
                wv.load(URLRequest(url: FAURLs.homeUrl))
            }

            // Without these evals the hidden page's timers fall below WebKit's 1/s
            // cap and the challenge rarely clears (5 of 28, against 13 of 15).
            tickTask = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(1))
                    guard let self, let webView = self.webView, !Task.isCancelled else { return }
                    guard let probe = self.probe else { return }
                    await probe.tick(webView: webView)
                    guard self.continuation != nil else { return }
                    if let clearance = probe.clearance {
                        // Saves the reload's 0.5–1.2 s; on 7 of 7 runs the reload kept this cookie.
                        self.adopt(clearance, via: "tick")
                    } else if probe.interactionRequired {
                        logger.debug("[CFPROBE] \(probe.label) interaction required")
                        self.finish(success: false)
                    }
                }
            }

            if holdsPendingCall {
                holdTask = Task { [weak self] in
                    while !Task.isCancelled {
                        guard let webView = self?.webView else { return }
                        do {
                            _ = try await webView.callAsyncJavaScript(
                                "await new Promise(r => setTimeout(r, 2000)); return 1",
                                contentWorld: CFChallengeProbe.world
                            )
                        } catch {
                            try? await Task.sleep(for: .milliseconds(100))
                        }
                    }
                }
            }

            timeoutTask = Task { [weak self] in
                try? await Task.sleep(for: timeout)
                guard !Task.isCancelled else { return }
                guard let self else { return }
                logger.debug("[CFDIAG] CF background resolver: timeout after \(timeout)")
                if let probe {
                    logger.debug("[CFPROBE] \(probe.label) timeout: \(probe.summary())")
                }
                finish(success: false)
            }
        }
    }

    nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        let url = MainActor.assumeIsolated { webView.url }
        Task { @MainActor [weak self] in
            guard let self else { return }
            probe?.navigationFinished(url)
            guard let url else { return }
            await checkResolution(url: url, in: webView)
        }
    }

    private func checkResolution(url: URL, in webView: WKWebView) async {
        let html: String
        do {
            let result = try await webView.evaluateJavaScript("document.documentElement.outerHTML")
            guard let s = result as? String else { return }
            html = s
        } catch {
            return
        }

        do {
            _ = try FAHomePage(html: html, url: url)
        } catch {
            // Still on the CF interstitial; wait for the next navigation finish.
            return
        }

        let allCookies = await webView.configuration.websiteDataStore.httpCookieStore.allCookies()
        guard continuation != nil else { return }
        guard let clearance = allCookies.first(where: { $0.name == "cf_clearance" }) else {
            logger.warning("[CFDIAG] BackgroundCFChallengeResolver: FAHomePage parsed but no cf_clearance in WebView cookie store")
            return
        }

        adopt(clearance, via: "didFinish")
    }

    private func adopt(_ clearance: HTTPCookie, via source: String) {
        let existing = (HTTPCookieStorage.shared.cookies ?? []).filter { $0.name == "cf_clearance" }
        for stale in existing {
            HTTPCookieStorage.shared.deleteCookie(stale)
        }
        HTTPCookieStorage.shared.setCookie(clearance.normalizedForSharedStorage)
        logger.debug("[CFDIAG] CF background resolver: success via \(source) — new clearance \(clearance.loggingDescription)")
        finish(success: true)
    }

    private func finish(success: Bool) {
        timeoutTask?.cancel()
        timeoutTask = nil
        tickTask?.cancel()
        tickTask = nil
        holdTask?.cancel()
        holdTask = nil
        webView?.navigationDelegate = nil
        webView = nil
        continuation?.resume(returning: success)
        continuation = nil
    }
}

#endif
