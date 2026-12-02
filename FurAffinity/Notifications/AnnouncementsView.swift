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

    var body: some View {
        TitleAuthorHeader(
            username: announcement.author,
            displayName: announcement.displayAuthor,
            title: announcement.title,
            datetime: .init(announcement.datetime, announcement.naturalDatetime)
        )
        .overlay(alignment: .topLeading) {
            if announcement.unread {
                Circle()
                    .frame(width: 8, height: 8)
                    .foregroundColor(.accentColor)
                    .offset(x: -12, y: 17)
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
