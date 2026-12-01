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

    var allRead: Self {
        var copy = self
        copy.announcements = announcements.map {
            var announcement = $0
            announcement.unread = false
            return announcement
        }
        return copy
    }
}
