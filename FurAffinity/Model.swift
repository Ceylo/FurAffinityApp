//
//  Model.swift
//  FurAffinity
//
//  Created by Ceylo on 21/11/2021.
//

import SwiftUI
import FAKit
import Defaults
import OrderedCollections

enum ModelError: LocalizedError {
    case disconnected
    
    var errorDescription: String? {
        switch self {
        case .disconnected:
            return "User is logged out."
        }
    }
}

@MainActor
@Observable
class Model: NotificationsNuker, NotificationsDeleter {
    static private let autorefreshDelay: TimeInterval = 15 * 60
    
    private(set) var session: (any FASession)?
    
    /// `nil` until a fetch actually happened.
    /// After a fetch it contains all found submissions, or an empty array if none was found.
    private(set) var submissionPreviews: OrderedSet<FASubmissionPreview>?
    @ObservationIgnored private(set) var submissionDeletion: StagedDeletion<FASubmissionPreview>!
    private(set) var lastSubmissionPreviewsFetchDate: Date?
    private(set) var feedOrder: FASubmissionsFeedOrder
    private var feedEnd: (sid: Int, date: Date)?
    var feedReachedEnd: Bool { feedEnd != nil && feedEnd?.sid == submissionPreviews?.last?.sid }
    /// Set once after a cold-launch restore from a persisted scroll position, to
    /// ask SubmissionsFeedView to run a scroll-preserving newer-submissions check.
    var shouldCheckForNewerSubmissionsAfterRestore = false

    // MARK: - Exploration (search)
    /// `nil` until a search actually happened. Kept apart from the watched-feed
    /// state so the two Submissions-tab modes never interfere.
    private(set) var searchResults: OrderedSet<FASubmissionPreview>?
    /// Current search criteria, seeded from the persisted value on launch and
    /// written back when the user runs a new search (filters are remembered).
    private(set) var searchQuery: FASearchQuery = Defaults[.lastSearchQuery]
    /// `true` while the last fetched page came back full, so more may exist.
    private(set) var searchCanLoadMore = false
    /// `true` while a search/page fetch is in flight.
    private(set) var isLoadingSearch = false
    /// `true` when the most recent fetch failed while there was nothing to show,
    /// so the UI can offer a retry instead of an endless spinner.
    private(set) var searchLoadFailed = false
    /// Ratings the account may search. Optimistically all ratings until a loaded
    /// page reveals FA restricts some (then the disallowed filter toggles grey out).
    private(set) var searchAllowedRatings: Set<Rating> = Set(Rating.allCases)
    /// `true` when the last search had no keyword and FA returned recent uploads
    /// instead — surfaced in the UI so results aren't mistaken for a keyword search.
    private(set) var searchShowingRecentUploads = false
    
    /// `nil` until a fetch actually happened.
    /// After a fetch it contains all found notes, or an empty array if none was found.
    private(set) var notePreviews: [NotesBox: [FANotePreview]] = [:]
    var unreadInboxNoteCount: Int {
        notePreviews[.inbox]?.filter { $0.unread }.count ?? 0
    }
    private(set) var displayedUnreadNoteCount: Int = 0
    private(set) var lastInboxNotePreviewsFetchDate: Date?
    
    /// nil until a fetch actually happened
    /// After a fetch it contains all found notifications, or an empty array if none was found
    private(set) var notificationPreviews: FANotificationPreviews?
    private(set) var lastNotificationPreviewsFetchDate: Date?
    private(set) var displayedNotificationCount = 0
    @ObservationIgnored private(set) var notificationDeletion: StagedDeletion<StagedNotification>!

    private(set) var announcements: FAAnnouncements? {
        didSet { announcementsSummary = announcements?.summary }
    }
    private(set) var announcementsSummary: FAAnnouncementsSummary?
    
    private(set) var faPlusOverlay: FAPlusOverlay?
    private(set) var faPlusLastStatus: FAPlusStatus? = Defaults[.faPlusLastStatus] {
        didSet {
            Defaults[.faPlusLastStatus] = faPlusLastStatus
            Defaults[.faPlusLastStatusDate] = faPlusLastStatus == nil ? nil : .now
        }
    }
    private(set) var faPlusStatusFetch = FAPlusStatusFetch.idle
    @ObservationIgnored private var lastFAPlusAttempt: Date?

