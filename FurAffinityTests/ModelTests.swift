//
//  ModelTests.swift
//  FurAffinityTests
//

import Defaults
import FAKit
import Foundation
import Testing

@testable import Fur_Affinity

@MainActor
struct ModelTests {
    // MARK: - Helpers

    func makeSubmission(
        id: Int = 1,
        author: String = "author",
        display: String? = nil,
        title: String = "Submission Title",
        blockReasons: [FABlockReason] = []
    ) -> FASubmissionPreview {
        .init(
            sid: id,
            url: URL(string: "https://www.furaffinity.net/view/\(1000 + id)/")!,
            thumbnailUrl: URL(string: "https://t.furaffinity.net/\(1000 + id)@200-1637084699.jpg")!,
            thumbnailWidthOnHeightRatio: 1.0,
            title: title,
            author: author,
            displayAuthor: display ?? author.capitalized,
            rating: .general,
            blockReasons: blockReasons
        )
    }

    func makeNote(
        id: Int = 1,
        author: String = "author",
        display: String? = nil,
        title: String = "Note Title",
        unread: Bool = true
    ) -> FANotePreview {
        .init(
            id: id,
            author: author,
            displayAuthor: display ?? author.capitalized,
            title: title,
            datetime: "now",
            naturalDatetime: "now",
            unread: unread,
            noteUrl: URL(string: "https://www.furaffinity.net/msg/pms/1/\(id)/#message")!
        )
    }

    // MARK: - Tests

    @Test func fetchSubmissionPreviews_populatesSubmissionPreviews() async throws {
        let mock = MockFASession(
            mockSubmissionPreviews: [makeSubmission(id: 1), makeSubmission(id: 2)]
        )
        let model = Model(feedOrder: .newestFirst)
        try await model.setSession(mock)
        // processNewSession() already called fetchSubmissionPreviews(); reset by
        // replacing previews state via another fetch to confirm idempotency,
        // but the main assertion is that the count is correct after setSession.
        #expect(model.submissionPreviews?.count == 2)
    }

    @Test func unreadInboxNoteCount_countsOnlyUnreadNotes() async throws {
        let mock = MockFASession(
            mockNotePreviews: [
                makeNote(id: 1, unread: true),
                makeNote(id: 2, unread: false),
                makeNote(id: 3, unread: true)
            ]
        )
        let model = Model(feedOrder: .newestFirst)
        try await model.setSession(mock)
        // processNewSession() already called fetchNotePreviews(from: .inbox)
        #expect(model.unreadInboxNoteCount == 2)
    }

    @Test func processNewSession_clearsNoteBadgeOnLogout() async throws {
        let mock = MockFASession(
            mockNotePreviews: [makeNote(id: 1, unread: true), makeNote(id: 2, unread: true)]
        )
        let model = Model(feedOrder: .newestFirst)
        try await model.setSession(mock)
        #expect(model.displayedUnreadNoteCount == 2)

        // Logout resets the Notes badge to 0 (item 1 regression guard).
        try await model.setSession(nil)
        #expect(model.displayedUnreadNoteCount == 0)
    }

    @Test func markNoteAsReadLocally_updatesNoteBadge() async throws {
        let mock = MockFASession(
            mockNotePreviews: [makeNote(id: 1, unread: true), makeNote(id: 2, unread: true)]
        )
        let model = Model(feedOrder: .newestFirst)
        try await model.setSession(mock)
        #expect(model.displayedUnreadNoteCount == 2)

        // Reading a note must refresh the badge immediately (item 2 regression guard).
        let read = FANote(
            url: URL(string: "https://www.furaffinity.net/msg/pms/1/1/#message")!,
            author: "author",
            displayAuthor: "Author",
            title: "Note Title",
            datetime: "now",
            naturalDatetime: "now",
            message: AttributedString(),
            messageWithoutWarning: AttributedString(),
            answerKey: "",
            answerPlaceholderMessage: ""
        )
        model.markNoteAsReadLocally(read)
        #expect(model.displayedUnreadNoteCount == 1)
    }

    @Test func shouldAutoRefresh_returnsFalseWhenRecentlyRefreshed() {
        #expect(Model.shouldAutoRefresh(with: Date()) == false)
        #expect(Model.shouldAutoRefresh(with: nil) == true)
        #expect(Model.shouldAutoRefresh(with: Date.distantPast) == true)
    }

