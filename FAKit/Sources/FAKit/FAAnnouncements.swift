//
//  FAAnnouncements.swift
//  FAKit
//
//  Created by Ceylo on 01/12/2026.
//

import Foundation
import FAPages

public typealias FAAnnouncement = FAAnnouncementsPage.Announcement

public struct FAAnnouncements: Equatable, Sendable {
    public let announcements: [FAAnnouncement]
    public let markAllReadKey: String?

    public init(announcements: [FAAnnouncement], markAllReadKey: String?) {
        self.announcements = announcements
        self.markAllReadKey = markAllReadKey
    }

    public var unreadCount: Int {
        announcements.count { $0.unread }
    }
}

public extension FAAnnouncements {
    init(_ page: FAAnnouncementsPage) {
        self.init(announcements: page.announcements, markAllReadKey: page.markAllReadKey)
    }

    var allRead: Self {
        .init(
            announcements: announcements.map {
                .init(id: $0.id, title: $0.title, author: $0.author, displayAuthor: $0.displayAuthor,
                      category: $0.category, datetime: $0.datetime, naturalDatetime: $0.naturalDatetime,
                      commentCount: $0.commentCount, unread: false, url: $0.url)
            },
            markAllReadKey: markAllReadKey
        )
    }
}
