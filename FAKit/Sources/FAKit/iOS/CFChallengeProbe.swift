//
//  CFChallengeProbe.swift
//  FAKit
//
//  Created by Ceylo on 06/11/2026.
//

#if !os(Android)

import Foundation
import UIKit
import WebKit

/// `[CFPROBE]` logs for a Cloudflare challenge WebView. Its evals also wake a hidden
/// page, which `BackgroundCFChallengeResolver` relies on.
@MainActor
final class CFChallengeProbe {
    static let world = WKContentWorld.defaultClient

    static var userScript: WKUserScript {
        WKUserScript(source: counterJS, injectionTime: .atDocumentStart,
                     forMainFrameOnly: true, in: world)
    }

    nonisolated static let counterJS = """
        (function() {
            if (window.__faProbe) return;
            var p = window.__faProbe = { raf: 0, timers: 0 };
            function frame() { p.raf++; requestAnimationFrame(frame); }
            requestAnimationFrame(frame);
            function timer() { p.timers++; setTimeout(timer, 100); }
            setTimeout(timer, 100);
        })();
        """

    nonisolated static let sampleJS = """
        (function() {
            var p = window.__faProbe || { raf: -1, timers: -1 };
            var m = document.querySelector('.main-content');
            var r = m ? m.getBoundingClientRect() : null;
            return JSON.stringify({
                innerWidth: window.innerWidth, innerHeight: window.innerHeight,
                devicePixelRatio: window.devicePixelRatio,
                visibilityState: document.visibilityState,
                hasFocus: document.hasFocus(),
                mainWidth: r ? r.width : null, mainHeight: r ? r.height : null,
                now: performance.now(), raf: p.raf, timers: p.timers
            });
        })()
        """

    struct Sample: Decodable {
        var innerWidth: Double
        var innerHeight: Double
        var devicePixelRatio: Double
        var visibilityState: String
        var hasFocus: Bool
        var mainWidth: Double?
        var mainHeight: Double?
        var now: Double
        var raf: Int
        var timers: Int
    }

    nonisolated static func sample(fromEvaluated raw: String?) -> Sample? {
        guard let raw else { return nil }
        return try? JSONDecoder().decode(
            Sample.self, from: Data(FAInterstitial.decodeEvaluatedString(raw).utf8))
    }

    private static var mounted = [String: Int]()
    private static var mountedLabels: [String] { mounted.keys.sorted() }

    let label: String
    private let startedAt = Date()
    private var last: (wall: Date, sample: Sample)?
    private(set) var clearance: HTTPCookie?
    private var sawClearance: Bool { clearance != nil }
    private var lastSnapshot: FAInterstitial.CFDOMSnapshot?
    private var tickSnapshot: FAInterstitial.CFDOMSnapshot?
    private var pageFinishedAt: Date?
    private var navigations = 0
    private var finishes = 0
    private var lastStatus: Int?
    private var evalTimeouts = 0

    init(label: String) {
        self.label = "\(label)#\(String(UInt16.random(in: .min ... .max), radix: 16))"
    }

    private func log(_ message: String) {
        logger.debug("[CFPROBE] \(self.label) \(message)")
    }

    private var t: String { String(format: "t=%.1fs", Date().timeIntervalSince(startedAt)) }

    // MARK: Lifecycle

    func didMount() {
        Self.mounted[label, default: 0] += 1
        log("mounted; live probes: \(Self.mountedLabels)")
    }

    func didUnmount() {
        Self.mounted[label] = Self.mounted[label].flatMap { $0 > 1 ? $0 - 1 : nil }
        log("unmounted \(t)")
    }

    func willClearDefaultCookieStore() {
        let others = Self.mountedLabels.filter { $0 != label }
        if !others.isEmpty {
            log("clearing the default cookie store while \(others) still mounted")
        }
    }

    // MARK: Navigation

    func navigationStarted(_ url: URL?) {
        navigations += 1
        pageFinishedAt = nil
        log("\(t) nav#\(navigations) start \(url?.absoluteString ?? "nil")")
    }

    func navigationCommitted(_ url: URL?) {
        log("\(t) commit \(url?.absoluteString ?? "nil")")
    }

    func navigationFinished(_ url: URL?) {
        finishes += 1
        pageFinishedAt = Date()
        log("\(t) finish#\(finishes) \(url?.absoluteString ?? "nil")")
    }

    func navigationResponse(_ response: WKNavigationResponse) {
        guard response.isForMainFrame else { return }
        let status = (response.response as? HTTPURLResponse)?.statusCode
        lastStatus = status
        log("\(t) response \(status.map(String.init) ?? "n/a") \(response.response.url?.absoluteString ?? "nil")")
    }

    func navigationFailed(_ error: Error, provisional: Bool) {
        log("\(t) \(provisional ? "provisional " : "")fail: \(error)")
    }

    func processTerminated() {
        log("\(t) web content process terminated")
    }

    // MARK: Ticks

