//
//  FAContentBlocklist.swift
//  FAKit
//
//  Created by Ceylo on 26/11/2026.
//

import Foundation
import SwiftSoup

public enum FABlockReason: Hashable, Sendable, Codable {
    case tags([String])
    case noTags
    case user
}

/// The account's tag and user blocklists, as FA's `censor.js` applies them to
/// every `data-tags` element.
struct FAContentBlocklist {
    let tags: Set<String>
    let users: Set<String>
    let hidesTagless: Bool

    /// Every `data-tags` starts with these user, category, theme and species tokens.
    static let metaTagCount = 4

    init(tags: Set<String>, users: Set<String>, hidesTagless: Bool) {
        self.tags = tags
        self.users = users
        self.hidesTagless = hidesTagless
    }

    init(_ doc: SwiftSoup.Document) throws {
        guard let body = doc.body(), try body.attr("data-user-logged-in") == "1" else {
            self.init(tags: [], users: [], hidesTagless: false)
            return
        }
        func entries(_ attribute: String) throws -> [String] {
            try body.attr(attribute).split(whereSeparator: \.isWhitespace).map(String.init)
        }
        self.init(
            tags: Set(try entries("data-tag-blocklist")),
            users: Set(try entries("data-user-blocklist").map(Self.userTag)),
            hidesTagless: try body.attr("data-tag-blocklist-hide-tagless") == "1"
        )
    }

    /// `censor.js`: non-word characters become `_`, runs of `_` collapse, edge `_` go.
    static func userTag(_ lowercasedName: String) -> String {
        var result = ""
        for char in lowercasedName {
            let isWord = char.isASCII && (char.isLetter || char.isNumber) || char == "-"
            if isWord {
                result.append(char)
            } else if result.last != "_" {
                result.append("_")
            }
        }
        return "u_" + result.trimmingCharacters(in: ["_"])
    }

    func reasons(forDataTags dataTags: String) -> [FABlockReason] {
        let tokens = dataTags.split(whereSeparator: \.isWhitespace).map(String.init)
        var reasons = [FABlockReason]()

        var matched = [String]()
        for token in tokens where tags.contains(token) && !matched.contains(token) {
            matched.append(token)
        }
        if !matched.isEmpty { reasons.append(.tags(matched)) }
        if hidesTagless && tokens.count <= Self.metaTagCount { reasons.append(.noTags) }
        if tokens.contains(where: { users.contains($0.lowercased()) }) { reasons.append(.user) }
        return reasons
    }

    func reasons(for elements: Elements) throws -> [FABlockReason] {
        guard let element = elements.first(), element.hasAttr("data-tags") else { return [] }
        return reasons(forDataTags: try element.attr("data-tags"))
    }
}