    @Test func deleteSubmissionPreviews_rollsBackOnFailure() async throws {
        let mock = MockFASession(
            mockSubmissionPreviews: [makeSubmission(id: 1), makeSubmission(id: 2)]
        )
        let model = Model(feedOrder: .newestFirst)
        try await model.setSession(mock)
        #expect(model.submissionPreviews?.count == 2)

        // Make the next deletion fail, then trigger the deletion
        mock.shouldDeleteFail = true
        let previews = Array(model.submissionPreviews!)
        model.deleteSubmissionPreviews(previews)

        // Immediately after the optimistic removal, count should be 0
        #expect(model.submissionPreviews?.count == 0)

        // Wait for the background Task to complete and roll back
        try await Task.sleep(nanoseconds: 100_000_000)
        #expect(model.submissionPreviews?.count == 2)
    }

    private func makeModelWithSubmissions(_ ids: [Int]) async throws -> (Model, MockFASession) {
        let mock = MockFASession(mockSubmissionPreviews: ids.map { makeSubmission(id: $0) })
        let model = Model(feedOrder: .newestFirst)
        try await model.setSession(mock)
        return (model, mock)
    }

    @Test func stageSubmissionPreviewsDeletion_removesRowsWithoutSessionCall() async throws {
        let (model, mock) = try await makeModelWithSubmissions([3, 2, 1])
        let staged = model.submissionPreviews![1]

        model.stageSubmissionPreviewsDeletion([staged])

        #expect(model.submissionPreviews?.map(\.sid) == [3, 1])
        #expect(model.submissionDeletion.staged == [staged])
        try await Task.sleep(nanoseconds: 100_000_000)
        #expect(mock.deletedSubmissionPreviewBatches.isEmpty)
    }

    @Test func fetchSubmissionPreviews_doesNotBringBackStagedRows() async throws {
        let (model, _) = try await makeModelWithSubmissions([3, 2, 1])
        // The newest row: once it's gone, a fetch would otherwise see it as new.
        let staged = model.submissionPreviews![0]
        model.stageSubmissionPreviewsDeletion([staged])

        _ = try await model.fetchSubmissionPreviews()
        _ = try await model.fetchSubmissionPreviews()

        #expect(model.submissionPreviews?.map(\.sid) == [2, 1])
        #expect(model.submissionDeletion.staged == [staged])
    }

    @Test func fetchSubmissionPreviews_refreshesExistingRows() async throws {
        let (model, mock) = try await makeModelWithSubmissions([3, 2, 1])
        mock.mockSubmissionPreviews = [
            makeSubmission(id: 3),
            makeSubmission(id: 2, blockReasons: [.tags(["x"])]),
            makeSubmission(id: 1),
        ]

        _ = try await model.fetchSubmissionPreviews()

        #expect(model.submissionPreviews?.map(\.sid) == [3, 2, 1])
        #expect(model.submissionPreviews?[1].blockReasons == [.tags(["x"])])
    }

    @Test func fetchSubmissionPreviews_hidesStagedRowWhoseRefetchChanged() async throws {
        let (model, mock) = try await makeModelWithSubmissions([3, 2, 1])
        model.stageSubmissionPreviewsDeletion([model.submissionPreviews![0]])
        mock.mockSubmissionPreviews[0] = makeSubmission(id: 3, blockReasons: [.user])

        _ = try await model.fetchSubmissionPreviews()
        #expect(model.submissionPreviews?.map(\.sid) == [2, 1])

        model.submissionDeletion.undo()
        #expect(model.submissionPreviews?.map(\.sid) == [3, 2, 1])
    }

    @Test func undoSubmissionDeletion_restoresOrder() async throws {
        let (model, mock) = try await makeModelWithSubmissions([4, 3, 2, 1])
        model.stageSubmissionPreviewsDeletion([model.submissionPreviews![1], model.submissionPreviews![3]])
        #expect(model.submissionPreviews?.map(\.sid) == [4, 2])

        model.submissionDeletion.undo()

        #expect(model.submissionPreviews?.map(\.sid) == [4, 3, 2, 1])
        #expect(model.submissionDeletion.staged.isEmpty)
        #expect(model.submissionDeletion.commit() == nil)
        #expect(mock.deletedSubmissionPreviewBatches.isEmpty)
    }

