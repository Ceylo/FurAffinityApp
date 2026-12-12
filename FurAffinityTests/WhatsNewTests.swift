//
//  WhatsNewTests.swift
//  FurAffinityTests
//

import Testing

#if FA_SKIP_MODULE
@testable import FurAffinityUI
#else
@testable import Fur_Affinity
#endif

struct WhatsNewTests {
    @Test func olderLastSeen_announcesCurrent() {
        #expect(WhatsNew.versionToAnnounce(lastSeen: "1.20", current: "1.21", usedBefore: false) == "1.21")
        #expect(WhatsNew.versionToAnnounce(lastSeen: "1.9.1", current: "1.10", usedBefore: false) == "1.10")
    }

    @Test func sameOrNewerLastSeen_announcesNothing() {
        #expect(WhatsNew.versionToAnnounce(lastSeen: "1.21", current: "1.21", usedBefore: true) == nil)
        #expect(WhatsNew.versionToAnnounce(lastSeen: "1.22", current: "1.21", usedBefore: true) == nil)
    }

    @Test func noLastSeen_announcesOnlyToPreviousUsers() {
        #expect(WhatsNew.versionToAnnounce(lastSeen: nil, current: "1.21", usedBefore: true) == "1.21")
        #expect(WhatsNew.versionToAnnounce(lastSeen: nil, current: "1.21", usedBefore: false) == nil)
    }

    @Test func unparsableVersion_announcesNothing() {
        #expect(WhatsNew.versionToAnnounce(lastSeen: "garbage", current: "1.21", usedBefore: true) == nil)
        #expect(WhatsNew.versionToAnnounce(lastSeen: "1.20", current: "dev", usedBefore: true) == nil)
    }
}
