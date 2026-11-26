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

        static var current: Platform {
#if os(Android)
            .android
#else
            .iOS
#endif
        }

        fileprivate var name: String {
            switch self {
            case .iOS: "iOS"
            case .android: "Android"
            }
        }
    }

    static func blocks(from markdown: String, for platform: Platform, includingPreamble: Bool) -> [Block] {
        var sections = sections(of: parse(markdown))
        sections.removeAll { section in
            let names = section.platformNames
            return !names.isEmpty && !names.contains(platform.name)
        }
        if sections.count(where: { !$0.platformNames.isEmpty }) == 1,
           let index = sections.firstIndex(where: { !$0.platformNames.isEmpty }) {
            sections[index].blocks.removeFirst()
        }
        if !includingPreamble, sections.first?.isPreamble == true {
            sections.removeFirst()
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

        var isPreamble: Bool {
            guard case .heading(level: 1, _) = blocks.first else { return true }
            return false
        }

        var platformNames: Set<String> {
            guard case .heading(level: 1, let title) = blocks.first else { return [] }
            let words = Set(title.split(whereSeparator: { !$0.isLetter }).map(String.init))
            return words.intersection([Platform.iOS.name, Platform.android.name])
        }
    }

    private static func sections(of blocks: [Block]) -> [Section] {
        var sections: [Section] = []
        for block in blocks {
            if case .heading(level: 1, _) = block {
                sections.append(Section(blocks: [block]))
            } else if sections.isEmpty {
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
