//
//  OnlineFASession.swift
//
//
//  Created by Ceylo on 30/06/2024.
//

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import FAPages

public class OnlineFASession: FASession {
    enum Error: LocalizedError {
        /// An error caused by failing to parse the received data
        case parsingError(sourceUrl: URL, underlyingError: Swift.Error?)
        
        /// An error caused by a request made with invalid data
        case internalInconsistency
        
        /// An error with a message provided by furaffinity.net
        case FASystemMessageResponse(String)
        
        var errorDescription: String? {
            switch self {
            case let .FASystemMessageResponse(message):
                return "Message from furaffinity.net:\n\(message)"
            case let .parsingError(sourceUrl, underlyingError):
                let baseDescription = "The data read from \(sourceUrl) could not be interpreted by the application."
                if let underlyingError {
                    return baseDescription + "\nUnderlying error: \(underlyingError)."
                } else {
                    return baseDescription
                }
            case .internalInconsistency:
                return "An internal error happened."
            }
        }
    }
    
    public let username: String
    public let displayUsername: String
    private let cookies: [HTTPCookie]
    private let dataSource: HTTPDataSource

    /// The feed page the session was established from, if any. The first
    /// `submissionPreviews(from:)` takes it, and gets it only for the same `sid`.
    private let prefetchLock = NSLock()
    private var prefetchedFeed: (sid: Int?, previews: [FASubmissionPreview])?

    public init(
        username: String,
        displayUsername: String,
        cookies: [HTTPCookie],
        dataSource: HTTPDataSource
    ) {
        self.username = username
        self.displayUsername = displayUsername
        self.cookies = cookies
        self.dataSource = dataSource
    }
    
    nonisolated public static func == (lhs: OnlineFASession, rhs: OnlineFASession) -> Bool {
        lhs.username == rhs.username
    }
    
    /// Drops the parser's `nil` (unparseable) entries and maps the rest to
    /// `FASubmissionPreview`, logging how many survived. `label` distinguishes the
    /// feed ("submission previews") and search ("search results") log lines.
    private func previews(
        from submissions: [FASubmissionsPage.Submission?],
        label: String
    ) -> [FASubmissionPreview] {
        let previews = submissions
            .compactMap { $0 }
            .map { FASubmissionPreview($0) }
        logger.info("Got \(submissions.count) \(label) (\(previews.count) after filter)")
        return previews
    }

    // MARK: - Submissions feed
    public func submissionPreviews(from sid: Int?) async throws -> [FASubmissionPreview] {
        if let prefetched = takePrefetchedFeed(from: sid) {
            return prefetched
        }
        let page = try await Self.submissionsPage(from: sid, cookies: cookies, dataSource: dataSource)
        return previews(from: page.submissions, label: "submission previews")
    }

    private func takePrefetchedFeed(from sid: Int?) -> [FASubmissionPreview]? {
        prefetchLock.withLock {
            defer { prefetchedFeed = nil }
            guard let prefetchedFeed, prefetchedFeed.sid == sid else { return nil }
            logger.info("Serving the submission previews prefetched with the session")
            return prefetchedFeed.previews
        }
    }

    private static func submissionsPage(
        from sid: Int?,
        cookies: [HTTPCookie],
        dataSource: HTTPDataSource
    ) async throws -> FASubmissionsPage {
        let url = if let sid {
            FAURLs.submissionsUrl(from: sid)
        } else {
            FAURLs.latest72SubmissionsUrl
        }
        let data = try await dataSource.httpData(from: url, cookies: cookies)
        return try await make(FASubmissionsPage.self, with: data, url: url)
    }
    
    public func deleteSubmissionPreviews(_ previews: [FASubmissionPreview]) async throws {
        let url = try FAURLs.submissionsUrl(from: previews.max().unwrap().sid)
        let params: [URLQueryItem] = [
            .init(name: "messagecenter-action", value: "remove_checked")
        ] + previews.map {
            URLQueryItem(name: "submissions[]", value: "\($0.id)")
        }
        
        let data = try await dataSource.httpData(from: url, cookies: cookies, method: .POST, parameters: params)
        let page = try await make(FASubmissionsPage.self, with: data, url: url)
        guard !page.submissions.compactMap({ $0 }).map({ FASubmissionPreview($0) }).contains(previews) else {
            throw Error.parsingError(sourceUrl: url, underlyingError: nil)
        }
    }
    
