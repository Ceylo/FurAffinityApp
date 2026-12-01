//
//  AnnouncementsView.swift
//  FurAffinity
//
//  Created by Ceylo on 01/12/2026.
//

import SwiftUI
import FAKit

struct AnnouncementItemView: View {
    var announcement: FAAnnouncement

    private var authorTarget: FATarget? {
        guard let url = try? FAURLs.userpageUrl(for: announcement.author) else {
            return nil
        }
        return .user(
            url: url,
            previewData: .init(
                username: announcement.author,
                displayName: announcement.displayAuthor,
                avatarUrl: FAURLs.avatarUrl(for: announcement.author)
            )
        )
    }

    var body: some View {
        HStack(alignment: .top) {
            FALink(destination: authorTarget) {
                AvatarView(avatarUrl: FAURLs.avatarUrl(for: announcement.author))
                    .frame(width: 42, height: 42)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    if announcement.unread {
                        Circle()
                            .frame(width: 10, height: 10)
                            .foregroundColor(.accentColor)
                    }
                    Text(announcement.title)
                        .font(.headline)
                        .foregroundColor(.primary)
                }

                HStack(alignment: .lastTextBaseline) {
                    Text(announcement.category)
                    Spacer()
                    DateTimeButton(datetime: announcement.datetime,
                                   naturalDatetime: announcement.naturalDatetime)
                }
                .font(.subheadline)
                .foregroundColor(.secondary)

                Label("\(announcement.commentCount)", systemImage: "bubble")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }
}

struct AnnouncementsView: View {
    var announcements: FAAnnouncements
    var markAllRead: () async -> Void

    var body: some View {
        List(announcements.announcements) { announcement in
            // Opening the journal leaves it unread on FA; only Mark All Read clears it.
            NavigationLink(value: FATarget.journal(url: announcement.url)) {
                AnnouncementItemView(announcement: announcement)
            }
        }
        .listStyle(.plain)
        .swap(when: announcements.announcements.isEmpty) {
            ScrollView {
                VStack(spacing: 10) {
                    Text("It's a bit empty in here.")
                        .font(.headline)
                    Text("There's no site announcement to read yet.")
                        .multilineTextAlignment(.center)
                        .foregroundColor(.secondary)
                }
                .padding()
            }
        }
        .navigationTitle("Announcements")
        .toolbar {
            RemoteContentToolbarItem(url: FAURLs.announcementsUrl) {
                if announcements.unreadCount > 0 {
                    Button {
                        Task { await markAllRead() }
                    } label: {
                        Label("Mark All Read", systemImage: "checkmark.circle")
                    }
                }
            }
        }
    }
}

#Preview("With announcements") {
    NavigationStack {
        AnnouncementsView(announcements: .demo, markAllRead: {})
    }
}

#Preview("Empty") {
    NavigationStack {
        AnnouncementsView(announcements: .empty, markAllRead: {})
    }
}