    private(set) var appInfo = AppInformation()
    private(set) var whatsNew: WhatsNew.Announcement?
    @ObservationIgnored private var whatsNewPending = false
    @ObservationIgnored private var checkedWhatsNew = false
    private var lastAppInfoUpdate: Date?
    
    /// This store any error encountered in the app, be it from model or views logic.
    /// This is then displayed to the user in a unified way, through ErrorDisplay.
    var errorStorage = ErrorStorage()
    
    @ObservationIgnored private var observationTasks: [Task<Void, Never>] = []
    /// Last logged UserDefaults snapshot, so state-update logs show only the diff.
    @ObservationIgnored private var lastLoggedDefaults: [String: Any] = [:]
    init(feedOrder: FASubmissionsFeedOrder = Defaults[.submissionsFeedOrder]) {
        self.feedOrder = feedOrder
        submissionDeletion = StagedDeletion(
            label: "submission previews",
            send: { [weak self] previews in
                try await self?.getSession().deleteSubmissionPreviews(previews)
            },
            restore: { [weak self] previews in
                self?.reinsertSubmissionPreviews(previews)
            }
        )
        notificationDeletion = StagedDeletion(
            label: "notifications",
            send: { [weak self] items in
                try await self?.sendNotificationsDeletion(items)
            },
            restore: { [weak self] items in
                self?.restoreNotifications(items)
            }
        )
        lastLoggedDefaults = DefaultsChangeLog.snapshot()
        // Defaults yields from whichever thread mutates a key (KVO is synchronous, e.g.
        // background refresh writing latestNotificationIDs off the main actor), but these
        // loop bodies run in the enclosing @MainActor context, so the hop is structural.
        // See defaultsWriteFromBackground… test.
        observationTasks.append(Task { [weak self] in
            for await _ in Defaults.updates(Defaults.Keys.all, initial: false) {
                guard let self else { return }
                let current = DefaultsChangeLog.snapshot()
                DefaultsChangeLog.logChanges(from: lastLoggedDefaults, to: current)
                lastLoggedDefaults = current
            }
        })

        observationTasks.append(Task { [weak self] in
            for await _ in Defaults.updates(Defaults.Keys.badges) {
                guard let self else { return }
                updateDisplayedNotificationCount()
            }
        })
    }

    deinit {
        observationTasks.forEach { $0.cancel() }
    }

    func setSession(_ session: (any FASession)?) async throws {
        guard self.session !== session else { return }
        if session != nil {
            assert(self.session == nil, "Session set twice")
        }
        
        self.session = session
        try await processNewSession()
    }
    
    private func getSession(function: String = #function) throws -> any FASession {
        guard let session else {
            logger.error("Tried to get session in \(function) but there is no active session, throwing")
            throw ModelError.disconnected
        }
        return session
    }
    
    func updateAppInfo() async {
        do {
            try await appInfo.fetch()
            lastAppInfoUpdate = Date()
        } catch {
            // not a big deal if the above failed, no need to notify
        }
    }
    
    func checkWhatsNew() {
        guard !checkedWhatsNew else { return }
        checkedWhatsNew = true
        var tag = WhatsNew.versionToAnnounce(
            lastSeen: Defaults[.lastSeenVersion],
            current: FAAppVersion.string,
            usedBefore: Defaults[.lastViewedSubmissionID] != nil
        )
#if DEBUG
        tag = tag.map { Defaults[.debugWhatsNewTag] ?? $0 }
#endif
        guard let tag else { return }
        whatsNewPending = true
        Task {
            do {
                whatsNew = try await appInfo.release(tagged: tag).flatMap(WhatsNew.Announcement.init)
                logger.info("What's New: \(tag) \(whatsNew != nil ? "fetched" : "has nothing to show")")
                if whatsNew == nil {
                    dismissWhatsNew()
                }
            } catch {
                logger.error("What's New: fetching \(tag) failed, retrying next launch: \(error)")
            }
        }
    }