    @Test func commitSubmissionDeletion_callsSession() async throws {
        let (model, mock) = try await makeModelWithSubmissions([3, 2, 1])
        let staged = model.submissionPreviews![1]
        model.stageSubmissionPreviewsDeletion([staged])

        await model.submissionDeletion.commit()?.value

        #expect(mock.deletedSubmissionPreviewBatches == [[staged]])
        #expect(model.submissionDeletion.staged.isEmpty)
        #expect(model.submissionPreviews?.map(\.sid) == [3, 1])
    }

    @Test func commitSubmissionDeletion_rollsBackOnFailure() async throws {
        let (model, mock) = try await makeModelWithSubmissions([3, 2, 1])
        mock.shouldDeleteFail = true
        model.stageSubmissionPreviewsDeletion([model.submissionPreviews![1]])

        await model.submissionDeletion.commit()?.value

        #expect(mock.deletedSubmissionPreviewBatches.count == 1)
        #expect(model.submissionPreviews?.map(\.sid) == [3, 2, 1])
    }

    @Test func stageSubmissionPreviewsDeletion_commitsAfterUndoDelay() async throws {
        let (model, mock) = try await makeModelWithSubmissions([3, 2, 1])
        model.submissionDeletion.undoDelay = .seconds(1)
        let undone = model.submissionPreviews![0]
        let staged = model.submissionPreviews![1]

        // An undone batch's countdown must not commit the next one early. Nothing
        // suspends before the await, so its timer runs with `staged` already staged.
        model.stageSubmissionPreviewsDeletion([undone])
        let undoneTimer = model.submissionDeletion.commitTimer
        model.submissionDeletion.undo()
        model.stageSubmissionPreviewsDeletion([staged])
        await undoneTimer?.value
        #expect(mock.deletedSubmissionPreviewBatches.isEmpty)

        await model.submissionDeletion.commitTimer?.value
        #expect(mock.deletedSubmissionPreviewBatches == [[staged]])
        #expect(model.submissionDeletion.staged.isEmpty)
    }

    @Test func stageSubmissionPreviewsDeletion_commitsPreviousBatch() async throws {
        let (model, mock) = try await makeModelWithSubmissions([3, 2, 1])
        let first = model.submissionPreviews![0]
        let second = model.submissionPreviews![2]

        model.stageSubmissionPreviewsDeletion([first])
        model.stageSubmissionPreviewsDeletion([second])
        try await Task.sleep(nanoseconds: 100_000_000)

        #expect(mock.deletedSubmissionPreviewBatches == [[first]])
        #expect(model.submissionDeletion.staged == [second])
        #expect(model.submissionPreviews?.map(\.sid) == [2])
    }

    private func makeNotification(id: Int) -> FANotificationPreview {
        .init(
            id: id,
            author: "author",
            displayAuthor: "Author",
            title: "Title \(id)",
            datetime: "on Apr 30, 2023 09:50 PM",
            naturalDatetime: "a few seconds ago",
            url: URL(string: "https://www.furaffinity.net/view/\(1000 + id)/#cid:\(id)")!
        )
    }

    private func makeModelWithNotifications() async throws -> (Model, MockFASession) {
        let mock = MockFASession(mockNotificationPreviews: .init(
            submissionComments: [makeNotification(id: 1)],
            journalComments: [makeNotification(id: 2)],
            shouts: [4, 5, 6, 7].map(makeNotification),
            journals: [makeNotification(id: 3)]
        ))
        let model = Model(feedOrder: .newestFirst)
        try await model.setSession(mock)
        return (model, mock)
    }

