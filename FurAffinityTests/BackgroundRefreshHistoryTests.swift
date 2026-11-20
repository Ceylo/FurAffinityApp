//
//  BackgroundRefreshHistoryTests.swift
//  FurAffinityTests
//
//  Created by Ceylo on 14/11/2026.
//

import FAKit
import Foundation
import Testing
#if FA_SKIP_MODULE
@testable import FurAffinityUI
#else
@testable import Fur_Affinity
#endif

struct BackgroundRefreshHistoryTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let day: TimeInterval = 24 * 60 * 60

    func record(_ start: Date, _ outcome: BackgroundRefreshOutcome = .skipped(.loggedOut)) -> BackgroundRefreshRecord {
        BackgroundRefreshRecord(start: start, end: start + 5, outcome: outcome)
    }

    @Test func appending_dropsRecordsOlderThanSevenDays() {
        let old = record(now - 7 * day - 1)
        let recent = record(now - 6 * day)
        let new = record(now)

        let history = BackgroundRefreshHistory.appending(new, to: [old, recent], now: now)

        #expect(history == [recent, new])
    }

    @Test func classifiesErrors() {
        #expect(BackgroundRefreshOutcome(classifying: CancellationError()) == .stoppedBySystem)
        #expect(BackgroundRefreshOutcome(classifying: URLError(.cancelled)) == .stoppedBySystem)
        let timedOut = URLError(.timedOut)
        #expect(BackgroundRefreshOutcome(classifying: timedOut) == .network(timedOut.localizedDescription))
        struct Unexpected: LocalizedError { var errorDescription: String? { "parse failed" } }
        #expect(BackgroundRefreshOutcome(classifying: Unexpected()) == .failed("parse failed"))
    }

    @Test func classifiesPlatformErrors() {
        #if FA_SKIP_MODULE
        #expect(BackgroundRefreshOutcome(classifying: FANativeTransportError.transportFailed("reset")) == .network("reset"))
        let noHost = "java.net.UnknownHostException: Unable to resolve host"
        #expect(BackgroundRefreshOutcome(classifying: FANativeTransportError.transportFailed(noHost)) == .unreachable(noHost))
        let status = FAHTTPError.failureStatus(url: URL(string: "https://www.furaffinity.net/")!, code: 503)
        #expect(BackgroundRefreshOutcome(classifying: status) == .serverError(status.localizedDescription))
        #else
        let offline = URLError(.notConnectedToInternet)
        #expect(BackgroundRefreshOutcome(classifying: offline) == .unreachable(offline.localizedDescription))
        let status = URLSession.Error.failureStatus(description: "status 503")
        #expect(BackgroundRefreshOutcome(classifying: status) == .serverError("status 503"))
        #endif
    }

    @Test func run_recordsOnlyTheFirstOutcome() {
        var written: [BackgroundRefreshRecord] = []
        let run = BackgroundRefreshRun(start: now) { written.append($0) }

        run.record(.stoppedBySystem, at: now + 30)
        run.record(.fetched(.init(submissions: 2)), at: now + 31)

        #expect(written == [BackgroundRefreshRecord(start: now, end: now + 30, outcome: .stoppedBySystem)])
    }

    @Test func recordRoundTripsThroughJSON() throws {
        let records = [
            record(now, .fetched(.init(submissions: 2, notes: 1))),
            record(now + 1, .network("offline")),
            record(now + 2, .skipped(.loggedOut)),
            record(now + 3, .interruptedByAppOpen),
            record(now + 4, .notDue(next: now + 3_600)),
            record(now + 5, .unreachable("no route")),
        ]
        let decoded = try JSONDecoder().decode([BackgroundRefreshRecord].self, from: JSONEncoder().encode(records))
        #expect(decoded == records)
    }

    @Test func newContentTotal() {
        #expect(BackgroundRefreshOutcome.NewContent(submissions: 2, notes: 1, shouts: 3).total == 6)
        #expect(BackgroundRefreshOutcome.NewContent().total == 0)
    }
}
