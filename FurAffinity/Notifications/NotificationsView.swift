//
//  NotificationsView.swift
//  FurAffinity
//
//  Created by Ceylo on 15/04/2023.
//

import SwiftUI
import FAKit

protocol FANavigable {
    var url: URL { get }
}

struct ListedSection<T: FANavigable & Identifiable, ItemView: View> : View {
    var title: String
    var list: [T]
    var onDelete: (_ items: [T]) -> Void
    @ViewBuilder var itemViewProvider: (T) -> ItemView
    
    var body: some View {
        if !list.isEmpty {
            Section {
                ForEach(list) { item in
                    HStack {
                        NavigationLink(value: FATarget(with: item.url)) {
                            itemViewProvider(item)
                        }
                    }
                    .swipeActions {
                        Button(role: .destructive) {
                            onDelete([item])
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
            } header: {
                Text(title)
                    .font(.title2)
            }
        }
    }
}

extension ListedSection {
    init(_ title: String, _ list: [T],
         onDelete: @escaping (_ items: [T]) -> Void,
         @ViewBuilder itemViewProvider: @escaping (T) -> ItemView) {
        self.title = title
        self.list = list
        self.onDelete = onDelete
        self.itemViewProvider = itemViewProvider
    }
}

extension FANotificationPreview: FANavigable {}

struct AnnouncementsSection: View {
    var summary: FAAnnouncementsSummary?

    var body: some View {
        Section {
            NavigationLink(value: FATarget.announcements) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(summary?.latest?.title ?? "Site announcements")
                        .font(.headline)
                        .lineLimit(1)
                    if let summary {
                        Text(summary.unreadCount > 0 ? "\(summary.unreadCount) unread" : "All read")
                            .font(.subheadline)
                            .foregroundColor(summary.unreadCount > 0 ? .accentColor : .secondary)
                    }
                }
            }
        } header: {
            Text("Announcements")
                .font(.title2)
        }
    }
}

struct NotificationsView: View {
    var notifications: FANotificationPreviews
    var announcementsSummary: FAAnnouncementsSummary?
    var actions: NotificationsDeleter & NotificationsNuker
    
    var noNotification: Bool {
        notifications.submissionComments.isEmpty &&
        notifications.journalComments.isEmpty &&
        notifications.shouts.isEmpty &&
        notifications.journals.isEmpty
    }
    
    private func userFATarget(for notification: FANotificationPreview) -> FATarget? {
        guard let userUrl = try? FAURLs.userpageUrl(for: notification.author) else {
            return nil
        }
        
        return .user(
            url: userUrl,
            previewData: .init(
                username: notification.author,
                displayName: notification.displayAuthor,
                avatarUrl: FAURLs.avatarUrl(for: notification.author)
            )
        )
    }
    
    private func delete(_ kind: NotificationKind) -> ([FANotificationPreview]) -> Void {
        { items in
            // Android: a full swipe commits at the end of the gesture, so the Undo
            // snackbar holds the deletion back instead.
            #if FA_SKIP_MODULE
            actions.stageNotificationsDeletion(items, of: kind)
            #else
            actions.deleteNotifications(items, of: kind)
            #endif
        }
    }

    var body: some View {
        List {
            AnnouncementsSection(summary: announcementsSummary)

            ListedSection("Submission Comments", notifications.submissionComments,
                          onDelete: delete(.submissionComment)) { item in
                CommentNotificationItemView(
                    notification: item,
                    target: userFATarget(for: item)
                )
            }
            
            ListedSection("Journal Comments", notifications.journalComments,
                          onDelete: delete(.journalComment)) { item in
                CommentNotificationItemView(
                    notification: item,
                    target: userFATarget(for: item)
                )
            }
            
            ListedSection("Shouts", notifications.shouts,
                          onDelete: delete(.shout)) { item in
                ShoutNotificationItemView(
                    shout: item,
                    target: userFATarget(for: item)
                )
            }
            
            ListedSection("Journals", notifications.journals,
                          onDelete: delete(.journal)) { item in
                JournalNotificationItemView(
                    journal: item,
                    target: userFATarget(for: item)
                )
            }

            if noNotification {
                VStack(spacing: 10) {
                    Text("It's a bit empty in here.")
                        .font(.headline)
                    Text(markdown: "Notifications from [\(FAURLs.notificationsUrl.schemelessDisplayString)](\(FAURLs.notificationsUrl)) will be displayed here.")
                        .multilineTextAlignment(.center)
                        .foregroundColor(.secondary)
                    Text("You may pull to refresh.")
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding()
                .listRowSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .navigationBarTitleDisplayMode(.inline)
        .navigationTitle("Notifications")
        .toolbar(.hidden, for: .navigationBar)
        .overlay(alignment: .topTrailing) {
            NotificationsActionView(
                hasSubmissionComments: !notifications.submissionComments.isEmpty,
                hasJournalComments: !notifications.journalComments.isEmpty,
                hasShouts: !notifications.shouts.isEmpty,
                hasJournals: !notifications.journals.isEmpty,
                nuker: actions
            )
            .padding(.trailing, 16)
        }
    }
}

private struct DummyActions: NotificationsNuker, NotificationsDeleter {
    func nukeAllSubmissionCommentNotifications() async {}
    func nukeAllJournalCommentNotifications() async {}
    func nukeAllShoutNotifications() async {}
    func nukeAllJournalNotifications() async {}
    func deleteNotifications(_ items: [FANotificationPreview], of kind: NotificationKind) {}
    func stageNotificationsDeletion(_ items: [FANotificationPreview], of kind: NotificationKind) {}
}

#Preview {
    withAsync({ try await Model.demo }) {
        NavigationStack {
            NotificationsView(
                notifications: OfflineFASession.default.notificationPreviews,
                announcementsSummary: FAAnnouncements.demo.summary,
                actions: DummyActions()
            )
        }
        .environment($0)
        .environment($0.errorStorage)
    }
}

#Preview {
    withAsync({ try await Model.empty }) {
        NavigationStack {
            NotificationsView(
                notifications: .init(),
                actions: DummyActions()
            )
        }
        .environment($0)
        .environment($0.errorStorage)
    }
}
