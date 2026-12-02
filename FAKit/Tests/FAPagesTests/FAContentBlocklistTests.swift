//
//  FAContentBlocklistTests.swift
//  FAKit
//
//  Created by Ceylo on 26/11/2026.
//

import Testing
import Foundation
import SwiftSoup
@testable import FAPages

struct FAContentBlocklistTests {
    @Test
    func feedWithBlockedTag_blocksOnlyMatchingSubmission() throws {
        let data = testData("www.furaffinity.net:msg:submissions-blocked-tag.html")
        let page = try FASubmissionsPage(data: data, url: FAURLs.submissionsUrl)
        let submissions = page.submissions.compactMap { $0 }
        #expect(submissions.count == 72)
        let blocked = submissions.filter { !$0.blockReasons.isEmpty }
        #expect(blocked.map(\.sid) == [67157955])
        #expect(blocked.first?.blockReasons == [.tags(["streams"])])
    }

    @Test
    func submissionWithBlockedTag_isBlocked() throws {
        let data = testData("www.furaffinity.net:view:67157955-blocked-tag.html")
        let page = try FASubmissionPage(data: data, url: FAURLs.submissionUrl(sid: 67157955))
        #expect(page.blockReasons == [.tags(["streams"])])
    }

    private func blocklist(
        loggedIn: Bool = true, tags: String = "", users: String = "", hideTagless: Bool = false
    ) throws -> FAContentBlocklist {
        let html = """
        <html><body data-user-logged-in="\(loggedIn ? 1 : 0)" data-tag-blocklist="\(tags)" \
        data-user-blocklist="\(users)" data-tag-blocklist-hide-tagless="\(hideTagless ? 1 : 0)"></body></html>
        """
        return try FAContentBlocklist(SwiftSoup.parse(html))
    }

    private let metaTags = "u_artist c_all t_all s_unspecified_any"

    @Test
    func tagMatch_isExactCaseSensitiveAndDeduped() throws {
        let list = try blocklist(tags: "  cat \n dog  ")
        #expect(list.reasons(forDataTags: "\(metaTags) cat Dog cat") == [.tags(["cat"])])
        #expect(list.reasons(forDataTags: "\(metaTags) cats Cat") == [])
        #expect(list.reasons(forDataTags: "  \(metaTags) dog cat ") == [.tags(["dog", "cat"])])
    }

    @Test
    func metaTag_canMatch() throws {
        let list = try blocklist(tags: "c_all")
        #expect(list.reasons(forDataTags: "\(metaTags) art") == [.tags(["c_all"])])
    }

    @Test
    func tagless_blocksOnlyWithFlagAndAtMostMetaTags() throws {
        #expect(try blocklist(hideTagless: true).reasons(forDataTags: metaTags) == [.noTags])
        #expect(try blocklist(hideTagless: true).reasons(forDataTags: "\(metaTags) art") == [])
        #expect(try blocklist().reasons(forDataTags: metaTags) == [])
    }

    @Test
    func userMatch_normalizesNamesAndLowercasesTokens() throws {
        #expect(FAContentBlocklist.userTag("some.user") == "u_some_user")
        #expect(FAContentBlocklist.userTag("_a..b-c__") == "u_a_b-c")
        let list = try blocklist(users: "Some.User")
        #expect(list.reasons(forDataTags: "U_Some_User c_all t_all s_any art") == [.user])
        #expect(list.reasons(forDataTags: "u_other c_all t_all s_any art") == [])
    }

    @Test
    func allReasons_areReported() throws {
        let list = try blocklist(tags: "c_all", users: "artist", hideTagless: true)
        #expect(list.reasons(forDataTags: metaTags) == [.tags(["c_all"]), .noTags, .user])
    }

    @Test
    func loggedOut_blocksNothing() throws {
        let list = try blocklist(loggedIn: false, tags: "cat", users: "artist", hideTagless: true)
        #expect(list.reasons(forDataTags: metaTags) == [])
        #expect(list.reasons(forDataTags: "\(metaTags) cat") == [])
    }
}
