//
//  FAAnnouncementsPage.swift
//  FAKit
//
//  Created by Ceylo on 01/12/2026.
//

import Foundation
import SwiftSoup

public struct FAAnnouncementsPage: FAPage {
    public struct Announcement: Equatable, Sendable, Identifiable {
        public let id: Int
        public let title: String
        public let author: String
        public let displayAuthor: String
        public let category: String
        public let datetime: String
        public let naturalDatetime: String
        public let commentCount: Int
        public let unread: Bool
        public let url: URL

        public init(id: Int, title: String, author: String, displayAuthor: String, category: String,
                    datetime: String, naturalDatetime: String, commentCount: Int, unread: Bool, url: URL) {
            self.id = id
            self.title = title
            self.author = author
            self.displayAuthor = displayAuthor
            self.category = category
            self.datetime = datetime
            self.naturalDatetime = naturalDatetime
            self.commentCount = commentCount
            self.unread = unread
            self.url = url
        }
    }

    public let announcements: [Announcement]
    public let markAllReadKey: String?

    public init(announcements: [Announcement], markAllReadKey: String?) {
        self.announcements = announcements
        self.markAllReadKey = markAllReadKey
    }
}

extension FAAnnouncementsPage {
    public init(data: Data, url: URL) throws {
        let state = signposter.beginInterval("Announcements Parsing")
        defer { signposter.endInterval("Announcements Parsing", state) }

        do {
            let doc = try SwiftSoup.parse(String(decoding: data, as: UTF8.self))
            let content = try doc.select("body#pageid-site-announcements div#columnpage > div.content")
            guard !content.isEmpty() else {
                throw FAPagesError.parserFailureError()
            }

            let nodes = try content.select("section[id^=jid:]")
            let announcements = nodes.compactMap { node in
                do {
                    return try Self.decodeAnnouncement(node)
                } catch {
                    let html = (try? node.outerHtml()) ?? ""
                    logger.error("Failed decoding announcement. Error: \(error). Generated while parsing: \(html)")
                    return nil
                }
            }
            let key = try content
                .select("section#c-AnnouncementControls form input[name=key]")
                .first()?.attr("value")

            self.init(announcements: announcements, markAllReadKey: key)
        } catch {
            logger.error("Decoding failure in \(#file): \(error)")
            throw error
        }
    }

    private static func decodeAnnouncement(_ node: SwiftSoup.Element) throws -> Announcement {
        let id = try Int(node.attr("id").substring(matching: #"jid:(\d+)"#).unwrap()).unwrap()

        let header = try node.select("div.c-AnnouncementJournal__header").first().unwrap()
        let userLink = try header.select("a[href^=/user/]").first().unwrap()
        let author = try userLink.attr("href").substring(matching: #"/user/([^/]+)/"#).unwrap()
        let displayAuthor = try userLink.select("img.avatar").attr("alt")
        let title = try header.select("h2").text()
        let category = try header.select("span[class^=c-AnnouncementJournal__jobDesc]").text()
        let dateNode = try header.select("span.popup_date")
        let commentCountText = try node.select("div.c-AnnouncementJournal__footer span.font-large").text()
        let commentCount = Int(commentCountText.replacingOccurrences(of: ",", with: ""))
        if commentCount == nil {
            logger.error("Unexpected comment count \"\(commentCountText)\" for announcement \(id)")
        }

        return Announcement(
            id: id,
            title: title,
            author: author,
            displayAuthor: displayAuthor.isEmpty ? author : displayAuthor,
            category: category,
            datetime: try dateNode.attr("title"),
            naturalDatetime: try dateNode.text(),
            commentCount: commentCount ?? 0,
            unread: node.hasClass("c-AnnouncementHighlight"),
            url: FAURLs.journalUrl(jid: id)
        )
    }
}

extension FAAnnouncementsPage {
    public var allRead: Self {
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
