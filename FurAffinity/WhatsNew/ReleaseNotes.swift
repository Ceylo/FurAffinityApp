//
//  ReleaseNotes.swift
//  FurAffinity
//

import Foundation

/// The block structure of a GitHub release body. `AttributedString(markdown:)` parses
/// inline syntax only on iOS and doesn't exist on Android.
enum ReleaseNotes {
    enum Block: Hashable {
        case heading(level: Int, text: String)
        case bullet(depth: Int, text: String)
        case paragraph(String)
    }

    enum Platform {
        case iOS, android

        static var current: Platform { isAndroidBuild ? .android : .iOS }

        fileprivate var name: String {
            switch self {
            case .iOS: "iOS"
            case .android: "Android"
            }
        }
    }

    static func blocks(from markdown: String, for platform: Platform, includingPreamble: Bool) -> [Block] {
        var sections = sections(of: parse(markdown))
        if !includingPreamble, sections.count > 1, sections[0].isPreamble {
            sections.removeFirst()
        }
        sections.removeAll { section in
            let names = section.platformNames
            return !names.isEmpty && !names.contains(platform.name)
        }
        let platformSections = sections.indices.filter { !sections[$0].platformNames.isEmpty }
        if platformSections.count == 1 {
            sections[platformSections[0]].blocks.removeFirst()
        }
        return sections.flatMap(\.blocks)
    }

    static func parse(_ markdown: String) -> [Block] {
        var blocks: [Block] = []
        var paragraph: [String] = []
        func endParagraph() {
            if !paragraph.isEmpty {
                blocks.append(.paragraph(paragraph.joined(separator: " ")))
                paragraph = []
            }
        }

        for line in markdown.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let indent = line.prefix(while: { $0 == " " }).count
            let content = line.dropFirst(indent)
            let hashes = content.prefix(while: { $0 == "#" }).count

            if content.isEmpty {
                endParagraph()
            } else if indent == 0, (1...6).contains(hashes), content.dropFirst(hashes).first == " " {
                endParagraph()
                blocks.append(.heading(level: hashes, text: trimmed(content.dropFirst(hashes))))
            } else if content.hasPrefix("- ") || content.hasPrefix("* ") {
                endParagraph()
                blocks.append(.bullet(depth: indent / 2, text: trimmed(content.dropFirst(2))))
            } else {
                paragraph.append(trimmed(content))
            }
        }
        endParagraph()
        return blocks
    }

    private struct Section {
        var blocks: [Block]

        var isPreamble: Bool { blocks.first?.headingLevel != 1 }

        var platformNames: Set<String> {
            guard case .heading(level: 1, let title) = blocks.first else { return [] }
            let words = Set(title.split(whereSeparator: { !$0.isLetter }).map(String.init))
            return words.intersection([Platform.iOS.name, Platform.android.name])
        }
    }

    private static func sections(of blocks: [Block]) -> [Section] {
        var sections: [Section] = []
        for block in blocks {
            if sections.isEmpty || block.headingLevel == 1 {
                sections.append(Section(blocks: [block]))
            } else {
                sections[sections.count - 1].blocks.append(block)
            }
        }
        return sections
    }

    private static func trimmed(_ text: Substring) -> String {
        text.trimmingCharacters(in: .whitespaces)
    }
}

extension ReleaseNotes.Block {
    var headingLevel: Int? {
        if case let .heading(level, _) = self { level } else { nil }
    }
}