    public func nukeSubmissions() async throws {
        let url = FAURLs.latest72SubmissionsUrl
        let params: [URLQueryItem] = [
            .init(name: "messagecenter-action", value: "nuke_notifications"),
        ]
        
        let data = try await dataSource.httpData(from: url, cookies: cookies, method: .POST, parameters: params)
        _ = try await make(FASubmissionsPage.self, with: data, url: url)
    }
    
    // MARK: - Search
    public func search(_ query: FASearchQuery) async throws -> FASearchResults {
        let url = FAURLs.searchUrl(for: query)
        let data = try await dataSource.httpData(from: url, cookies: cookies)
        let page = try await make(FASearchPage.self, with: data, url: url)

        return FASearchResults(
            previews: previews(from: page.submissions, label: "search results"),
            allowedRatings: page.allowedRatings,
            displayingRecentUploads: page.displayingRecentUploads
        )
    }

    // MARK: - User gallery
    public func galleryLike(for url: URL) async throws -> FAUserGalleryLike {
        let data = try await dataSource.httpData(from: url, cookies: cookies)
        let page = try await make(FAUserGalleryLikePage.self, with: data, url: url)
        
        let gallery = FAUserGalleryLike(page, url: url)
        logger.info("Got \(page.previews.count) submission previews (\(gallery.previews.count) after filter)")
        return gallery
    }
    
    // MARK: - Submissions
    public func submission(for url: URL) async throws -> FASubmission {
        let data = try await dataSource.httpData(from: url, cookies: cookies)
        let page = try await make(FASubmissionPage.self, with: data, url: url)
        
        return try await FASubmission(page, url: url)
    }
    
    public func file(at url: URL) async throws -> Data {
        try await dataSource.httpData(from: url, cookies: cookies)
    }

    public func toggleFavorite(for submission: FASubmission) async throws -> FASubmission {
        let data = try await dataSource.httpData(from: submission.favoriteUrl, cookies: cookies)
        let page = try await make(FASubmissionPage.self, with: data, url: submission.url)
        
        return try await FASubmission(page, url: submission.url)
    }
    
    public func postComment<C: Commentable>(on commentable: C, replytoCid: Int?, contents: String) async throws -> C {
        let replyToValue = replytoCid.flatMap { "\($0)" } ?? ""
        let params: [URLQueryItem] = [
            .init(name: "f", value: "0"), // Not needed for all commentable types but doesn't harm
            .init(name: "action", value: replytoCid != nil ? "replyto" : "reply"),
            .init(name: "replyto", value: replyToValue),
            .init(name: "reply", value: contents),
            .init(name: "submit", value: "Post Comment")
        ]
        
        let data = try await dataSource.httpData(from: commentable.url, cookies: cookies, method: .POST, parameters: params)
        let page = try await make(C.PageType.self, with: data, url: commentable.url)
        
        return try await C(page, url: commentable.url)
    }
    
    // MARK: - Journals
    public func journals(for url: URL) async throws -> FAUserJournals {
        let data = try await dataSource.httpData(from: url, cookies: cookies)
        let page = try await make(FAUserJournalsPage.self, with: data, url: url)
        return FAUserJournals(page)
    }
    
    public func journal(for url: URL) async throws -> FAJournal {
        let data = try await dataSource.httpData(from: url, cookies: cookies)
        let page = try await make(FAJournalPage.self, with: data, url: url)
        
        return try await FAJournal(page, url: url)
    }
    
    // MARK: - Notes
    public func notePreviews(from box: NotesBox) async throws -> [FANotePreview] {
        let data = try await dataSource.httpData(from: box.url, cookies: cookies)
        let page = try await make(FANotesPage.self, with: data, url: box.url)
        let headers = page.noteHeaders
            .compactMap { $0 }
            .map { FANotePreview($0) }
        
        logger.info("Got \(page.noteHeaders.count) note previews (\(headers.count) after filter)")
        return headers
    }
    
