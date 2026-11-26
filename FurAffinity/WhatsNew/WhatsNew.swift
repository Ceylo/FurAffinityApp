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
}
