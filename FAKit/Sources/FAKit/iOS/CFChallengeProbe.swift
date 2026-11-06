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

/// `[CFPROBE]` logs for a Cloudflare challenge WebView. Logs only; it never changes
/// how a challenge is handled.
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

    struct Sample: Decodable, Equatable {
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
        return try? JSONDecoder().decode(Sample.self, from: Data(raw.utf8))
    }

    private static var mounted = Set<String>()

    let label: String
    private let startedAt = Date()
    private var last: (wall: Date, sample: Sample)?
    private var sawClearance = false
    private(set) var lastSnapshot: FAInterstitial.CFDOMSnapshot?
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
        Self.mounted.insert(label)
        log("mounted; live probes: \(Self.mounted.sorted())")
    }

    func didUnmount() {
        Self.mounted.remove(label)
        log("unmounted \(t)")
    }

    func willClearDefaultCookieStore() {
        let others = Self.mounted.subtracting([label])
        if !others.isEmpty {
            log("clearing the default cookie store while \(others.sorted()) still mounted")
        }
    }

    // MARK: Navigation

    func navigationStarted(_ url: URL?) {
        navigations += 1
        log("\(t) nav#\(navigations) start \(url?.absoluteString ?? "nil")")
    }

    func navigationCommitted(_ url: URL?) {
        log("\(t) commit \(url?.absoluteString ?? "nil")")
    }

    func navigationFinished(_ url: URL?) {
        finishes += 1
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

    @discardableResult
    func tick(webView: WKWebView, pageElapsed: TimeInterval? = nil) async -> FAInterstitial.CFDOMSnapshot? {
        let snapshotResult = await evaluate(FAInterstitial.challengeSnapshotJS, in: .page, webView: webView)
        let sampleResult = await evaluate(Self.sampleJS, in: Self.world, webView: webView)
        let snapshot = FAInterstitial.challengeSnapshot(fromEvaluated: snapshotResult.value)
        lastSnapshot = snapshot ?? lastSnapshot
        let sample = Self.sample(fromEvaluated: sampleResult.value)

        var parts = [t]
        if let pageElapsed { parts.append(String(format: "page=%.1fs", pageElapsed)) }
        if let snapshot {
            parts.append("onChallenge=\(snapshot.onChallenge) cType=\(snapshot.cType.isEmpty ? "<none>" : snapshot.cType) title='\(snapshot.title)'")
        } else {
            parts.append("snapshot=\(snapshotResult.description)")
        }
        if let sample {
            parts.append(Self.describe(sample))
            let now = Date()
            if let last {
                if sample.now < last.sample.now {
                    parts.append("(new document)")
                } else {
                    parts.append(String(format: "dWall=%.2f dJS=%.2f", now.timeIntervalSince(last.wall),
                                        (sample.now - last.sample.now) / 1000)
                                 + " dRAF=\(sample.raf - last.sample.raf) dTimer=\(sample.timers - last.sample.timers)")
                }
            }
            self.last = (now, sample)
        } else {
            parts.append("sample=\(sampleResult.description)")
        }

        let b = webView.bounds.size
        let app = UIApplication.shared
        let state = switch app.applicationState {
        case .active: "active"
        case .inactive: "inactive"
        case .background: "background"
        @unknown default: "unknown"
        }
        let bgLeft = app.backgroundTimeRemaining
        parts.append("view=\(Int(b.width))x\(Int(b.height)) window=\(webView.window != nil) app=\(state)"
                     + (bgLeft < 1e6 ? String(format: " bgLeft=%.0fs", bgLeft) : ""))

        let cookies = await webView.configuration.websiteDataStore.httpCookieStore.allCookies()
        let flagged: Set = ["cf_clearance", "cf_chl_rc_ni", "__cf_bm"]
        parts.append("cookies=[\(cookies.map { flagged.contains($0.name) ? "\($0.name)*" : $0.name }.sorted().joined(separator: ","))]")
        log(parts.joined(separator: " "))

        if !sawClearance, cookies.contains(where: { $0.name == "cf_clearance" }) {
            sawClearance = true
            log("\(t) cf_clearance appeared after \(finishes) finish(es)")
        }
        return snapshot
    }

    func summary() -> String {
        let snap = lastSnapshot.map { "onChallenge=\($0.onChallenge) cType=\($0.cType) title='\($0.title)'" } ?? "none"
        return "navigations=\(navigations) finishes=\(finishes) lastStatus=\(lastStatus.map(String.init) ?? "n/a") lastSnapshot=\(snap) evalTimeouts=\(evalTimeouts) sawClearance=\(sawClearance)"
    }

    private static func describe(_ s: Sample) -> String {
        let main = s.mainWidth.map { w in "\(Int(w))x\(Int(s.mainHeight ?? 0))" } ?? "none"
        return "vp=\(Int(s.innerWidth))x\(Int(s.innerHeight))@\(s.devicePixelRatio) vis=\(s.visibilityState) focus=\(s.hasFocus) main=\(main) raf=\(s.raf) timers=\(s.timers)"
    }

    // MARK: Evaluation with a timeout

    enum EvalResult: CustomStringConvertible {
        case value(String?)
        case failed(String)
        case timedOut

        var value: String? { if case .value(let v) = self { v } else { nil } }

        var description: String {
            switch self {
            case .value(let v): v == nil ? "nil" : "undecodable"
            case .failed(let e): "eval failed: \(e)"
            case .timedOut: "eval timed out"
            }
        }
    }

    private func evaluate(_ js: String, in world: WKContentWorld, webView: WKWebView) async -> EvalResult {
        final class Once { var done = false }
        let once = Once()
        let result = await withCheckedContinuation { (continuation: CheckedContinuation<EvalResult, Never>) in
            func finish(_ r: EvalResult) {
                guard !once.done else { return }
                once.done = true
                continuation.resume(returning: r)
            }
            webView.evaluateJavaScript(js, in: nil, in: world) { result in
                switch result {
                case .success(let v): finish(.value(v as? String))
                case .failure(let e): finish(.failed(e.localizedDescription))
                }
            }
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(2))
                finish(.timedOut)
            }
        }
        if case .timedOut = result { evalTimeouts += 1 }
        return result
    }
}

#endif
