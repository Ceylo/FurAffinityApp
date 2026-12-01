//
//  FAPlusInvitation.swift
//  FurAffinity
//
//  Created by Ceylo on 26/11/2026.
//

import Foundation
import FAKit

enum FAPlusOverlay: Equatable {
    case invitation
    case thanks
}

enum FAPlusStatusFetch: Equatable {
    case idle
    case fetching
    case failed
}

struct FAPlusInvitationSchedule {
    static let onboardingGrace: TimeInterval = 7 * 24 * 3600
    static let interval: TimeInterval = 30 * 24 * 3600
    static let learnMoreWindow: TimeInterval = 24 * 3600

    var firstLaunch: Date
    var lastCheck: Date?
    var lastDismissal: Date?
    var learnMoreTapped: Date?

    func learnMoreIsRecent(now: Date) -> Bool {
        guard let learnMoreTapped else { return false }
        return now.timeIntervalSince(learnMoreTapped) < Self.learnMoreWindow
    }

    func shouldCheck(now: Date) -> Bool {
        func elapsed(since date: Date?, _ delay: TimeInterval) -> Bool {
            date.map { now.timeIntervalSince($0) >= delay } ?? true
        }
        return learnMoreIsRecent(now: now)
            || (elapsed(since: firstLaunch, Self.onboardingGrace)
                && elapsed(since: lastCheck, Self.interval)
                && elapsed(since: lastDismissal, Self.interval))
    }

    /// An inactive status right after "Learn about FA+" stays silent: the user
    /// just saw the page.
    static func overlay(previous: FAPlusStatus?, new: FAPlusStatus, learnMoreRecent: Bool) -> FAPlusOverlay? {
        switch new {
        case .inactive:
            learnMoreRecent ? nil : .invitation
        case .active:
            learnMoreRecent || previous == .inactive ? .thanks : nil
        }
    }
}