    @Test func commitNotificationsDeletion_callsMatchingSessionMethod() async throws {
        let (model, mock) = try await makeModelWithNotifications()
        let notifications = try #require(model.notificationPreviews)

        for kind in NotificationKind.allCases {
            model.stageNotificationsDeletion([notifications[kind][0]], of: kind)
            await model.notificationDeletion.commit()?.value
        }

        #expect(mock.deletedNotificationBatches == NotificationKind.allCases.map {
            .init(kind: $0, previews: [notifications[$0][0]])
        })
        #expect(model.notificationPreviews?.shouts.map(\.id) == [5, 6, 7])
        #expect(model.notificationPreviews?.submissionComments.isEmpty == true)
    }

    @Test func undoNotificationsDeletion_restoresOrderInSection() async throws {
        let (model, mock) = try await makeModelWithNotifications()
        let shouts = try #require(model.notificationPreviews?.shouts)

        model.stageNotificationsDeletion([shouts[1], shouts[3]], of: .shout)
        #expect(model.notificationPreviews?.shouts.map(\.id) == [4, 6])
        model.notificationDeletion.undo()

        #expect(model.notificationPreviews?.shouts.map(\.id) == [4, 5, 6, 7])
        #expect(model.notificationPreviews?.journals.map(\.id) == [3])
        #expect(mock.deletedNotificationBatches.isEmpty)
    }

    @Test func fetchNotificationPreviews_doesNotBringBackStagedRows() async throws {
        let (model, mock) = try await makeModelWithNotifications()
        let shout = try #require(model.notificationPreviews?.shouts.first)

        model.stageNotificationsDeletion([shout], of: .shout)
        // FA renews `naturalDatetime` on every fetch.
        mock.mockNotificationPreviews = mock.mockNotificationPreviews.mapSections { _, section in
            section.map {
                FANotificationPreview(id: $0.id, author: $0.author, displayAuthor: $0.displayAuthor,
                                      title: $0.title, datetime: $0.datetime,
                                      naturalDatetime: "a minute ago", url: $0.url)
            }
        }
        try await model.fetchNotificationPreviews()

        #expect(model.notificationPreviews?.shouts.map(\.id) == [5, 6, 7])
        #expect(mock.deletedNotificationBatches.isEmpty)
    }

    private func makeAnnouncement(id: Int, unread: Bool) -> FAAnnouncement {
        .init(id: id, title: "Announcement \(id)", author: "fender", displayAuthor: "Fender",
              datetime: "now", naturalDatetime: "now",
              unread: unread,
              url: URL(string: "https://www.furaffinity.net/journal/\(id)/")!)
    }

    private func makeModelWithAnnouncements(failingMarkRead: Bool = false) async throws -> (Model, MockFASession) {
        let mock = MockFASession()
        mock.mockAnnouncements = FAAnnouncements(
            announcements: [makeAnnouncement(id: 3, unread: true), makeAnnouncement(id: 2, unread: true),
                            makeAnnouncement(id: 1, unread: false)],
            markAllReadKey: "key"
        )
        mock.mockNotificationPreviews = FANotificationPreviews(
            submissionComments: [], journalComments: [], shouts: [], journals: [],
            announcements: mock.mockAnnouncements.summary
        )
        mock.shouldMarkAnnouncementsReadFail = failingMarkRead
        let model = Model()
        try await model.setSession(mock)
        return (model, mock)
    }

    @Test func unreadAnnouncements_countInNotificationBadge() async throws {
        let (model, mock) = try await makeModelWithAnnouncements()
        #expect(model.announcementsSummary?.unreadCount == 2)
        #expect(model.displayedNotificationCount == 2)
        #expect(mock.announcementsRequests == 0)
    }

    @Test func notificationsWithoutAnnouncementHeader_keepLastTitle() async throws {
        let (model, mock) = try await makeModelWithAnnouncements()
        mock.mockNotificationPreviews = FANotificationPreviews(
            submissionComments: [], journalComments: [], shouts: [], journals: [],
            announcements: .init(unreadCount: 1, latest: nil)
        )
        try await model.fetchNotificationPreviews()
        #expect(model.announcementsSummary?.unreadCount == 1)
        #expect(model.announcementsSummary?.latest?.title == "Announcement 3")
    }

    @Test func markAllAnnouncementsRead_clearsBadge() async throws {
        let (model, _) = try await makeModelWithAnnouncements()
        try await model.fetchAnnouncements()
        await model.markAllAnnouncementsRead()
        #expect(model.announcementsSummary?.unreadCount == 0)
        #expect(model.displayedNotificationCount == 0)
        #expect(model.errorStorage.error == nil)
    }

    @Test func markAllAnnouncementsRead_rollsBackOnFailure() async throws {
        let (model, _) = try await makeModelWithAnnouncements(failingMarkRead: true)
        try await model.fetchAnnouncements()
        await model.markAllAnnouncementsRead()
        #expect(model.announcementsSummary?.unreadCount == 2)
        #expect(model.displayedNotificationCount == 2)
        #expect(model.errorStorage.error != nil)
    }

    @Test func defaultsWriteFromBackgroundDoesNotCrashModelObservers() async {
        // Model.init runs two @MainActor loops over Defaults.updates (the Defaults
        // library observes the standard suite via KVO). Writing an observed key off the
        // main actor synchronously flushes CFPrefs KVO on that thread; before the fix
        // this entered the main-actor observer off-main and aborted the process via the
        // executor-isolation assertion.
        //
        // The key is written through raw UserDefaults (rather than the Defaults API) so
        // the test target doesn't need to link the Defaults package — Defaults observes
        // the same KVO either way. Name must match
        // Defaults.Keys.latestSubmissionNotificationID in UserDefaultKeys.swift.
        let keyName = "latestSubmissionNotificationID"
        let defaults = UserDefaults.standard
        let model = Model(feedOrder: .newestFirst)
        let original = defaults.object(forKey: keyName)
        defer { defaults.set(original, forKey: keyName) }

        // Off-main write with a guaranteed-changed value so KVO actually fires.
        let newValue = (original as? Int ?? 0) &+ 1
        await Task.detached {
            UserDefaults.standard.set(newValue, forKey: keyName)
        }.value

        // Keep observers alive across the write. Reaching here without aborting
        // means the event was delivered safely on the main actor.
        withExtendedLifetime(model) {}
    }

    // MARK: - FA+ invitation
}