    public func note(for url: URL) async throws -> FANote {
        let data = try await dataSource.httpData(from: url, cookies: cookies)
        let page = try await make(FANotePage.self, with: data, url: url)
        
        return try await FANote(page, url: url)
    }
    
    public func sendNote(toUsername: String, subject: String, message: String) async throws -> Void {
        guard let newNoteUrl = FAURLs.newNoteUrl(for: toUsername) else {
            logger.error("Failed getting new note url for user \"\(toUsername)\"")
            throw Error.internalInconsistency
        }
        
        let data = try await dataSource.httpData(from: newNoteUrl, cookies: cookies)
        let page = try await make(FANewNotePage.self, with: data, url: newNoteUrl)
        
        try await sendNote(
            apiKey: page.apiKey,
            toUsername: toUsername,
            subject: subject,
            message: message
        )
    }
    
    public func sendNote(apiKey: String, toUsername: String, subject: String, message: String) async throws -> Void {
        let url = URL(string: "https://www.furaffinity.net/msg/send/")!
        let params: [URLQueryItem] = [
            .init(name: "key", value: apiKey),
            .init(name: "to", value: toUsername),
            .init(name: "subject", value: subject),
            .init(name: "message", value: message),
        ]
        
        let data = try await dataSource.httpData(from: url, cookies: cookies, method: .POST, parameters: params)
        _ = try await make(FANotesPage.self, with: data, url: url)
        
        logger.debug("Note successfully delivered to \(toUsername)")
    }
    
    public func moveNotes(_ notes: [FANotePreview], to box: NotesBox) async throws -> [FANotePreview] {
        try await moveNotes(notes, to: box.rawValue)
    }
    
    public func markNotesAsUnread(_ notes: [FANotePreview]) async throws -> [FANotePreview] {
        try await moveNotes(notes, to: "unread")
    }
    
    private func moveNotes(_ notes: [FANotePreview], to box: String) async throws -> [FANotePreview] {
        let url = URL(string: "https://www.furaffinity.net/msg/pms/")!
        let params: [URLQueryItem] = [
            URLQueryItem(name: "manage_notes", value: "1"),
            URLQueryItem(name: "move_to", value: box),
        ] + notes.map {
            URLQueryItem(name: "items[]", value: String($0.id))
        }
        
        let data = try await dataSource.httpData(from: url, cookies: cookies, method: .POST, parameters: params)
        let page = try await make(FANotesPage.self, with: data, url: url)
        return page.noteHeaders
            .compactMap { $0 }
            .map { FANotePreview($0) }
    }
    
    // MARK: - Notifications
    public func notificationPreviews() async throws -> FANotificationPreviews {
        try await notificationPreviews(method: .GET, parameters: [])
    }
    
    public func deleteSubmissionCommentNotifications(_ notifications: [FANotificationPreview]) async throws -> FANotificationPreviews {
        try await notificationPreviews(method: .POST, parameters: [
            URLQueryItem(name: "remove-submission-comments", value: "Remove Selected Comments"),
        ] + notifications.map {
            URLQueryItem(name: "comments-submissions[]", value: "\($0.id)")
        })
    }
    
    public func deleteJournalCommentNotifications(_ notifications: [FANotificationPreview]) async throws -> FANotificationPreviews {
        try await notificationPreviews(method: .POST, parameters: [
            URLQueryItem(name: "remove-journal-comments", value: "Remove Selected Comments"),
        ] + notifications.map {
            URLQueryItem(name: "comments-journals[]", value: "\($0.id)")
        })
    }
    
    public func deleteShoutNotifications(_ notifications: [FANotificationPreview]) async throws -> FANotificationPreviews {
        try await notificationPreviews(method: .POST, parameters: [
            URLQueryItem(name: "remove-shouts", value: "Remove Selected Shouts"),
        ] + notifications.map {
            URLQueryItem(name: "shouts[]", value: "\($0.id)")
        })
    }
    
    public func deleteJournalNotifications(_ notifications: [FANotificationPreview]) async throws -> FANotificationPreviews {
        try await notificationPreviews(method: .POST, parameters: [
            URLQueryItem(name: "remove-journals", value: "Remove Selected Journals"),
        ] + notifications.map {
            URLQueryItem(name: "journals[]", value: "\($0.id)")
        })
    }
    
