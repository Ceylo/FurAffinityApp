//
//  FASession.swift
//
//
//  Created by Ceylo on 24/10/2021.
//

import Foundation
import FAPages

public struct FANotificationPreviews: Equatable, Sendable {
    public let submissionComments: [FANotificationPreview]
    public let journalComments: [FANotificationPreview]
    public let shouts: [FANotificationPreview]
    public let journals: [FANotificationPreview]
    public let announcements: FAAnnouncementsSummary
    
    public init(
        submissionComments: [FANotificationPreview],
        journalComments: [FANotificationPreview],
        shouts: [FANotificationPreview],
        journals: [FANotificationPreview],
        announcements: FAAnnouncementsSummary = .init()
    ) {
        self.submissionComments = submissionComments
        self.journalComments = journalComments
        self.shouts = shouts
        self.journals = journals
        self.announcements = announcements
    }
    
    public init() {
        self.init(submissionComments: [], journalComments: [], shouts: [], journals: [])
    }
}

/// Result of a `/search/` query: the previews plus metadata read off the search
/// page (which ratings the account may search, and whether the site fell back to
/// recent uploads because no query was provided).
public struct FASearchResults: Sendable {
    public let previews: [FASubmissionPreview]
    public let allowedRatings: Set<Rating>
    public let displayingRecentUploads: Bool

    public init(
        previews: [FASubmissionPreview],
        allowedRatings: Set<Rating>,
        displayingRecentUploads: Bool
    ) {
        self.previews = previews
        self.allowedRatings = allowedRatings
        self.displayingRecentUploads = displayingRecentUploads
    }
}

public enum NotesBox: String, CaseIterable, Sendable {
    case inbox
    case sent
    case archive
    case trash
    
    public var url: URL {
        switch self {
        case .inbox:
            FAURLs.notesInboxUrl
        case .sent:
            FAURLs.notesSentUrl
        case .archive:
            FAURLs.notesArchiveUrl
        case .trash:
            FAURLs.notesTrashUrl
        }
    }
}

public typealias FAPlusStatus = FAPlusPage.Status

@MainActor
public protocol FASession: AnyObject, Equatable {
    var username: String { get }
    var displayUsername: String { get }
    
    // MARK: - Submissions feed
    
    /// - Parameter sid: The first submission ID (in date order) that should be returned.
    /// If `nil`, the latest submission previews are provided.
    func submissionPreviews(from sid: Int?) async throws -> [FASubmissionPreview]
    func nukeSubmissions() async throws

    // MARK: - Search
    func search(_ query: FASearchQuery) async throws -> FASearchResults
    
    // MARK: - User gallery
    func galleryLike(for url: URL) async throws -> FAUserGalleryLike
    
    // MARK: - Submissions
    func submission(for url: URL) async throws -> FASubmission
    func toggleFavorite(for submission: FASubmission) async throws -> FASubmission
    func postComment<C: Commentable>(on commentable: C, replytoCid: Int?, contents: String) async throws -> C

    /// Downloads the raw bytes of a file (e.g. a text submission's document).
    func file(at url: URL) async throws -> Data
    
    // MARK: - Journals
    func journals(for url: URL) async throws -> FAUserJournals
    func journal(for url: URL) async throws -> FAJournal
    
    // MARK: - Notes
    func notePreviews(from box: NotesBox) async throws -> [FANotePreview]
    func note(for url: URL) async throws -> FANote
    func sendNote(toUsername: String, subject: String, message: String) async throws -> Void
    func sendNote(apiKey: String, toUsername: String, subject: String, message: String) async throws -> Void
    func moveNotes(_ notes: [FANotePreview], to box: NotesBox) async throws -> [FANotePreview]
    func markNotesAsUnread(_ notes: [FANotePreview]) async throws -> [FANotePreview]
    
    // MARK: - Notifications
    func notificationPreviews() async throws -> FANotificationPreviews
    func deleteSubmissionPreviews(_ previews: [FASubmissionPreview]) async throws
    func deleteSubmissionCommentNotifications(_ notifications: [FANotificationPreview]) async throws -> FANotificationPreviews
    func deleteJournalCommentNotifications(_ notifications: [FANotificationPreview]) async throws -> FANotificationPreviews
    func deleteShoutNotifications(_ notifications: [FANotificationPreview]) async throws -> FANotificationPreviews
    func deleteJournalNotifications(_ notifications: [FANotificationPreview]) async throws -> FANotificationPreviews
    func nukeAllSubmissionCommentNotifications() async throws -> FANotificationPreviews
    func nukeAllJournalCommentNotifications() async throws -> FANotificationPreviews
    func nukeAllShoutNotifications() async throws -> FANotificationPreviews
    func nukeAllJournalNotifications() async throws -> FANotificationPreviews
    
    // MARK: - Announcements
    func announcements() async throws -> FAAnnouncements
    func markAllAnnouncementsRead(_ current: FAAnnouncements) async throws -> FAAnnouncements
    
    // MARK: - Users
    func user(for url: URL) async throws -> FAUser
    func toggleWatch(for user: FAUser) async throws -> FAUser
    func watchlist(for username: String, page: Int, direction: FAWatchlist.WatchDirection) async throws -> FAWatchlist

    // MARK: - FA+
    func faPlusStatus() async throws -> FAPlusStatus
}

extension FASession {
    public func galleryLike(for user: String) async throws -> FAUserGalleryLike {
        try await galleryLike(for: FAURLs.galleryUrl(for: user))
    }
    
    public func submission(for preview: FASubmissionPreview) async throws -> FASubmission {
        try await submission(for: preview.url)
    }
    
    public func journal(for preview: FANotificationPreview) async throws -> FAJournal {
        try await journal(for: preview.url)
    }
    
    public func note(for preview: FANotePreview) async throws -> FANote {
        try await note(for: preview.noteUrl)
    }
    
    public func user(for username: String) async throws -> FAUser {
        let userpageUrl = try FAURLs.userpageUrl(for: username)
        return try await user(for: userpageUrl)
    }
    
    public func watchlist(for url: URL) async throws -> FAWatchlist {
        let parsed = try FAURLs.parseWatchlistUrl(url).unwrap()
        return try await watchlist(for: parsed.username, page: parsed.page, direction: parsed.watchDirection)
    }
}