@MainActor @Suite(.serialized)
struct ModelOldestFirstFeedTests {
    private func makeSubmission(_ id: Int) -> FASubmissionPreview {
        ModelTests().makeSubmission(id: id)
    }

    /// Passes the order to `init` rather than through Defaults, which the
    /// suites running in parallel share.
    private func makeOldestFirstModel(
        _ ids: [Int], pageSize: Int = 3
    ) async throws -> (Model, MockFASession) {
        let mock = MockFASession(mockSubmissionPreviews: ids.map(makeSubmission))
        mock.oldestFirstPageSize = pageSize
        let model = Model(feedOrder: .oldestFirst)
        try await model.setSession(mock)
        return (model, mock)
    }

    @Test func oldestFirst_firstFetchStartsAtTheOldest() async throws {
        let (model, mock) = try await makeOldestFirstModel([5, 4, 3, 2, 1])
        #expect(model.submissionPreviews?.map(\.sid) == [1, 2, 3])
        #expect(mock.submissionPreviewsRequests.last?.order == .oldestFirst)
        #expect(model.shouldCheckForNewerSubmissionsAfterRestore == false)
    }

    @Test func oldestFirst_restoresFromTheSavedPositionOrFallsBack() async throws {
        defer { Defaults[.lastViewedSubmissionID] = nil }
        let mock = MockFASession(mockSubmissionPreviews: [1, 2, 3, 4, 5].map(makeSubmission))
        mock.oldestFirstPageSize = 3
        let model = Model(feedOrder: .oldestFirst)
        Defaults[.lastViewedSubmissionID] = 2
        try await model.setSession(mock)
        #expect(model.submissionPreviews?.map(\.sid) == [2, 3, 4])

        try await model.setSession(nil)
        Defaults[.lastViewedSubmissionID] = 9
        try await model.setSession(mock)
        #expect(model.submissionPreviews?.map(\.sid) == [1, 2, 3])
    }

    @Test func oldestFirst_loadMoreAppendsWithoutDuplicates() async throws {
        let (model, mock) = try await makeOldestFirstModel([1, 2, 3, 4, 5, 6, 7])
        try await model.loadMoreSubmissionPreviews()
        #expect(mock.submissionPreviewsRequests.last?.sid == 3)
        #expect(model.submissionPreviews?.map(\.sid) == [1, 2, 3, 4, 5])
    }

