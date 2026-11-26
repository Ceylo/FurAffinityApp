//
//  FAPlusPage.swift
//  FAKit
//
//  Created by Ceylo on 26/11/2026.
//

import SwiftSoup
import Foundation

public struct FAPlusPage: FAPage {
    public enum Status: String, Sendable, Codable {
        case active
        case inactive
    }

    public let status: Status
}

extension FAPlusPage {
    public init(html: String, url: URL) throws {
        let state = signposter.beginInterval("FA+ Parsing")
        defer { signposter.endInterval("FA+ Parsing", state) }

        do {
            let doc = try SwiftSoup.parse(html, url.absoluteString)
            _ = try FALoggedInUser(doc).unwrap()

            let node = try doc.select("span.faplus-status").first().unwrap()
            if node.hasClass("faplus-status__active") {
                self.init(status: .active)
            } else if node.hasClass("faplus-status__inactive") {
                self.init(status: .inactive)
            } else {
                throw FAPagesError.unexpectedStructure
            }
        } catch {
            logger.error("\(#file) - failed decoding or parsing: \(error)")
            throw error
        }
    }

    public init(data: Data, url: URL) throws {
        let html = String(decoding: data, as: UTF8.self)
        try self.init(html: html, url: url)
    }
}
