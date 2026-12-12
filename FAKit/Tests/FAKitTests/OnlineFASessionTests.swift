//
//  OnlineFASessionTests.swift
//

import Testing
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import FAPages
@testable import FAKit

private let authCookie = HTTPCookie(properties: [
    .name: "a",
    .value: "fakevalue",
    .domain: "furaffinity.net",
    .path: "/"
])!

private func makeLoggedInSession(extraData: [URL: Data] = [:]) async throws -> OnlineFASession {
    var data = [FAURLs.homeUrl: testData("www.furaffinity.net:loggedin.html")]
    data.merge(extraData) { _, new in new }
    let mock = MockHTTPDataSource(dataForUrl: data)
    let session = try await OnlineFASession(cookies: [authCookie], dataSource: mock)
    return try session.unwrap()
}

@MainActor
struct OnlineFASessionTests {
    @Test
    func feedSource_establishesSessionFromTheFeedAlone() async throws {
        let sid = 60097041
        let feedUrl = FAURLs.submissionsUrl(from: sid)
        let source = MockHTTPDataSource(dataForUrl: [
            feedUrl: testData("www.furaffinity.net:msg:submissions-firstpage.html")
        ])
        let session = try await OnlineFASession(
            cookies: [authCookie], dataSource: source, source: .submissionsFeed(from: sid)
        ).unwrap()
        #expect(session.username == "furrycount")
        #expect(session.displayUsername == "Furrycount")
        #expect(source.requestCount == 1)

        let previews = try await session.submissionPreviews(from: sid, order: .newestFirst)
        #expect(previews.count == 72)
        #expect(source.requestCount == 1)

        // One-shot: the next fetch for the same position goes to the network.
        _ = try await session.submissionPreviews(from: sid, order: .newestFirst)
        #expect(source.requestCount(for: feedUrl) == 2)
    }

    @Test
    func feedSource_otherPositionIsFetched() async throws {
        let sid = 60097041
        let feed = testData("www.furaffinity.net:msg:submissions-firstpage.html")
        let source = MockHTTPDataSource(dataForUrl: [
            FAURLs.submissionsUrl(from: sid): feed,
            FAURLs.latest72SubmissionsUrl: feed,
        ])
        let session = try await OnlineFASession(
            cookies: [authCookie], dataSource: source, source: .submissionsFeed(from: sid)
        ).unwrap()

        _ = try await session.submissionPreviews(from: nil, order: .newestFirst)
        #expect(source.requestCount(for: FAURLs.latest72SubmissionsUrl) == 1)
        // A mismatch drops the prefetch rather than serving it later.
        _ = try await session.submissionPreviews(from: sid, order: .newestFirst)
        #expect(source.requestCount(for: FAURLs.submissionsUrl(from: sid)) == 2)
    }

    @Test
    func feedSource_otherOrderIsFetched() async throws {
        let sid = 60097041
        let feed = testData("www.furaffinity.net:msg:submissions-firstpage.html")
        let oldestFirstUrl = FAURLs.submissionsUrl(order: .oldestFirst, from: sid)
        let source = MockHTTPDataSource(dataForUrl: [
            FAURLs.submissionsUrl(from: sid): feed,
            oldestFirstUrl: feed,
        ])
        let session = try await OnlineFASession(
            cookies: [authCookie], dataSource: source, source: .submissionsFeed(from: sid)
        ).unwrap()

        _ = try await session.submissionPreviews(from: sid, order: .oldestFirst)
        #expect(source.requestCount(for: oldestFirstUrl) == 1)
    }