    @Test func oldestFirst_loadMoreAtTheEndWaitsBeforeAskingAgain() async throws {
        let (model, mock) = try await makeOldestFirstModel([1, 2, 3])
        let now = Date()
        try await model.loadMoreSubmissionPreviews(now: now)
        let requests = mock.submissionPreviewsRequests.count

        #expect(!model.loadMoreIsDue(now: now.addingTimeInterval(60)))
        try await model.loadMoreSubmissionPreviews(now: now.addingTimeInterval(60))
        #expect(mock.submissionPreviewsRequests.count == requests)
        #expect(model.loadMoreIsDue(now: now.addingTimeInterval(16 * 60)))

        mock.mockSubmissionPreviews.append(makeSubmission(4))
        try await model.loadMoreSubmissionPreviews(now: now.addingTimeInterval(16 * 60))
        #expect(mock.submissionPreviewsRequests.count == requests + 1)
        #expect(model.submissionPreviews?.map(\.sid) == [1, 2, 3, 4])
    }

    @Test func oldestFirst_forcedLoadMoreAtTheEndAsksWithoutWaiting() async throws {
        let (model, mock) = try await makeOldestFirstModel([1, 2, 3])
        let now = Date()
        #expect(try await model.loadMoreSubmissionPreviews(now: now) == 0)
        let requests = mock.submissionPreviewsRequests.count

        #expect(try await model.loadMoreSubmissionPreviews(now: now.addingTimeInterval(60), force: true) == 0)
        #expect(mock.submissionPreviewsRequests.count == requests + 1)

        mock.mockSubmissionPreviews.append(contentsOf: [makeSubmission(4), makeSubmission(5)])
        #expect(try await model.loadMoreSubmissionPreviews(now: now.addingTimeInterval(120), force: true) == 2)
        #expect(model.submissionPreviews?.map(\.sid) == [1, 2, 3, 4, 5])
        #expect(!model.feedReachedEnd)
    }

    @Test func oldestFirst_refreshOnlyAsksForTheOlderRowsBeforeTheEnd() async throws {
        let (model, mock) = try await makeOldestFirstModel([1, 2, 3, 4, 5, 6])
        try await model.loadMoreSubmissionPreviews()
        mock.mockSubmissionPreviews.removeAll { [1, 3].contains($0.sid) }
        let requests = mock.submissionPreviewsRequests.count

        _ = try await model.fetchSubmissionPreviews()

        let refresh = mock.submissionPreviewsRequests.dropFirst(requests)
        #expect(refresh.map(\.sid) == [1])
        #expect(refresh.map(\.order) == [.newestFirst])
        #expect(model.submissionPreviews?.map(\.sid) == [1, 2, 3, 4, 5])
    }

    @Test func oldestFirst_refreshAtTheEndAppendsTheNewerRows() async throws {
        let (model, mock) = try await makeOldestFirstModel([1, 2, 3], pageSize: 4)
        try await model.loadMoreSubmissionPreviews()
        #expect(model.feedReachedEnd)
        mock.mockSubmissionPreviews += [4, 5].map(makeSubmission)
        let requests = mock.submissionPreviewsRequests.count

        let prepended = try await model.fetchSubmissionPreviews()

        #expect(prepended == 0)
        #expect(mock.submissionPreviewsRequests.dropFirst(requests).contains { $0.sid == 3 && $0.order == .oldestFirst })
        #expect(model.submissionPreviews?.map(\.sid) == [1, 2, 3, 4, 5])
        #expect(!model.feedReachedEnd)
    }

    @Test func oldestFirst_loadMoreDoesNotBringBackStagedRows() async throws {
        let (model, mock) = try await makeOldestFirstModel([1, 2, 3, 4, 5])
        let staged = model.submissionPreviews![2]
        model.stageSubmissionPreviewsDeletion([staged])

        try await model.loadMoreSubmissionPreviews()

        #expect(mock.submissionPreviewsRequests.last?.sid == 2)
        #expect(model.submissionPreviews?.map(\.sid) == [1, 2, 4])
        #expect(model.submissionDeletion.staged == [staged])
    }

