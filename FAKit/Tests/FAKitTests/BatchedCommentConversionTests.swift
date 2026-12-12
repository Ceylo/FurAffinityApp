//
//  BatchedCommentConversionTests.swift
//  FAKit
//
//  Created by Ceylo on 01/12/2026.
//

import Foundation
import Testing
@testable import FAKit
@testable import FAPages

@MainActor
struct BatchedCommentConversionTests {
    @Test(arguments: [
        "www.furaffinity.net:journal:10516170-withcomments.html",
        "www.furaffinity.net:view:48519387-comments.html",
    ])
    func batchedConversionMatchesOneByOne(fixture: String) async throws {
        let url = URL(string: "https://www.furaffinity.net/")!
        let comments: [FAPageComment] = fixture.contains("journal")
            ? try FAJournalPage(data: testData(fixture), url: url).comments
            : try FASubmissionPage(data: testData(fixture), url: url).comments
        let messages = comments.map(\.htmlMessage)
        try #require(messages.count > 1)

        let batched = try await AttributedString.convertingFAHTMLComments(messages)
        for (message, converted) in zip(messages, batched) {
            let alone = try await AttributedString(FAHTML: message.selfContainedFAHtmlComment)
            #expect(String(converted.characters) == String(alone.characters))
            #expect(converted == alone)
        }
        #expect(batched.count == messages.count)
    }

    @Test func leadingLineBreaksMatchOneByOne() async throws {
        let messages = ["<br>Hello", "<br><br>World", "Plain"]
        let batched = try await AttributedString.convertingFAHTMLComments(messages)
        for (message, converted) in zip(messages, batched) {
            let alone = try await AttributedString(FAHTML: message.selfContainedFAHtmlComment)
            #expect(String(converted.characters) == String(alone.characters))
        }
    }
}