    func dismissWhatsNew() {
        whatsNew = nil
        whatsNewPending = false
        Defaults[.lastSeenVersion] = FAAppVersion.string
    }

    private func processNewSession() async throws {
        guard session != nil else {
            lastSubmissionPreviewsFetchDate = nil
            submissionPreviews = nil
            submissionDeletion.reset()
            feedEnd = nil
            lastInboxNotePreviewsFetchDate = nil
            notePreviews = [:]
            displayedUnreadNoteCount = 0
            notificationPreviews = nil
            notificationDeletion.reset()
            lastNotificationPreviewsFetchDate = nil
            announcements = nil
            displayedNotificationCount = 0
            shouldCheckForNewerSubmissionsAfterRestore = false
            searchResults = nil
            searchCanLoadMore = false
            isLoadingSearch = false
            searchLoadFailed = false
            Defaults[.lastViewedSubmissionID] = nil
            faPlusOverlay = nil
            faPlusLastStatus = nil
            faPlusStatusFetch = .idle
            lastFAPlusAttempt = nil
            Defaults.reset(.faPlusLastCheck, .faPlusLearnMoreTapped)
            return
        }
        
        if !whatsNewPending {
            Defaults[.lastSeenVersion] = FAAppVersion.string
        }
        _ = try await fetchSubmissionPreviews()
        _ = try await fetchNotePreviews(from: .inbox)
        try await fetchNotificationPreviews()
        await updateAppInfo()
        await checkFAPlus()
    }
    
    static func shouldAutoRefresh(with lastRefreshDate: Date?, now: Date = .now) -> Bool {
        if let lastRefreshDate {
            let secondsSinceLastRefresh = now.timeIntervalSince(lastRefreshDate)
            guard secondsSinceLastRefresh > Self.autorefreshDelay else {
                return false
            }
        }
        return true
    }
    
    /// Re-checks stale data when the app returns to the foreground, driven by
    /// `ForegroundAutorefresh` on each platform's logged-in root.
    func autorefreshIfNeeded() async {
        // Without this, a foreground event while logged out raises an error banner.
        guard session != nil else { return }

        // Note how submission previews are not checked here. This is for two reasons:
        // - SubmissionsFeedView has special scroll handling and needs to control
        // when refresh happens
        // - SubmissionsFeedView is always loaded first, so there's no risk that it
        // cannot subscribe to willEnterForegroundNotification

        if Self.shouldAutoRefresh(with: lastInboxNotePreviewsFetchDate) {
            await storeLocalizedError(in: errorStorage, action: "Notes Auto-Refresh", webBrowserURL: FAURLs.notesInboxUrl) {
                _ = try await fetchNotePreviews(from: .inbox)
            }
        }
        
        if Self.shouldAutoRefresh(with: lastNotificationPreviewsFetchDate) {
            await storeLocalizedError(in: errorStorage, action: "Notifications Auto-Refresh", webBrowserURL: FAURLs.notesInboxUrl) {
                try await fetchNotificationPreviews()
            }
        }
        
        if Self.shouldAutoRefresh(with: lastAppInfoUpdate) {
            await updateAppInfo()
        }

        await checkFAPlus()
    }

    // MARK: - FA+ invitation
    func checkFAPlus(now: Date = .now) async {
        guard let session, faPlusOverlay == nil,
              Self.shouldAutoRefresh(with: lastFAPlusAttempt) else { return }
        guard let firstLaunch = Defaults[.faPlusFirstLaunch] else {
            Defaults[.faPlusFirstLaunch] = now
            return
        }
        let schedule = FAPlusInvitationSchedule(
            firstLaunch: firstLaunch,
            lastCheck: Defaults[.faPlusLastCheck],
            lastDismissal: Defaults[.faPlusInvitationLastDismissal],
            learnMoreTapped: Defaults[.faPlusLearnMoreTapped]
        )
        guard schedule.shouldCheck(now: now) else { return }

        lastFAPlusAttempt = .now
        do {
            let status = try await session.faPlusStatus()
            guard self.session === session else { return }
            let overlay = FAPlusInvitationSchedule.overlay(
                previous: faPlusLastStatus,
                new: status,
                learnMoreRecent: schedule.learnMoreIsRecent(now: now)
            )
            logger.info("FA+ status: \(status.rawValue), overlay: \(String(describing: overlay))")
            Defaults[.faPlusLastCheck] = now
            faPlusLastStatus = status
            if overlay == .thanks {
                Defaults[.faPlusLearnMoreTapped] = nil
            }
            faPlusOverlay = overlay
        } catch {
            logger.error("FA+ status check failed: \(error)")
        }
    }

