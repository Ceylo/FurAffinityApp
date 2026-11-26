//
//  FAPlusInvitationScheduleTests.swift
//  FurAffinityTests
//

import Foundation
import Testing
import FAKit
#if FA_SKIP_MODULE
@testable import FurAffinityUI
#else
@testable import Fur_Affinity
#endif

struct FAPlusInvitationScheduleTests {
    private let day: TimeInterval = 24 * 3600
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    @Test
    func graceKeepsANewInstallSilent() {
        let schedule = FAPlusInvitationSchedule(firstLaunch: start)
        #expect(!schedule.shouldCheck(now: start + 7 * day - 1))
        #expect(schedule.shouldCheck(now: start + 7 * day))

        let learnedMore = FAPlusInvitationSchedule(firstLaunch: start, learnMoreTapped: start + day)
        #expect(learnedMore.shouldCheck(now: start + 2 * day - 1))
    }

    @Test
    func checksAgain30DaysAfterTheLastCheckAndDismissal() {
        let checked = start + 10 * day
        let schedule = FAPlusInvitationSchedule(firstLaunch: start, lastCheck: checked)
        #expect(!schedule.shouldCheck(now: checked + 30 * day - 1))
        #expect(schedule.shouldCheck(now: checked + 30 * day))

        let dismissed = FAPlusInvitationSchedule(
            firstLaunch: start, lastCheck: checked, lastDismissal: checked + 5 * day
        )
        #expect(!dismissed.shouldCheck(now: checked + 30 * day))
        #expect(dismissed.shouldCheck(now: checked + 35 * day))
    }

    @Test
    func learnMoreChecksOnEveryForegroundFor24Hours() {
        let tapped = start + 10 * day
        let schedule = FAPlusInvitationSchedule(
            firstLaunch: start, lastCheck: tapped, lastDismissal: tapped, learnMoreTapped: tapped
        )
        #expect(schedule.shouldCheck(now: tapped + 1))
        #expect(schedule.learnMoreIsRecent(now: tapped + day - 1))
        #expect(!schedule.shouldCheck(now: tapped + day))
    }

    @Test
    func overlays() {
        typealias S = FAPlusInvitationSchedule
        #expect(S.overlay(previous: nil, new: .inactive, learnMoreRecent: false) == .invitation)
        #expect(S.overlay(previous: .inactive, new: .inactive, learnMoreRecent: true) == nil)
        #expect(S.overlay(previous: .inactive, new: .active, learnMoreRecent: false) == .thanks)
        #expect(S.overlay(previous: .active, new: .active, learnMoreRecent: true) == .thanks)
        #expect(S.overlay(previous: .active, new: .active, learnMoreRecent: false) == nil)
        #expect(S.overlay(previous: nil, new: .active, learnMoreRecent: false) == nil)
    }
}