    func tick(
        webView: WKWebView,
        pageElapsed: TimeInterval? = nil,
        snapshot known: FAInterstitial.CFDOMSnapshot? = nil,
        cookies knownCookies: [HTTPCookie]? = nil
    ) async {
        let needsSnapshot = known == nil
        async let snapshotEval = needsSnapshot
            ? evaluate(FAInterstitial.challengeSnapshotJS, in: .page, webView: webView) : nil
        async let sampleEval = evaluate(Self.sampleJS, in: Self.world, webView: webView)
        let snapshotResult = await snapshotEval
        let sampleResult = await sampleEval
        guard !Task.isCancelled else { return }
        let snapshot = known ?? FAInterstitial.challengeSnapshot(fromEvaluated: snapshotResult?.value)
        tickSnapshot = snapshot
        lastSnapshot = snapshot ?? lastSnapshot

        var parts = [t]
        if let pageElapsed { parts.append(String(format: "page=%.1fs", pageElapsed)) }
        parts.append(snapshot.map(Self.describe) ?? "snapshot=\(snapshotResult?.description ?? "none")")
        if let sample = Self.sample(fromEvaluated: sampleResult.value) {
            parts.append(describe(sample))
        } else {
            parts.append("sample=\(sampleResult.description)")
        }
        parts.append(Self.describeHost(webView))

        let cookies: [HTTPCookie]
        if let knownCookies {
            cookies = knownCookies
        } else {
            cookies = await webView.configuration.websiteDataStore.httpCookieStore.allCookies()
        }
        let flagged: Set = ["cf_clearance", "cf_chl_rc_ni", "__cf_bm"]
        parts.append("cookies=[\(cookies.map { flagged.contains($0.name) ? "\($0.name)*" : $0.name }.sorted().joined(separator: ","))]")
        log(parts.joined(separator: " "))

        if !sawClearance, let clearance = cookies.first(where: { $0.name == "cf_clearance" }) {
            self.clearance = clearance
            log("\(t) cf_clearance appeared after \(finishes) finish(es): \(clearance.loggingDescription)")
        }
    }

    var interactionRequired: Bool {
        guard let tickSnapshot, let pageFinishedAt else { return false }
        return FAInterstitial.interactionRequired(snapshot: tickSnapshot, elapsed: Date().timeIntervalSince(pageFinishedAt))
    }

    func summary() -> String {
        "navigations=\(navigations) finishes=\(finishes) lastStatus=\(lastStatus.map(String.init) ?? "n/a") lastSnapshot=\(lastSnapshot.map(Self.describe) ?? "none") evalTimeouts=\(evalTimeouts) sawClearance=\(sawClearance)"
    }

    private static func describe(_ s: FAInterstitial.CFDOMSnapshot) -> String {
        "onChallenge=\(s.onChallenge) cType=\(s.cType.isEmpty ? "<none>" : s.cType) title='\(s.title)'"
    }

    private func describe(_ s: Sample) -> String {
        let main = s.mainWidth.map { w in "\(Int(w))x\(Int(s.mainHeight ?? 0))" } ?? "none"
        var text = "vp=\(Int(s.innerWidth))x\(Int(s.innerHeight))@\(s.devicePixelRatio) vis=\(s.visibilityState) focus=\(s.hasFocus) main=\(main) raf=\(s.raf) timers=\(s.timers)"
        let now = Date()
        if let last {
            text += s.now < last.sample.now
                ? " (new document)"
                : String(format: " dWall=%.2f dJS=%.2f", now.timeIntervalSince(last.wall), (s.now - last.sample.now) / 1000)
                    + " dRAF=\(s.raf - last.sample.raf) dTimer=\(s.timers - last.sample.timers)"
        }
        last = (now, s)
        return text
    }

    private static func describeHost(_ webView: WKWebView) -> String {
        let b = webView.bounds.size
        let app = UIApplication.shared
        let state = switch app.applicationState {
        case .active: "active"
        case .inactive: "inactive"
        case .background: "background"
        @unknown default: "unknown"
        }
        let bgLeft = app.backgroundTimeRemaining
        return "view=\(Int(b.width))x\(Int(b.height)) window=\(webView.window != nil) app=\(state)"
            + (bgLeft < 1e6 ? String(format: " bgLeft=%.0fs", bgLeft) : "")
    }

    // MARK: Evaluation with a timeout

    enum EvalResult: CustomStringConvertible {
        case value(String)
        case notAString
        case failed(String)
        case timedOut

        var value: String? { if case .value(let v) = self { v } else { nil } }

        var description: String {
            switch self {
            case .value: "undecodable"
            case .notAString: "not a string"
            case .failed(let e): "eval failed: \(e)"
            case .timedOut: "eval timed out"
            }
        }
    }

    private func evaluate(_ js: String, in world: WKContentWorld, webView: WKWebView) async -> EvalResult {
        final class Once { var done = false; var timer: Task<Void, Never>? }
        let once = Once()
        let result = await withCheckedContinuation { (continuation: CheckedContinuation<EvalResult, Never>) in
            func finish(_ r: EvalResult) {
                guard !once.done else { return }
                once.done = true
                once.timer?.cancel()
                continuation.resume(returning: r)
            }
            once.timer = Task { @MainActor in
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled else { return }
                finish(.timedOut)
            }
            webView.evaluateJavaScript(js, in: nil, in: world) { result in
                switch result {
                case .success(let v): finish((v as? String).map(EvalResult.value) ?? .notAString)
                case .failure(let e): finish(.failed(e.localizedDescription))
                }
            }
        }
        if case .timedOut = result { evalTimeouts += 1 }
        return result
    }
}

/// Subclasses implement `didFinish`, which each handles differently.
@MainActor
class CFProbingNavigationDelegate: NSObject, WKNavigationDelegate {
    let probe: CFChallengeProbe?

    init(probe: CFChallengeProbe?) {
        self.probe = probe
        super.init()
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        probe?.navigationStarted(webView.url)
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        probe?.navigationCommitted(webView.url)
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        probe?.navigationResponse(navigationResponse)
        // WebKit's own policy when this method is absent.
        return navigationResponse.canShowMIMEType ? .allow : .cancel
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        probe?.navigationFailed(error, provisional: false)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        probe?.navigationFailed(error, provisional: true)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        probe?.processTerminated()
    }

    override func responds(to aSelector: Selector!) -> Bool {
        if probe == nil, aSelector == NSSelectorFromString("webView:decidePolicyForNavigationResponse:decisionHandler:") {
            return false
        }
        return super.responds(to: aSelector)
    }
}

#endif