    var displayedFAPlusOverlay: FAPlusOverlay? {
        submissionDeletion.staged.isEmpty && notificationDeletion.staged.isEmpty ? faPlusOverlay : nil
    }

    func refreshFAPlusStatus(force: Bool = false) async {
        guard let session, faPlusStatusFetch != .fetching else { return }
        if !force, let date = Defaults[.faPlusLastStatusDate],
           -date.timeIntervalSinceNow < 24 * 3600 {
            faPlusStatusFetch = .idle
            return
        }
        faPlusStatusFetch = .fetching
        do {
            let status = try await session.faPlusStatus()
            guard self.session === session else { return }
            faPlusLastStatus = status
            faPlusStatusFetch = .idle
        } catch {
            guard self.session === session else { return }
            logger.error("FA+ status refresh failed: \(error)")
            faPlusStatusFetch = .failed
        }
    }

    func showFAPlusOverlay(_ overlay: FAPlusOverlay) {
        faPlusOverlay = overlay
    }

    func dismissFAPlusOverlay(now: Date = .now) {
        if faPlusOverlay == .invitation {
            Defaults[.faPlusInvitationLastDismissal] = now
        }
        faPlusOverlay = nil
    }

    func learnAboutFAPlus(now: Date = .now) {
        Defaults[.faPlusLearnMoreTapped] = now
        lastFAPlusAttempt = nil
        dismissFAPlusOverlay(now: now)
    }
    
    // MARK: - Submissions feed
    /// Where the feed's first fetch starts. Autologin establishes the session from
    /// that same page, so the fetch costs no request.
    var firstFeedPosition: Int? { Defaults[.lastViewedSubmissionID] }

    func fetchSubmissionPreviews() async throws -> Int? {
        let session = try getSession()
        switch feedOrder {
        case .newestFirst:
            return try await fetchNewestFirstSubmissionPreviews(session)
        case .oldestFirst:
            return try await refreshOldestFirstSubmissionPreviews(session)
        }
    }

    private func fetchNewestFirstSubmissionPreviews(_ session: any FASession) async throws -> Int {
        var firstWantedSubmissionID: Int?
        if submissionPreviews == nil {
            firstWantedSubmissionID = firstFeedPosition
        }
        
        var latestSubmissions = try await session.submissionPreviews(from: firstWantedSubmissionID, order: .newestFirst)
        let restored = !latestSubmissions.isEmpty && submissionPreviews == nil && firstWantedSubmissionID != nil
        if latestSubmissions.isEmpty, let firstWantedSubmissionID {
            assert(submissionPreviews == nil)
            // Happens if submissions have been nuked
            logger.info("Fetching submissions from \(firstWantedSubmissionID) and older gave no result. Falling back to latest submissions.")
            latestSubmissions = try await session.submissionPreviews(from: nil, order: .newestFirst)
        }
        guard feedOrder == .newestFirst else { return 0 }
        if restored {
            // Cold-launch restore from a persisted position succeeded: flag a
            // follow-up check for submissions newer than the restored top.
            shouldCheckForNewerSubmissionsAfterRestore = true
        }
        lastSubmissionPreviewsFetchDate = Date()
        let lastKnownSid = submissionPreviews?.first?.sid ?? 0
        // We take advantage of the fact that submission IDs are always increasing
        // to know which one are new.
        let newSubmissions = OrderedSet(latestSubmissions)
            .filter { $0.sid > lastKnownSid }
        // We also take into account any preview deletion that may have happened since the fetch started
            .filter { preview in !submissionDeletion.hides { $0.sid == preview.sid } }
        submissionDeletion.fetchApplied()

        let refetched = Dictionary(latestSubmissions.map { ($0.sid, $0) }, uniquingKeysWith: { first, _ in first })
        let existing = (submissionPreviews ?? []).map { refetched[$0.sid] ?? $0 }
        let updated = newSubmissions.appending(contentsOf: existing)
        if submissionPreviews != updated {
            submissionPreviews = updated
        }
        return newSubmissions.count
    }
    