    @Test func oldestFirst_undoRestoresAscendingOrder() async throws {
        let (model, _) = try await makeOldestFirstModel([1, 2, 3, 4], pageSize: 4)
        model.stageSubmissionPreviewsDeletion([model.submissionPreviews![0], model.submissionPreviews![2]])

        model.submissionDeletion.undo()

        #expect(model.submissionPreviews?.map(\.sid) == [1, 2, 3, 4])
    }

    @Test func setFeedOrder_refetchesFromTheStart() async throws {
        defer {
            Defaults.reset(.submissionsFeedOrder)
            Defaults[.lastViewedSubmissionID] = nil
        }
        let (model, mock) = try await makeOldestFirstModel([1, 2, 3, 4, 5])
        try await model.loadMoreSubmissionPreviews()
        Defaults[.lastViewedSubmissionID] = 2

        // Only towards the default, which the parallel suites expect to read.
        try await model.setFeedOrder(.newestFirst)

        #expect(model.feedOrder == .newestFirst)
        #expect(Defaults[.submissionsFeedOrder] == .newestFirst)
        #expect(Defaults[.lastViewedSubmissionID] == nil)
        #expect(mock.submissionPreviewsRequests.last?.sid == nil)
        #expect(mock.submissionPreviewsRequests.last?.order == .newestFirst)
        #expect(model.submissionPreviews?.map(\.sid) == [5, 4, 3, 2, 1])
    }

    @Test func oldestFirst_refreshPrependsTheOlderRows() async throws {
        defer { Defaults[.lastViewedSubmissionID] = nil }
        let mock = MockFASession(mockSubmissionPreviews: (1...9).map(makeSubmission))
        mock.oldestFirstPageSize = 3
        let model = Model(feedOrder: .oldestFirst)
        Defaults[.lastViewedSubmissionID] = 5
        try await model.setSession(mock)
        #expect(model.submissionPreviews?.map(\.sid) == [5, 6, 7])
        #expect(mock.submissionPreviewsRequests.count == 1)

        let prepended = try await model.fetchSubmissionPreviews()

        #expect(prepended == 4)
        #expect(model.submissionPreviews?.map(\.sid) == [1, 2, 3, 4, 5, 6, 7])
        #expect(mock.submissionPreviewsRequests.dropFirst().map(\.sid) == [5])
        #expect(mock.submissionPreviewsRequests.dropFirst().map(\.order) == [.newestFirst])
    }

    @Test func oldestFirst_refreshKeepsThePageWhenTheOlderRowsFail() async throws {
        defer { Defaults[.lastViewedSubmissionID] = nil }
        let mock = MockFASession(mockSubmissionPreviews: (1...9).map(makeSubmission))
        mock.oldestFirstPageSize = 3
        let model = Model(feedOrder: .oldestFirst)
        Defaults[.lastViewedSubmissionID] = 5
        try await model.setSession(mock)
        mock.failingFeedOrder = .newestFirst

        let prepended = try await model.fetchSubmissionPreviews()

        #expect(prepended == nil)
        #expect(model.submissionPreviews?.map(\.sid) == [5, 6, 7])
    }

    @Test func oldestFirst_reachedEndPastStagedTailRows() async throws {
        let (model, _) = try await makeOldestFirstModel([1, 2, 3], pageSize: 4)
        try await model.loadMoreSubmissionPreviews()
        model.stageSubmissionPreviewsDeletion([model.submissionPreviews!.last!])
        #expect(!model.feedReachedEnd)

        try await model.loadMoreSubmissionPreviews()

        #expect(model.submissionPreviews?.map(\.sid) == [1, 2])
        #expect(model.feedReachedEnd)
    }

    @Test func oldestFirst_refreshOnTheOldestPagePrependsNothing() async throws {
        let (model, _) = try await makeOldestFirstModel([1, 2, 3, 4, 5])
        let prepended = try await model.fetchSubmissionPreviews()
        #expect(prepended == 0)
        #expect(model.submissionPreviews?.map(\.sid) == [1, 2, 3])
    }

