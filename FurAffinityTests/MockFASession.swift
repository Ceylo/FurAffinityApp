//
//  MockFASession.swift
//  FurAffinityTests
//

import Foundation
import FAKit

@testable import Fur_Affinity

@MainActor
final class MockFASession: FASession {
    let username: String
    let displayUsername: String

    var mockSubmissionPreviews: [FASubmissionPreview]
    var mockNotePreviews: [FANotePreview]
    var mockNotificationPreviews: FANotificationPreviews
    var shouldDeleteFail: Bool
    var mockFAPlusStatus: FAPlusStatus?
    private(set) var faPlusStatusRequests = 0
    /// Every `deleteSubmissionPreviews` batch received, in order.
    private(set) var deletedSubmissionPreviewBatches: [[FASubmissionPreview]] = []
    /// Every notification deletion received, in order.
    private(set) var deletedNotificationBatches: [DeletedNotifications] = []

    struct DeletedNotifications: Equatable {
        let kind: NotificationKind
        let previews: [FANotificationPreview]
    }

    nonisolated static func == (lhs: MockFASession, rhs: MockFASession) -> Bool {
        lhs === rhs
    }

    init(
        username: String = "testuser",
        mockSubmissionPreviews: [FASubmissionPreview] = [],
        mockNotePreviews: [FANotePreview] = [],
        mockNotificationPreviews: FANotificationPreviews = FANotificationPreviews(),
        shouldDeleteFail: Bool = false
    ) {
        self.username = username
        self.displayUsername = username
        self.mockSubmissionPreviews = mockSubmissionPreviews
        self.mockNotePreviews = mockNotePreviews
        self.mockNotificationPreviews = mockNotificationPreviews
        self.shouldDeleteFail = shouldDeleteFail
    }

    // MARK: - Submissions feed

    /// Every feed request received, in order.
    private(set) var submissionPreviewsRequests: [(sid: Int?, order: FASubmissionsFeedOrder)] = []
    /// How many previews an oldest-first page holds, like FA's 72.
    var oldestFirstPageSize = 72

    /// Newest first returns all of `mockSubmissionPreviews`, descending; oldest
    /// first pages through it like FA: ascending, from `sid` inclusive.
    func submissionPreviews(from sid: Int?, order: FASubmissionsFeedOrder) async throws -> [FASubmissionPreview] {
        submissionPreviewsRequests.append((sid, order))
        switch order {
        case .newestFirst:
            return mockSubmissionPreviews.sorted(by: >)
        case .oldestFirst:
            return Array(
                mockSubmissionPreviews.sorted()
                    .filter { sid == nil || $0.sid >= sid! }
                    .prefix(oldestFirstPageSize)
            )
        }
    }

    func nukeSubmissions() async throws {}

    func search(_ query: FASearchQuery) async throws -> FASearchResults {
        FASearchResults(
            previews: mockSubmissionPreviews,
            allowedRatings: Set(Rating.allCases),
            displayingRecentUploads: false
        )
    }

    // MARK: - User gallery

    func galleryLike(for url: URL) async throws -> FAUserGalleryLike {
        throw ModelError.disconnected
    }

    // MARK: - Submissions

    func submission(for url: URL) async throws -> FASubmission {
        throw ModelError.disconnected
    }

    func toggleFavorite(for submission: FASubmission) async throws -> FASubmission {
        throw ModelError.disconnected
    }

    func file(at url: URL) async throws -> Data {
        throw ModelError.disconnected
    }

    func postComment<C: Commentable>(on commentable: C, replytoCid: Int?, contents: String) async throws -> C {
        throw ModelError.disconnected
    }

    // MARK: - Journals

    func journals(for url: URL) async throws -> FAUserJournals {
        throw ModelError.disconnected
    }

    func journal(for url: URL) async throws -> FAJournal {
        throw ModelError.disconnected
    }

    // MARK: - Notes

    func notePreviews(from box: NotesBox) async throws -> [FANotePreview] {
        mockNotePreviews
    }

    func note(for url: URL) async throws -> FANote {
        throw ModelError.disconnected
    }

    func sendNote(toUsername: String, subject: String, message: String) async throws {}

    func sendNote(apiKey: String, toUsername: String, subject: String, message: String) async throws {}

    func moveNotes(_ notes: [FANotePreview], to box: NotesBox) async throws -> [FANotePreview] {
        notes
    }

    func markNotesAsUnread(_ notes: [FANotePreview]) async throws -> [FANotePreview] {
        notes
    }

    // MARK: - Notifications

    func notificationPreviews() async throws -> FANotificationPreviews {
        mockNotificationPreviews
    }

    func deleteSubmissionPreviews(_ previews: [FASubmissionPreview]) async throws {
        deletedSubmissionPreviewBatches.append(previews)
        if shouldDeleteFail {
            throw ModelError.disconnected
        }
    }

    func deleteSubmissionCommentNotifications(_ notifications: [FANotificationPreview]) async throws -> FANotificationPreviews {
        try deleteNotifications(notifications, of: .submissionComment)
    }

    func deleteJournalCommentNotifications(_ notifications: [FANotificationPreview]) async throws -> FANotificationPreviews {
        try deleteNotifications(notifications, of: .journalComment)
    }

    func deleteShoutNotifications(_ notifications: [FANotificationPreview]) async throws -> FANotificationPreviews {
        try deleteNotifications(notifications, of: .shout)
    }

    func deleteJournalNotifications(_ notifications: [FANotificationPreview]) async throws -> FANotificationPreviews {
        try deleteNotifications(notifications, of: .journal)
    }

    private func deleteNotifications(_ notifications: [FANotificationPreview], of kind: NotificationKind) throws -> FANotificationPreviews {
        deletedNotificationBatches.append(.init(kind: kind, previews: notifications))
        if shouldDeleteFail {
            throw ModelError.disconnected
        }
        mockNotificationPreviews = mockNotificationPreviews.removing(notifications, of: kind)
        return mockNotificationPreviews
    }

    func nukeAllSubmissionCommentNotifications() async throws -> FANotificationPreviews {
        mockNotificationPreviews
    }

    func nukeAllJournalCommentNotifications() async throws -> FANotificationPreviews {
        mockNotificationPreviews
    }

    func nukeAllShoutNotifications() async throws -> FANotificationPreviews {
        mockNotificationPreviews
    }

    func nukeAllJournalNotifications() async throws -> FANotificationPreviews {
        mockNotificationPreviews
    }

    // MARK: - Users

    func user(for url: URL) async throws -> FAUser {
        throw ModelError.disconnected
    }

    func toggleWatch(for user: FAUser) async throws -> FAUser {
        throw ModelError.disconnected
    }

    func watchlist(for username: String, page: Int, direction: FAWatchlist.WatchDirection) async throws -> FAWatchlist {
        throw ModelError.disconnected
    }

    func faPlusStatus() async throws -> FAPlusStatus {
        faPlusStatusRequests += 1
        guard let mockFAPlusStatus else { throw ModelError.disconnected }
        return mockFAPlusStatus
    }
}
