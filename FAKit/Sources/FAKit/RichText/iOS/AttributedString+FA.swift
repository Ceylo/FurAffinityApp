//
//  AttributedString+FA.swift
//  
//
//  Created by Ceylo on 11/04/2022.
//

#if !os(Android)

import Foundation
import UIKit

extension AttributedString {
    @MainActor // needed for NSAttributedString from HTML data which calls WebKit which isn't thread-safe
    public init(FAHTML: String) async throws {
        let token = signposter.beginInterval("AttributedString.init(FAHTML:)")
        defer { signposter.endInterval("AttributedString.init(FAHTML:)", token) }
        self.init(importedFAHTML: try await Self.importFAHTML(FAHTML))
    }

    @MainActor
    public static func convertingFAHTMLComments(_ messages: [String]) async throws -> [AttributedString] {
        let token = signposter.beginInterval("AttributedString.convertingFAHTMLComments")
        defer { signposter.endInterval("AttributedString.convertingFAHTMLComments", token) }
        guard messages.count > 1 else {
            return try await convertingOneByOne(messages)
        }

        let separator = "\u{E000}"
        // Whitespace around each message as in its own document: none leading, and
        // the trailing space the newline after `</body>` leaves.
        let body = messages
            .map { String($0.drop { $0.isWhitespace }) }
            .joined(separator: "\n" + separator)
        let imported = try await importFAHTML(body.selfContainedFAHtmlComment)
        let pieces = imported.string.components(separatedBy: separator)
        guard pieces.count == messages.count else {
            logger.error("Batched comment conversion split into \(pieces.count) pieces for \(messages.count) comments")
            return try await convertingOneByOne(messages)
        }

        var location = 0
        return pieces.map { piece in
            let length = (piece as NSString).length
            let range = NSRange(location: location, length: length)
            location += length + (separator as NSString).length
            return AttributedString(importedFAHTML: imported.attributedSubstring(from: range).trimmingLeadingNewlines())
        }
    }

    @MainActor
    private static func convertingOneByOne(_ messages: [String]) async throws -> [AttributedString] {
        var converted: [AttributedString] = []
        for message in messages {
            converted.append(try await AttributedString(FAHTML: message.selfContainedFAHtmlComment))
        }
        return converted
    }

    @MainActor
    private static func importFAHTML(_ FAHTML: String) async throws -> NSAttributedString {
        let data = try await FAHTML
            .using(theme: FATheme.current)
            .inliningCSS()
            .inliningImages()
            .data(using: .utf8)
            .unwrap()
        return try NSAttributedString(
            data: data,
            options: [
                .documentType: NSAttributedString.DocumentType.html,
                .characterEncoding: NSNumber(value: String.Encoding.utf8.rawValue)
            ],
            documentAttributes: nil
        )
        .rebuildingSystemFonts()
    }

    private init(importedFAHTML nsattrstr: NSAttributedString) {
        self = AttributedString(nsattrstr)
            .transformingAttributes(\.foregroundColor) { foregroundColor in
                if foregroundColor.value == nil {
                    foregroundColor.value = .primary
                }
            }
            .transformingAttributes(\.font) { font in
                font.value = .body
            }
    }
}

private extension NSAttributedString {
    /// Rebuilds each font as a system font of the same size and bold/italic traits.
    ///
    /// The HTML importer names its fonts privately (`.SFUI-Regular`) without the
    /// `NSCTFontUIUsageAttribute` of a real system font. Such name-based references fail to
    /// re-resolve during a trait-collection change (e.g. dismissing a sheet over the text),
    /// so glyphs silently fall back to Times — plain text turns serif on the round-trip.
    /// `UIFont.systemFont(ofSize:)` restores the UI-usage attribute and resolves reliably.
    func rebuildingSystemFonts() -> NSAttributedString {
        let mutable = NSMutableAttributedString(attributedString: self)
        let fullRange = NSRange(location: 0, length: mutable.length)
        mutable.enumerateAttribute(.font, in: fullRange) { value, range, _ in
            guard let font = value as? UIFont else { return }
            var rebuilt = UIFont.systemFont(ofSize: font.pointSize)
            let traits = font.fontDescriptor.symbolicTraits.intersection([.traitBold, .traitItalic])
            if !traits.isEmpty,
               let descriptor = rebuilt.fontDescriptor.withSymbolicTraits(traits) {
                rebuilt = UIFont(descriptor: descriptor, size: font.pointSize)
            }
            mutable.addAttribute(.font, value: rebuilt, range: range)
        }
        return mutable
    }
}

private extension NSAttributedString {
    func trimmingLeadingNewlines() -> NSAttributedString {
        let characters = string as NSString
        let newlines: Set<unichar> = [0x0A, 0x0D, 0x2028, 0x2029]
        var start = 0
        while start < characters.length, newlines.contains(characters.character(at: start)) {
            start += 1
        }
        return attributedSubstring(from: NSRange(location: start, length: characters.length - start))
    }
}

#endif
