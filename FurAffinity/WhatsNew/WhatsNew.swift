//
//  WhatsNew.swift
//  FurAffinity
//

import Foundation
import Version

enum WhatsNew {
    static func versionToAnnounce(lastSeen: String?, current: String, usedBefore: Bool) -> String? {
        guard let currentVersion = Version(tolerant: current) else { return nil }
        guard let lastSeen else { return usedBefore ? current : nil }
        guard let lastSeenVersion = Version(tolerant: lastSeen) else { return nil }
        return lastSeenVersion < currentVersion ? current : nil
    }

    struct Announcement {
        let version: String
        let blocks: [ReleaseNotes.Block]
        let releaseURL: URL?
    }
}

extension WhatsNew.Announcement {
    init?(release: Release) {
        let blocks = ReleaseNotes.blocks(from: release.body ?? "", for: .current, includingPreamble: false)
        guard !blocks.isEmpty else { return nil }
        self.init(version: release.version.shortDescription, blocks: blocks, releaseURL: URL(string: release.html_url))
    }
}