    func deleteSubmissionPreviews(_ previews: [FASubmissionPreview]) {
        stageSubmissionPreviewsDeletion(previews)
        submissionDeletion.commit()
    }

    func stageSubmissionPreviewsDeletion(_ previews: [FASubmissionPreview]) {
        precondition(submissionPreviews != nil)
        for preview in previews {
            submissionPreviews!.remove(preview)
        }
        submissionDeletion.stage(previews)
    }

    private func reinsertSubmissionPreviews(_ previews: [FASubmissionPreview]) {
        let rows = ((submissionPreviews ?? []) + previews)
            .sorted(by: feedOrder == .newestFirst ? (>) : (<))
        submissionPreviews = OrderedSet(rows)
    }

    func setFeedOrder(_ order: FASubmissionsFeedOrder) async throws {
        guard order != feedOrder else { return }
        feedOrder = order
        Defaults[.submissionsFeedOrder] = order
        Defaults[.lastViewedSubmissionID] = nil
        submissionDeletion.commit()
        submissionDeletion.reset()
        submissionPreviews = nil
        feedEnd = nil
        shouldCheckForNewerSubmissionsAfterRestore = false
        do {
            _ = try await fetchSubmissionPreviews()
        } catch {
            if feedOrder == order, submissionPreviews == nil { submissionPreviews = [] }
            throw error
        }
    }

    private func refreshOldestFirstSubmissionPreviews(_ session: any FASession) async throws -> Int? {
        guard let first = submissionPreviews?.first, let last = submissionPreviews?.last else {
            try await loadFirstOldestFirstSubmissionPreviews(session)
            return nil
        }
        // A main-actor task, as the session isn't Sendable.
        let newer = feedReachedEnd ? Task { try await newerSubmissionPreviews(than: last, session) } : nil
        var older: [FASubmissionPreview]?
        do {
            older = try await session.submissionPreviews(from: first.sid, order: .newestFirst)
                .filter { $0.sid < first.sid }.reversed()
        } catch {
            if !isCancellationError(error) {
                logger.error("Fetching the submissions older than \(first.sid) failed: \(error)")
            }
        }
        let newerPage = await withTaskCancellationHandler { await newer?.result } onCancel: { newer?.cancel() }
        try Task.checkCancellation()
        guard feedOrder == .oldestFirst, let current = submissionPreviews else { return nil }
        lastSubmissionPreviewsFetchDate = Date()
        let prepended = older?.unhidden(by: submissionDeletion)
        if let prepended, !prepended.isEmpty {
            submissionPreviews = OrderedSet(prepended).appending(contentsOf: current)
        }
        if let newerPage {
            appendSubmissionPreviews(try newerPage.get(), after: last, now: .now)
        }
        return prepended?.count
    }

    private func loadFirstOldestFirstSubmissionPreviews(_ session: any FASession) async throws {
        let from = firstFeedPosition
        var rows = try await session.submissionPreviews(from: from, order: .oldestFirst)
        if rows.isEmpty, let from {
            logger.info("Fetching submissions from \(from) and newer gave no result. Falling back to the oldest ones.")
            rows = try await session.submissionPreviews(from: nil, order: .oldestFirst)
        }
        try Task.checkCancellation()
        guard feedOrder == .oldestFirst else { return }
        lastSubmissionPreviewsFetchDate = Date()
        submissionPreviews = OrderedSet(rows.unhidden(by: submissionDeletion))
    }