    @Test
    func feedSource_loggedOutPageThrowsLikeTheHomePage() async throws {
        let loggedOut = testData("www.furaffinity.net:loggedout.html")
        let source = MockHTTPDataSource(dataForUrl: [
            FAURLs.latest72SubmissionsUrl: loggedOut,
            FAURLs.homeUrl: loggedOut,
        ])
        await #expect(throws: OnlineFASession.Error.self) {
            try await OnlineFASession(
                cookies: [authCookie], dataSource: source, source: .submissionsFeed(from: nil)
            )
        }
    }

    @Test
    func feedSource_unparseableFeedFallsBackToHomePage() async throws {
        let source = MockHTTPDataSource(dataForUrl: [
            // Not UTF-8, so the feed parser throws.
            FAURLs.latest72SubmissionsUrl: Data([0xFF, 0xFE]),
            FAURLs.homeUrl: testData("www.furaffinity.net:loggedin.html"),
        ])
        let session = try await OnlineFASession(
            cookies: [authCookie], dataSource: source, source: .submissionsFeed(from: nil)
        ).unwrap()
        #expect(session.username == "furrycount")
        #expect(source.requestCount(for: FAURLs.homeUrl) == 1)
    }

    @Test
    func feedSource_noAuthCookieMakesNoRequest() async throws {
        let source = MockHTTPDataSource(dataForUrl: [:])
        let session = try await OnlineFASession(
            cookies: [], dataSource: source, source: .submissionsFeed(from: nil)
        )
        #expect(session == nil)
        #expect(source.requestCount == 0)
    }

    @Test
    func submission_returnsPopulatedSubmission() async throws {
        let submissionUrl = URL(string: "https://www.furaffinity.net/view/49338772/")!
        let session = try await makeLoggedInSession(extraData: [
            submissionUrl: testData("www.furaffinity.net:view:49338772-nocomment.html")
        ])
        let submission = try await session.submission(for: submissionUrl)
        #expect(!submission.title.isEmpty)
        #expect(!submission.author.isEmpty)
        #expect(submission.blockReasons.isEmpty)
    }

    @Test
    func submissionPreviews_carryBlockReasons() async throws {
        let session = try await makeLoggedInSession(extraData: [
            FAURLs.latest72SubmissionsUrl: testData("www.furaffinity.net:msg:submissions-blocked-tag.html")
        ])
        let previews = try await session.submissionPreviews(from: nil, order: .newestFirst)
        #expect(previews.filter { !$0.blockReasons.isEmpty }.map(\.sid) == [67157955])
        #expect(previews.first { $0.sid == 67157955 }?.blockReasons == [.tags(["streams"])])
    }

    @Test
    func submission_carriesBlockReasons() async throws {
        let submissionUrl = FAURLs.submissionUrl(sid: 67157955)
        let session = try await makeLoggedInSession(extraData: [
            submissionUrl: testData("www.furaffinity.net:view:67157955-blocked-tag.html")
        ])
        let submission = try await session.submission(for: submissionUrl)
        #expect(submission.blockReasons == [.tags(["streams"])])
        #expect(submission.togglingFavorite().blockReasons == submission.blockReasons)
    }

    @Test
    func search_returnsResults() async throws {
        let searchUrl = FAURLs.searchUrl(for: .default)
        let session = try await makeLoggedInSession(extraData: [
            searchUrl: testData("www.furaffinity.net:search:")
        ])
        let results = try await session.search(.default)
        #expect(results.previews.count == 72)
        #expect(results.previews.first?.sid == 65413735)
        #expect(results.displayingRecentUploads == true)
        #expect(results.allowedRatings == [.general])
    }

    @Test
    func notePreviews_returnsPreviewsFromInbox() async throws {
        let session = try await makeLoggedInSession(extraData: [
            FAURLs.notesInboxUrl: testData("www.furaffinity.net:msg:pms-unread.html")
        ])
        let previews = try await session.notePreviews(from: .inbox)
        #expect(!previews.isEmpty)
    }

    @Test
    func notificationPreviews_returnsAllCategories() async throws {
        let session = try await makeLoggedInSession(extraData: [
            FAURLs.notificationsUrl: testData("www.furaffinity.net:msg:others-comments-journals-shout.html")
        ])
        let notifications = try await session.notificationPreviews()
        let hasAnyNotifications = !notifications.submissionComments.isEmpty
            || !notifications.journalComments.isEmpty
            || !notifications.shouts.isEmpty
            || !notifications.journals.isEmpty
        #expect(hasAnyNotifications)
    }

    @Test
    func user_returnsPopulatedUser() async throws {
        let userUrl = try FAURLs.userpageUrl(for: "terriniss")
        let session = try await makeLoggedInSession(extraData: [
            userUrl: testData("www.furaffinity.net:user:terriniss.html")
        ])
        let user = try await session.user(for: userUrl)
        #expect(!user.name.isEmpty)
        #expect(!user.displayName.isEmpty)
    }

    @Test
    func faPlusStatus_readsThePlusPage() async throws {
        let session = try await makeLoggedInSession(extraData: [
            FAURLs.plusUrl: testData("www.furaffinity.net:plus:inactive.html")
        ])
        #expect(try await session.faPlusStatus() == .inactive)
    }

    @Test
    func announcements_areFetched() async throws {
        let session = try await makeLoggedInSession(extraData: [
            FAURLs.announcementsUrl: testData("www.furaffinity.net:announcements.html")
        ])
        let announcements = try await session.announcements()
        #expect(announcements.announcements.count == 30)
        #expect(announcements.unreadCount == 15)
    }

    @Test
    func markAllAnnouncementsRead_throwsWhenItemsStayUnread() async throws {
        let session = try await makeLoggedInSession(extraData: [
            FAURLs.announcementsUrl: testData("www.furaffinity.net:announcements.html")
        ])
        let announcements = try await session.announcements()
        await #expect(throws: OnlineFASession.Error.self) {
            try await session.markAllAnnouncementsRead(announcements)
        }
    }
}
