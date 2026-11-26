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

struct FAPlusInvitationSchedule {
    static let onboardingGrace: TimeInterval = 7 * 24 * 3600
    static let interval: TimeInterval = 30 * 24 * 3600
    static let learnMoreWindow: TimeInterval = 24 * 3600
    static let learnMoreRecheck: TimeInterval = 15 * 60

    var firstLaunch: Date
    var lastCheck: Date?
    var lastDismissal: Date?
    var learnMoreTapped: Date?

    func learnMoreIsRecent(now: Date) -> Bool {
        guard let learnMoreTapped else { return false }
        return now.timeIntervalSince(learnMoreTapped) < Self.learnMoreWindow
    }

    func shouldCheck(now: Date) -> Bool {
        guard now.timeIntervalSince(firstLaunch) >= Self.onboardingGrace else { return false }
        func elapsed(since date: Date?, _ delay: TimeInterval) -> Bool {
            date.map { now.timeIntervalSince($0) >= delay } ?? true
        }
        if learnMoreIsRecent(now: now) {
            return elapsed(since: lastCheck, Self.learnMoreRecheck)
        }
        return elapsed(since: lastCheck, Self.interval) && elapsed(since: lastDismissal, Self.interval)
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
