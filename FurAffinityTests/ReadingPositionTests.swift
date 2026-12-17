//
//  ReadingPositionTests.swift
//  FurAffinityTests
//

import Testing
#if FA_SKIP_MODULE
@testable import FurAffinityUI
#else
@testable import Fur_Affinity
#endif

@MainActor
struct ReadingPositionTests {
    @Test func rowAcrossTheActiveHeightIsRead() {
        let position = ReadingPosition()
        #expect(!position.record(id: 1, extent: -0.5...0.2))
        #expect(position.record(id: 2, extent: 0.2...0.7))
        #expect(!position.record(id: 3, extent: 0.7...1.2))
    }

    @Test func recyclingAPrependedRowGivesTheAnchorBack() {
        let position = ReadingPosition()
        _ = position.record(id: 1, extent: 0...0.4)
        // Laid out at the top for one frame, while the anchor goes back to where it was.
        #expect(position.record(id: 9, extent: 0...0.5))
        #expect(position.recycle(id: 9) == 1)
    }

    @Test func recyclingEveryRowEndsWithNone() {
        let position = ReadingPosition()
        _ = position.record(id: 1, extent: -0.5...0.1)
        _ = position.record(id: 2, extent: 0.1...0.6)
        _ = position.record(id: 3, extent: 0.6...1.1)
        #expect(position.recycle(id: 1) == 2)
        #expect(position.recycle(id: 2) == nil)
        #expect(position.recycle(id: 3) == nil)
    }

    @Test func rowThatLeftIsForgotten() {
        let position = ReadingPosition()
        _ = position.record(id: 1, extent: 0...0.5)
        #expect(!position.record(id: 1, extent: nil))
        #expect(position.recycle(id: 2) == nil)
    }
}