    func loadMoreIsDue(now: Date = .now) -> Bool {
        feedOrder == .oldestFirst && Self.shouldAutoRefresh(with: feedReachedEnd ? feedEnd?.date : nil, now: now)
    }

    @discardableResult
    func loadMoreSubmissionPreviews(now: Date = .now, force: Bool = false) async throws -> Int? {
        guard feedOrder == .oldestFirst, let last = submissionPreviews?.last else { return nil }
        guard force || loadMoreIsDue(now: now) else { return nil }
        let newer = try await newerSubmissionPreviews(than: last, getSession())
        return appendSubmissionPreviews(newer, after: last, now: now)
    }

    private func newerSubmissionPreviews(
        than last: FASubmissionPreview, _ session: any FASession
    ) async throws -> [FASubmissionPreview] {
        try await session.submissionPreviews(from: last.sid, order: .oldestFirst)
            .filter { $0.sid > last.sid }
    }

    @discardableResult
    private func appendSubmissionPreviews(_ newer: [FASubmissionPreview], after last: FASubmissionPreview, now: Date) -> Int? {
        guard feedOrder == .oldestFirst, let current = submissionPreviews, current.last == last else { return nil }
        let newer = newer.unhidden(by: submissionDeletion)
        guard !newer.isEmpty else {
            feedEnd = (last.sid, now)
            return 0
        }
        submissionPreviews = current.appending(contentsOf: newer)
        return newer.count
    }
    
    func nukeAllSubmissions() async {
        do {
            try await getSession().nukeSubmissions()
            lastSubmissionPreviewsFetchDate = Date()
            submissionPreviews = []
            submissionDeletion.reset()
        } catch {
            logger.error("Failed nuking submissions: \(error)")
        }
    }

    // MARK: - Exploration (search)

    /// Runs a fresh search (page 1), replacing any previous results, and persists
    /// the criteria so they are remembered next launch.
    func searchSubmissions(_ query: FASearchQuery) async {
        var query = query
        query.page = 1
        searchQuery = query
        Defaults[.lastSearchQuery] = query
        searchResults = nil
        searchCanLoadMore = false
        await fetchSearchResults(replacing: true)
    }

    /// Fetches the next page and appends it. No-op when there's nothing more or a
    /// fetch is already running.
    func loadMoreSearchResults() async {
        guard searchCanLoadMore, !isLoadingSearch else { return }
        let previousPage = searchQuery.page
        searchQuery.page += 1
        // Roll the page back on failure so a retry re-fetches the same page
        // instead of skipping it.
        if await !fetchSearchResults(replacing: false) {
            searchQuery.page = previousPage
        }
    }

    /// Pull-to-refresh: re-runs the current query from page 1 without clearing the
    /// visible results first, so the list stays put under the refresh spinner.
    func refreshSearch() async {
        searchQuery.page = 1
        searchCanLoadMore = false
        await fetchSearchResults(replacing: true)
    }

    /// Returns `true` if the fetch succeeded.
    @discardableResult
    private func fetchSearchResults(replacing: Bool) async -> Bool {
        isLoadingSearch = true
        searchLoadFailed = false
        defer { isLoadingSearch = false }

        var succeeded = false
        await storeLocalizedError(in: errorStorage, action: "Search", webBrowserURL: FAURLs.searchUrl(for: searchQuery)) {
            let results = try await getSession().search(searchQuery)
            let previews = results.previews
            searchAllowedRatings = results.allowedRatings
            searchShowingRecentUploads = results.displayingRecentUploads
            // A full page means more may exist; a short page means we've reached the end.
            searchCanLoadMore = previews.count >= FAURLs.searchPageSize
            if replacing {
                searchResults = OrderedSet(previews)
            } else {
                searchResults = (searchResults ?? []).appending(contentsOf: previews)
            }
            succeeded = true
        }
        searchLoadFailed = !succeeded
        return succeeded
    }
    
    // MARK: - Commentable
    func postComment<C: Commentable>(on commentable: C, replytoCid: Int?, contents: String) async throws -> C {
        try await getSession()
            .postComment(on: commentable, replytoCid: replytoCid, contents: contents)
    }
    