    public func nukeAllSubmissionCommentNotifications() async throws -> FANotificationPreviews {
        try await notificationPreviews(method: .POST, parameters: [
            URLQueryItem(name: "nuke-submission-comments", value: "Nuke Submission Comments")
        ])
    }
    
    public func nukeAllJournalCommentNotifications() async throws -> FANotificationPreviews {
        try await notificationPreviews(method: .POST, parameters: [
            URLQueryItem(name: "nuke-journal-comments", value: "Nuke Journal Comments")
        ])
    }
    
    public func nukeAllShoutNotifications() async throws -> FANotificationPreviews {
        try await notificationPreviews(method: .POST, parameters: [
            URLQueryItem(name: "nuke-shouts", value: "Nuke Shouts")
        ])
    }
    
    public func nukeAllJournalNotifications() async throws -> FANotificationPreviews {
        try await notificationPreviews(method: .POST, parameters: [
            URLQueryItem(name: "nuke-journals", value: "Nuke Journals")
        ])
    }
    
    private func notificationPreviews(method: HTTPMethod, parameters: [URLQueryItem]) async throws -> FANotificationPreviews {
        let data = try await dataSource.httpData(from: FAURLs.notificationsUrl, cookies: cookies, method: method, parameters: parameters)
        let page = try await make(FANotificationsPage.self, with: data, url: FAURLs.notificationsUrl)
        
        let notificationCount = page.submissionCommentHeaders.count + page.journalCommentHeaders.count + page.journalHeaders.count
        logger.info("Got \(notificationCount) notification previews")
        
        let submissionCommentHeaders = page.submissionCommentHeaders
            .map(FANotificationPreview.init)
        let journalCommentHeaders = page.journalCommentHeaders
            .map(FANotificationPreview.init)
        let shoutHeaders = page.shoutHeaders
            .map(FANotificationPreview.init)
        let journalHeaders = page.journalHeaders
            .map(FANotificationPreview.init)

        return .init(
            submissionComments: submissionCommentHeaders,
            journalComments: journalCommentHeaders,
            shouts: shoutHeaders,
            journals: journalHeaders,
            announcements: page.announcementsSummary
        )
    }
    
    // MARK: - Announcements
    public func announcements() async throws -> FAAnnouncements {
        try await announcements(method: .GET, parameters: [])
    }
    
    public func markAllAnnouncementsRead(_ current: FAAnnouncements) async throws -> FAAnnouncements {
        let url = FAURLs.announcementsUrl
        let key = try current.markAllReadKey.unwrap()
        let result = try await announcements(method: .POST, parameters: [
            URLQueryItem(name: "key", value: key),
            URLQueryItem(name: "mark_all_read", value: "1"),
        ])
        guard result.unreadCount == 0 else {
            throw Error.parsingError(sourceUrl: url, underlyingError: nil)
        }
        return result
    }
    
    private func announcements(method: HTTPMethod, parameters: [URLQueryItem]) async throws -> FAAnnouncements {
        let url = FAURLs.announcementsUrl
        let data = try await dataSource.httpData(from: url, cookies: cookies, method: method, parameters: parameters)
        let announcements = try await make(FAAnnouncements.self, with: data, url: url)
        logger.info("Got \(announcements.announcements.count) announcements, \(announcements.unreadCount) unread")
        return announcements
    }
    
    // MARK: - Users
    public func user(for url: URL) async throws -> FAUser {
        let data = try await dataSource.httpData(from: url, cookies: cookies)
        return try await loadUser(from: data, url: url)
    }
    
    private nonisolated func loadUser(from data: Data, url: URL) async throws -> FAUser {
        let page = try await make(FAUserPage.self, with: data, url: url)
        return try await FAUser(page)
    }
    
    public func toggleWatch(for user: FAUser) async throws -> FAUser {
        guard let watchData = user.watchData else {
            logger.error("Tried to toggle watch on user \(user.name) without watch data")
            throw Error.internalInconsistency
        }
        
        _ = try await dataSource.httpData(from: watchData.watchUrl, cookies: cookies)
        return try await self.user(for: user.name)
    }
    
