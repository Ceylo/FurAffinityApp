//
//  FASubmissionPreviewTests.swift
//  FAKit
//

import Testing
import Foundation
import FAKit

struct FASubmissionPreviewTests {
    @Test func codableRoundTrip() throws {
        let preview = FASubmissionPreview(
            sid: 44188741,
            url: URL(string: "https://www.furaffinity.net/view/44188741/")!,
            thumbnailUrl: URL(string: "https://t.furaffinity.net/44188741@200-1637084699.jpg")!,
            thumbnailWidthOnHeightRatio: 0.81,
            title: "Commission for Someone",
            author: "someone",
            displayAuthor: "Someone",
            rating: .mature,
            blockReasons: [.tags(["cat"]), .noTags, .user]
        )
        let decoded = try JSONDecoder().decode(FASubmissionPreview.self, from: JSONEncoder().encode(preview))
        #expect(decoded == preview)
    }

    @Test func decodesPreviewStoredWithoutBlockReasons() throws {
        let preview = FASubmissionPreview(
            sid: 44188741,
            url: URL(string: "https://www.furaffinity.net/view/44188741/")!,
            thumbnailUrl: URL(string: "https://t.furaffinity.net/44188741@200-1637084699.jpg")!,
            thumbnailWidthOnHeightRatio: 0.81,
            title: "Commission for Someone",
            author: "someone",
            displayAuthor: "Someone",
            rating: .mature
        )
        var object = try #require(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(preview)) as? [String: Any]
        )
        #expect(object.removeValue(forKey: "blockReasons") != nil)
        let legacy = try JSONSerialization.data(withJSONObject: object)
        let decoded = try JSONDecoder().decode(FASubmissionPreview.self, from: legacy)
        #expect(decoded == preview)
    }
}
