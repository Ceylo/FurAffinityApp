//
//  AppTabTests.swift
//  FurAffinityTests
//
//  Created by Ceylo on 02/06/2026.
//

import Foundation
import Testing

#if FA_SKIP_MODULE
@testable import FurAffinityUI
#else
@testable import Fur_Affinity
#endif

struct AppTabTests {
    // A notification deep link keeps the current tab, except from Settings
    // (which has no navigation stack) where it falls back to Notifications.

    @Test func submissions_isPreserved() {
        #expect(AppTab.forDeepLink(current: .submissions) == .submissions)
    }

    @Test func notes_isPreserved() {
        #expect(AppTab.forDeepLink(current: .notes) == .notes)
    }

    @Test func notifications_isPreserved() {
        #expect(AppTab.forDeepLink(current: .notifications) == .notifications)
    }

    @Test func userpage_isPreserved() {
        #expect(AppTab.forDeepLink(current: .userpage) == .userpage)
    }

    @Test func settings_fallsBackToNotifications() {
        #expect(AppTab.forDeepLink(current: .settings) == .notifications)
    }
}
