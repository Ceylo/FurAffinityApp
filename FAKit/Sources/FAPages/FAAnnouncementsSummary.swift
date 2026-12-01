//
//  FAAnnouncementsSummary.swift
//  FAKit
//
//  Created by Ceylo on 02/12/2026.
//

import Foundation
import SwiftSoup

public struct FAAnnouncementsSummary: Equatable, Sendable {
    public struct Latest: Equatable, Sendable {
        public let id: Int
        public let title: String
        public let url: URL

        public init(id: Int, title: String, url: URL) {
            self.id = id
            self.title = title
            self.url = url
        }
    }

    public let unreadCount: Int
    public let latest: Latest?

    public init(unreadCount: Int = 0, latest: Latest? = nil) {
        self.unreadCount = unreadCount
        self.latest = latest
    }
}

extension FAAnnouncementsSummary {
    init(document doc: SwiftSoup.Document) {
        self.init(unreadCount: Self.unreadCount(in: doc), latest: Self.latest(in: doc))
    }

    private static func unreadCount(in doc: SwiftSoup.Document) -> Int {
        do {
            guard let counter = try doc.select("a.notification-container[href=/announcements/]").first()
            else { return 0 }
            let title = try counter.attr("title")
            guard let count = title.substring(matching: #"^(\d+) Unread Announcement"#).flatMap(Int.init) else {
                logger.error("Unexpected announcements counter title: \(title)")
                return 0
            }
            return count
        } catch {
            logger.error("Failed decoding announcements counter: \(error)")
            return 0
        }
    }

    private static func latest(in doc: SwiftSoup.Document) -> Latest? {
        do {
            guard let link = try doc.select("div#news a[href^=/journal/]").first() else { return nil }
            let href = try link.attr("href")
            guard let id = href.substring(matching: #"/journal/(\d+)"#).flatMap(Int.init) else {
                logger.error("Unexpected announcement link: \(href)")
                return nil
            }
            let title = link.ownText()
                .trimmingCharacters(in: .whitespaces)
                .replacingOccurrences(of: #"\s*\(\s*\)$"#, with: "", options: .regularExpression)
            return Latest(id: id, title: title, url: FAURLs.journalUrl(jid: id))
        } catch {
            logger.error("Failed decoding announcement header: \(error)")
            return nil
        }
    }
}
