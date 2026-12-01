//
//  BackgroundRefreshHistory.swift
//  FurAffinity
//
//  Created by Ceylo on 14/11/2026.
//

import Defaults
import FAKit
import Foundation

enum BackgroundRefreshOutcome: Codable, Equatable {
    case fetched(NewContent)
    case cloudflareChallenge
    case unreachable(String)
    case network(String)
    case serverError(String)
    case stoppedBySystem
    case interruptedByAppOpen
    case notDue(next: Date)
    case skipped(SkipReason)
    case failed(String)

    enum SkipReason: String, Codable {
        case notificationsOff
        case loggedOut
        case appInForeground
        case alreadyRunning
    }

    struct NewContent: Codable, Equatable {
        var submissions = 0
        var notes = 0
        var submissionComments = 0
        var journalComments = 0
        var shouts = 0
        var journals = 0

        var counts: [(count: Int, one: String, many: String)] {
            [
                (submissions, "submission", "submissions"),
                (notes, "note", "notes"),
                (submissionComments, "submission comment", "submission comments"),
                (journalComments, "journal comment", "journal comments"),
                (shouts, "shout", "shouts"),
                (journals, "journal", "journals"),
            ]
        }

        var total: Int { counts.reduce(0) { $0 + $1.count } }
    }

    init(classifying error: Error) {
        switch error {
        case _ where isCancellationError(error):
            self = .stoppedBySystem
        case _ where BackgroundRefreshManager.isUnreachable(error):
            self = .unreachable(Self.message(of: error))
        case let error as URLError:
            self = .network(error.localizedDescription)
        default:
            self = Self.platformOutcome(for: error) ?? .failed(error.localizedDescription)
        }
    }

    private static func message(of error: Error) -> String {
        #if FA_SKIP_MODULE
        if case let FANativeTransportError.transportFailed(message) = error {
            return message
        }
        #endif
        return error.localizedDescription
    }

    private static func platformOutcome(for error: Error) -> Self? {
        #if FA_SKIP_MODULE
        if case let FANativeTransportError.transportFailed(message) = error {
            return .network(message)
        }
        if let error = error as? FAHTTPError, case .failureStatus = error {
            return .serverError(error.localizedDescription)
        }
        #else
        if let error = error as? URLSession.Error {
            return .serverError(error.localizedDescription)
        }
        #endif
        return nil
    }
}

struct BackgroundRefreshRecord: Codable, Defaults.Serializable, Equatable, Identifiable {
    let start: Date
    let end: Date
    let outcome: BackgroundRefreshOutcome

    var id: Date { start }
}

enum BackgroundRefreshHistory {
    static let retention: TimeInterval = 7 * 24 * 60 * 60
    private static let lock = NSLock()

    static func appending(
        _ record: BackgroundRefreshRecord,
        to history: [BackgroundRefreshRecord],
        now: Date
    ) -> [BackgroundRefreshRecord] {
        recent(history, now: now) + [record]
    }

    static func recent(_ history: [BackgroundRefreshRecord], now: Date) -> [BackgroundRefreshRecord] {
        history.filter { now.timeIntervalSince($0.start) < retention }
    }

    static func append(_ record: BackgroundRefreshRecord) {
        lock.withLock {
            Defaults[.backgroundRefreshHistory] = appending(
                record, to: Defaults[.backgroundRefreshHistory], now: record.end)
        }
    }
}

final class BackgroundRefreshRun: @unchecked Sendable {
    let start: Date
    private let lock = NSLock()
    private var recorded = false
    private let write: (BackgroundRefreshRecord) -> Void

    init(start: Date = Date(), write: @escaping (BackgroundRefreshRecord) -> Void = BackgroundRefreshHistory.append) {
        self.start = start
        self.write = write
    }

    func record(_ outcome: BackgroundRefreshOutcome, at end: Date = Date()) {
        let isFirst = lock.withLock {
            defer { recorded = true }
            return !recorded
        }
        guard isFirst else { return }
        write(BackgroundRefreshRecord(start: start, end: end, outcome: outcome))
    }
}