    // MARK: - Notes
    @discardableResult
    func fetchNotePreviews(from box: NotesBox) async throws -> [FANotePreview] {
        let fetchedNotes = try await getSession().notePreviews(from: box)
        setLocalNotePreviews(fetchedNotes, in: box)
        return fetchedNotes
    }
    
    func moveNotes(_ notes: [FANotePreview], from source: NotesBox, to destination: NotesBox) async throws {
        let updated = try await getSession().moveNotes(notes, to: destination)
        setLocalNotePreviews(updated, in: source)
    }
    
    func markNotesAsUnread(_ notes: [FANotePreview], in box: NotesBox) async throws {
        let updated = try await getSession().markNotesAsUnread(notes)
        setLocalNotePreviews(updated, in: box)
    }
    
    func markNoteAsReadLocally(_ note: FANote) {
        var targetBox: (box: NotesBox, previews: [FANotePreview], noteIdx: Int)?
        for (box, previews) in notePreviews {
            if let noteIdx = previews.firstIndex(where: { $0.noteUrl == note.url }) {
                targetBox = (box, previews, noteIdx)
                break
            }
        }

        // Note: none of the sent notes can be marked as read. There can also
        // be notes in archive/trash boxes that will not be marked as read on server (the notes in these boxes sent by the current user).
        // We're a bit optimistic here and consider that all notes can be marked
        // as read, except for sent notes where we know that it's never possible.
        guard let targetBox, targetBox.box != .sent else {
            return
        }
        
        var previews = targetBox.previews
        previews[targetBox.noteIdx] = previews[targetBox.noteIdx].asRead()
        notePreviews[targetBox.box] = previews
        updateDisplayedNotificationCount()
    }

    private func setLocalNotePreviews(_ previews: [FANotePreview], in box: NotesBox) {
        notePreviews[box] = previews
        if box == .inbox {
            lastInboxNotePreviewsFetchDate = Date()
        }
        updateDisplayedNotificationCount()
    }
    
    // MARK: - Notifications feed
    func fetchNotificationPreviews() async throws {
        try await fetchNotificationPreviews { session in
            try await session.notificationPreviews()
        }
    }

    // MARK: - Announcements
    func fetchAnnouncements() async throws {
        announcements = try await getSession().announcements()
        updateDisplayedNotificationCount()
    }

    func markAllAnnouncementsRead() async {
        guard let current = announcements, current.unreadCount > 0 else { return }
        announcements = current.allRead
        updateDisplayedNotificationCount()
        do {
            announcements = try await getSession().markAllAnnouncementsRead(current)
        } catch {
            if announcements == current.allRead {
                announcements = current
            }
            storeError(error, in: errorStorage, action: "Mark Announcements Read", webBrowserURL: FAURLs.announcementsUrl)
        }
        updateDisplayedNotificationCount()
    }
    
    var notificationPreviewsSourceUrl: URL {
        FAURLs.notificationsUrl
    }
    
    func deleteNotifications(_ notifications: [FANotificationPreview], of kind: NotificationKind) {
        stageNotificationsDeletion(notifications, of: kind)
        notificationDeletion.commit()
    }

    func stageNotificationsDeletion(_ notifications: [FANotificationPreview], of kind: NotificationKind) {
        guard let notificationPreviews else { return }
        let section = notificationPreviews[kind]
        let staged = notifications.compactMap { preview in
            section.firstIndex(where: { $0.id == preview.id }).map {
                StagedNotification(kind: kind, preview: section[$0], index: $0)
            }
        }
        self.notificationPreviews = notificationPreviews.removing(staged.map(\.preview), of: kind)
        updateDisplayedNotificationCount()
        notificationDeletion.stage(staged)
    }