    public func watchlist(for username: String, page: Int, direction: FAWatchlist.WatchDirection) async throws -> FAWatchlist {
        let url = FAURLs.watchlistUrl(for: username, page: page, direction: direction)
        let data = try await dataSource.httpData(from: url, cookies: cookies)
        let page = try await make(FAWatchlistPage.self, with: data, url: url)
        
        return FAWatchlist(page)
    }

    public func faPlusStatus() async throws -> FAPlusStatus {
        let data = try await dataSource.httpData(from: FAURLs.plusUrl, cookies: cookies)
        return try await make(FAPlusPage.self, with: data, url: FAURLs.plusUrl).status
    }
}

/// The page establishing a session reads the logged-in user from.
public enum FASessionSource: Sendable, Equatable {
    /// The home page, fetched for nothing else.
    case homePage
    /// The submissions feed from `sid` (nil: the latest), which every logged-in
    /// page names the user in too. The session keeps the page for the feed's
    /// first `submissionPreviews(from: sid)`, which then costs no request.
    case submissionsFeed(from: Int?)
}

extension OnlineFASession {
    /// Initialize a FASession from the given session cookies.
    /// - Parameter cookies: The auth cookies for furaffinity.net after the user
    /// is logged in. The caller is responsible for stripping any transport-layer
    /// cookies (e.g. `cf_clearance`) and depositing them in
    /// `HTTPCookieStorage.shared` itself.
    /// - Parameter dataSource: required rather than defaulted: Android has no default
    /// to fall back on, since its requests must replay a Cloudflare clearance only the
    /// WebView can obtain. Apple callers pass `URLSession.sharedForFARequests`.
    /// - Parameter source: the page to learn the logged-in user from.
    public convenience init?(
        cookies: [HTTPCookie],
        dataSource: HTTPDataSource,
        source: FASessionSource = .homePage
    ) async throws {
        guard cookies.map(\.name).contains("a") else {
            return nil
        }

        var user: FALoggedInUser?
        var feed: (sid: Int?, page: FASubmissionsPage)?
        if case let .submissionsFeed(sid) = source {
            // A feed FA changed under the parser must not cost the session: the home
            // page decides, as it did before. Network and challenge errors would only
            // fail again there.
            do {
                let page = try await Self.submissionsPage(from: sid, cookies: cookies, dataSource: dataSource)
                if let pageUser = page.loggedInUser {
                    user = pageUser
                    feed = (sid, page)
                } else {
                    // Logged out, or a system message: both still parse, as an empty feed.
                    logger.error("The submissions feed names no user; trying the home page")
                }
            } catch let error as Error {
                guard case .parsingError = error else { throw error }
                logger.error("Establishing the session from the feed failed: \(error); trying the home page")
            }
        }
        if user == nil {
            let data = try await dataSource.httpData(from: FAURLs.homeUrl, cookies: cookies)
            let page = try await make(FAHomePage.self, with: data, url: FAURLs.homeUrl)
            user = FALoggedInUser(username: page.username, displayUsername: page.displayUsername)
        }
        guard let user else { throw Error.internalInconsistency }
        logger.info("User is logged in")

        self.init(
            username: user.username,
            displayUsername: user.displayUsername,
            cookies: cookies,
            dataSource: dataSource
        )
        if let feed {
            prefetchedFeed = (feed.sid, previews(from: feed.page.submissions, label: "submission previews"))
        }
    }
}

fileprivate func make<Page: FAPage>(_ page: Page.Type, with data: Data, url: URL) async throws -> Page {
    do {
        return try await Page(data: data, url: url)
    } catch {
        if let errorPage = try? FASystemErrorPage(data: data) {
            logger.error("Got FA system error: \(errorPage.message)")
            throw OnlineFASession.Error.FASystemMessageResponse(errorPage.message)
        }
        
        if let messagePage = try? FASystemMessagePage(data: data) {
            logger.error("Got FA system message: \(messagePage.message)")
            throw OnlineFASession.Error.FASystemMessageResponse(messagePage.message)
        }
        
        throw OnlineFASession.Error.parsingError(sourceUrl: url, underlyingError: error)
    }
}
