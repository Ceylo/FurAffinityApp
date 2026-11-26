//
//  ReleaseNotesTests.swift
//  FurAffinityTests
//

import Testing

#if FA_SKIP_MODULE
@testable import FurAffinityUI
#else
@testable import Fur_Affinity
#endif

struct ReleaseNotesTests {
    private typealias Block = ReleaseNotes.Block

    @Test func parse_readsHeadingsBulletsAndParagraphs() {
        let blocks = ReleaseNotes.parse("Intro\r\nstill intro\r\n\r\n# Title\r\n## Sub\r\n- one\r\n  - nested\r\n* two")
        #expect(blocks == [
            .paragraph("Intro still intro"),
            .heading(level: 1, text: "Title"),
            .heading(level: 2, text: "Sub"),
            .bullet(depth: 0, text: "one"),
            .bullet(depth: 1, text: "nested"),
            .bullet(depth: 0, text: "two"),
        ])
    }

    @Test func parse_fixture() throws {
        let blocks = ReleaseNotes.parse(ReleaseNotes.fixture_1_20)
        try #require(blocks.count == 18)
        #expect(blocks[2] == .heading(level: 1, text: "Android"))
        #expect(blocks[3] == .paragraph("A big part of the features are now available on Android. New in this release:"))
        #expect(blocks[11] == .bullet(depth: 1, text: "Each notification shows its author with their avatar, as a conversation. Long-pressing the app icon offers shortcuts to recent authors' user pages."))
        #expect(blocks[16] == .heading(level: 2, text: "🐞 Bugfixes"))
    }

    @Test func iOS_dropsAndroidSectionAndLonePlatformHeading() {
        let blocks = ReleaseNotes.blocks(from: ReleaseNotes.fixture_1_20, for: .iOS, includingPreamble: false)
        #expect(blocks.first == .heading(level: 2, text: "🌟 Improvements"))
        #expect(!blocks.contains(.heading(level: 1, text: "Android")))
        #expect(!blocks.contains(.heading(level: 1, text: "iOS and Android")))
        #expect(blocks.count == 5)
    }

    @Test func android_keepsBothPlatformSections() {
        let blocks = ReleaseNotes.blocks(from: ReleaseNotes.fixture_1_20, for: .android, includingPreamble: false)
        #expect(blocks.first == .heading(level: 1, text: "Android"))
        #expect(blocks.contains(.heading(level: 1, text: "iOS and Android")))
        #expect(blocks.count == 16)
    }

    @Test func preamble_keptOnlyWhenAsked() {
        let with = ReleaseNotes.blocks(from: ReleaseNotes.fixture_1_20, for: .iOS, includingPreamble: true)
        #expect(with.first == .paragraph(String(ReleaseNotes.fixture_1_20.prefix { !$0.isNewline })))
        #expect(with.count == 7)
    }

    @Test func nonPlatformSection_isKept() {
        let blocks = ReleaseNotes.blocks(from: "# Notes\n- a\n# Android\n- b", for: .iOS, includingPreamble: false)
        #expect(blocks == [.heading(level: 1, text: "Notes"), .bullet(depth: 0, text: "a")])
    }

    @Test func lonePlatformSection_withoutPreamble_isKept() {
        let blocks = ReleaseNotes.blocks(from: "# iOS\n## Bugfixes\n- a\n# Android\n- b", for: .iOS, includingPreamble: false)
        #expect(blocks == [.heading(level: 2, text: "Bugfixes"), .bullet(depth: 0, text: "a")])
    }

    @Test func bodyWithoutTopHeading_isAllNotes() {
        let blocks = ReleaseNotes.blocks(from: "## Bugfixes\n- a", for: .iOS, includingPreamble: false)
        #expect(blocks == [.heading(level: 2, text: "Bugfixes"), .bullet(depth: 0, text: "a")])
    }

    @Test func preambleBeforeOtherPlatformOnly_showsNothing() {
        #expect(ReleaseNotes.blocks(from: "Intro\n# Android\n- b", for: .iOS, includingPreamble: false).isEmpty)
    }
}
