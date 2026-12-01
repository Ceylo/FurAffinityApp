//
//  FAAnnouncementsPageTests.swift
//  FAKit
//
//  Created by Ceylo on 01/12/2026.
//

import Foundation
import Testing
@testable import FAPages

struct FAAnnouncementsPageTests {
    @Test func announcementsPage_isParsed() throws {
        let data = testData("www.furaffinity.net:announcements.html")
        let page = try FAAnnouncementsPage(data: data, url: FAURLs.announcementsUrl)

        #expect(page.announcements.count == 30)
        #expect(page.announcements.filter(\.unread).count == 15)
        #expect(page.markAllReadKey == "dc8ac8b15d341680e31493d6eb26a843e76e1159e785061a5e02160f4658c930")

        #expect(page.announcements.first == .init(
            id: 11464877,
            title: "Tech Update: An Apology, Thumbnails and Site Recode",
            author: "fender", displayAuthor: "Fender",
            category: "News & Updates",
            datetime: "December 1, 2026 06:16:52 AM", naturalDatetime: "14 hours ago",
            commentCount: 594, unread: true,
            url: URL(string: "https://www.furaffinity.net/journal/11464877/")!
        ))
        #expect(page.announcements[15] == .init(
            id: 11365688,
            title: "VGen Challenge 6 Day Reminder + Swag Pickup",
            author: "rednef", displayAuthor: "Rednef",
            category: "Events & Spotlight",
            datetime: "May 26, 2026 03:55:29 AM", naturalDatetime: "6 months ago",
            commentCount: 84, unread: false,
            url: URL(string: "https://www.furaffinity.net/journal/11365688/")!
        ))
    }

    @Test func otherPage_throws() throws {
        let data = testData("www.furaffinity.net:journals:tiaamaito:.html")
        #expect(throws: (any Error).self) {
            try FAAnnouncementsPage(data: data, url: FAURLs.announcementsUrl)
        }
    }
}
