//
//  FAAnnouncements.swift
//  FAKit
//
//  Created by Ceylo on 01/12/2026.
//

import Foundation
import FAPages

public typealias FAAnnouncements = FAAnnouncementsPage
public typealias FAAnnouncement = FAAnnouncementsPage.Announcement

public extension FAAnnouncements {
    var unreadCount: Int {
        announcements.count { $0.unread }
    }

    var summary: FAAnnouncementsSummary {
        .init(
            unreadCount: unreadCount,
            latest: announcements.first.map { .init(id: $0.id, title: $0.title, url: $0.url) }
        )
    }
}
