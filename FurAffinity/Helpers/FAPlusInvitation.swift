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

struct FAPlusInvitationSchedule: Equatable {
    static let onboardingGrace: TimeInterval = 7 * 24 * 3600
    static let interval: TimeInterval = 30 * 24 * 3600
    static let learnMoreWindow: TimeInterval = 24 * 3600

    enum Outcome: Equatable {
        case invite
        case thank
        case none
    }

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
        if learnMoreIsRecent(now: now) { return true }
        return [lastCheck, lastDismissal].allSatisfy { date in
            date.map { now.timeIntervalSince($0) >= Self.interval } ?? true
        }
    }

    /// An inactive status right after "Learn about FA+" stays silent: the user
    /// just saw the page.
    static func outcome(previous: FAPlusStatus?, new: FAPlusStatus, learnMoreRecent: Bool) -> Outcome {
        switch new {
        case .inactive:
            learnMoreRecent ? .none : .invite
        case .active:
            learnMoreRecent || previous == .inactive ? .thank : .none
        case .unknown:
            .none
        }
    }
}