    private func sendNotificationsDeletion(_ items: [StagedNotification]) async throws {
        guard let kind = items.first?.kind else { return }
        assert(items.allSatisfy { $0.kind == kind })
        let notifications = items.map(\.preview)
        do {
            try await fetchNotificationPreviews { session in
                switch kind {
                case .submissionComment:
                    try await session.deleteSubmissionCommentNotifications(notifications)
                case .journalComment:
                    try await session.deleteJournalCommentNotifications(notifications)
                case .shout:
                    try await session.deleteShoutNotifications(notifications)
                case .journal:
                    try await session.deleteJournalNotifications(notifications)
                }
            }
        } catch {
            let action = switch kind {
            case .submissionComment: "Delete Submission Comment Notification(s)"
            case .journalComment: "Delete Journal Comment Notification(s)"
            case .shout: "Delete Shout Notification(s)"
            case .journal: "Delete Journal Notification(s)"
            }
            storeError(error, in: errorStorage, action: action, webBrowserURL: nil)
            throw error
        }
    }

    private func restoreNotifications(_ items: [StagedNotification]) {
        guard let notificationPreviews else { return }
        self.notificationPreviews = notificationPreviews.mapSections { kind, section in
            var section = section
            for item in items.filter({ $0.kind == kind }).sorted(by: { $0.index < $1.index })
            where !section.contains(where: { $0.id == item.preview.id }) {
                section.insert(item.preview, at: min(item.index, section.count))
            }
            return section
        }
        updateDisplayedNotificationCount()
    }

    func nukeAllSubmissionCommentNotifications() async throws {
        try await nukeNotifications { try await $0.nukeAllSubmissionCommentNotifications() }
    }

    func nukeAllJournalCommentNotifications() async throws {
        try await nukeNotifications { try await $0.nukeAllJournalCommentNotifications() }
    }

    func nukeAllShoutNotifications() async throws {
        try await nukeNotifications { try await $0.nukeAllShoutNotifications() }
    }

    func nukeAllJournalNotifications() async throws {
        try await nukeNotifications { try await $0.nukeAllJournalNotifications() }
    }

    private func nukeNotifications(_ nuke: @MainActor (_ session: any FASession) async throws -> FANotificationPreviews) async throws {
        await notificationDeletion.commit()?.value
        try await fetchNotificationPreviews(fetcher: nuke)
    }

    private func fetchNotificationPreviews(fetcher: @MainActor (_ session: any FASession) async throws -> FANotificationPreviews) async throws {
        let previews = try await fetcher(getSession())
        notificationPreviews = previews.mapSections { kind, section in
            section.filter { preview in
                !notificationDeletion.hides { $0.kind == kind && $0.preview.id == preview.id }
            }
        }
        announcementsSummary = FAAnnouncementsSummary(
            unreadCount: previews.announcements.unreadCount,
            latest: previews.announcements.latest ?? announcementsSummary?.latest
        )
        notificationDeletion.fetchApplied()
        lastNotificationPreviewsFetchDate = Date()
        updateDisplayedNotificationCount()
    }
    
    private func updateDisplayedNotificationCount() {
        displayedUnreadNoteCount = Defaults[.badgeNotes] ? unreadInboxNoteCount : 0

        displayedNotificationCount = notificationPreviews
            .flatMap { notifications in
                var count = 0

                if Defaults[.badgeSubmissionComments] {
                    count += notifications.submissionComments.count
                }

                if Defaults[.badgeJournalComments] {
                    count += notifications.journalComments.count
                }

                if Defaults[.badgeShouts] {
                    count += notifications.shouts.count
                }

                if Defaults[.badgeJournals] {
                    count += notifications.journals.count
                }

                return count
            } ?? 0

        if Defaults[.badgeAnnouncements] {
            displayedNotificationCount += announcementsSummary?.unreadCount ?? 0
        }
    }
    
    // MARK: - Submission
    func toggleFavorite(for submission: FASubmission) async throws -> FASubmission {
        let updated = try await getSession().toggleFavorite(for: submission)
        if updated.isFavorite == submission.isFavorite {
            logger.error("\(#function) did not change favorite state: \(submission.isFavorite)")
        }
        return updated
    }
}

private extension Sequence where Element == FASubmissionPreview {
    @MainActor
    func unhidden(by deletion: StagedDeletion<FASubmissionPreview>) -> [FASubmissionPreview] {
        defer { deletion.fetchApplied() }
        return filter { preview in !deletion.hides { $0.sid == preview.sid } }
    }
}