    @Test func oldestFirst_reachedEndOutlivesARefreshUntilTheLastRowChanges() async throws {
        let (model, mock) = try await makeOldestFirstModel([1, 2, 3], pageSize: 4)
        #expect(!model.feedReachedEnd)
        try await model.loadMoreSubmissionPreviews()
        #expect(model.feedReachedEnd)

        _ = try await model.fetchSubmissionPreviews()
        #expect(model.feedReachedEnd)

        mock.mockSubmissionPreviews.append(makeSubmission(4))
        _ = try await model.fetchSubmissionPreviews()
        #expect(model.submissionPreviews?.map(\.sid) == [1, 2, 3, 4])
        #expect(!model.feedReachedEnd)
    }
}

@MainActor @Suite(.serialized)
struct ModelFAPlusTests {
    @Test func checkFAPlus_invitesThenStaysQuietAfterDismissal() async throws {
        let keys: [Defaults.Keys] = [.faPlusFirstLaunch, .faPlusLastCheck, .faPlusLastStatus,
                                     .faPlusInvitationLastDismissal, .faPlusLearnMoreTapped]
        defer { Defaults.reset(keys) }
        let day: TimeInterval = 24 * 3600
        let now = Date()
        Defaults.reset(keys)
        Defaults[.faPlusFirstLaunch] = now.addingTimeInterval(-8 * day)

        let mock = MockFASession()
        mock.mockFAPlusStatus = .inactive
        let model = Model(feedOrder: .newestFirst)
        try await model.setSession(mock)
        #expect(model.faPlusOverlay == .invitation)
        #expect(model.faPlusLastStatus == .inactive)

        model.dismissFAPlusOverlay(now: now.addingTimeInterval(10 * day))
        #expect(model.faPlusOverlay == nil)

        let relaunched = Model(feedOrder: .newestFirst)
        try await relaunched.setSession(mock)
        await relaunched.checkFAPlus(now: now.addingTimeInterval(31 * day))
        #expect(relaunched.faPlusOverlay == nil)
        await relaunched.checkFAPlus(now: now.addingTimeInterval(41 * day))
        #expect(relaunched.faPlusOverlay == .invitation)
    }

    @Test func learnAboutFAPlus_rechecksOnTheNextForeground() async throws {
        let keys: [Defaults.Keys] = [.faPlusFirstLaunch, .faPlusLastCheck, .faPlusLastStatus,
                                     .faPlusInvitationLastDismissal, .faPlusLearnMoreTapped]
        defer { Defaults.reset(keys) }
        Defaults.reset(keys)
        Defaults[.faPlusFirstLaunch] = Date().addingTimeInterval(-8 * 24 * 3600)

        let mock = MockFASession()
        mock.mockFAPlusStatus = .inactive
        let model = Model(feedOrder: .newestFirst)
        try await model.setSession(mock)
        #expect(model.faPlusOverlay == .invitation)

        model.learnAboutFAPlus()
        mock.mockFAPlusStatus = .active
        await model.checkFAPlus()
        #expect(model.faPlusOverlay == .thanks)
    }

    @Test func refreshFAPlusStatus_fetchesOnceADayUnlessForced() async throws {
        let keys: [Defaults.Keys] = [.faPlusFirstLaunch, .faPlusLastCheck, .faPlusLastStatus,
                                     .faPlusLastStatusDate, .faPlusInvitationLastDismissal,
                                     .faPlusLearnMoreTapped]
        defer { Defaults.reset(keys) }
        Defaults.reset(keys)

        let mock = MockFASession()
        let model = Model(feedOrder: .newestFirst)
        try await model.setSession(mock)
        await model.refreshFAPlusStatus()
        #expect(model.faPlusStatusFetch == .failed)
        #expect(model.faPlusLastStatus == nil)

        mock.mockFAPlusStatus = .active
        await model.refreshFAPlusStatus()
        #expect(model.faPlusStatusFetch == .idle)
        #expect(model.faPlusLastStatus == .active)
        let requests = mock.faPlusStatusRequests

        await model.refreshFAPlusStatus()
        #expect(mock.faPlusStatusRequests == requests)

        mock.mockFAPlusStatus = .inactive
        await model.refreshFAPlusStatus(force: true)
        #expect(model.faPlusLastStatus == .inactive)

        Defaults[.faPlusLastStatusDate] = Date().addingTimeInterval(-25 * 3600)
        await model.refreshFAPlusStatus()
        #expect(mock.faPlusStatusRequests == requests + 2)
    }
}
