//
//  RemoteAnnouncementsView.swift
//  FurAffinity
//
//  Created by Ceylo on 01/12/2026.
//

import SwiftUI
import FAKit

struct RemoteAnnouncementsView: View {
    // Not private: skipstone can't bridge a private @State/@Environment.
    @Environment(Model.self) var model

    var body: some View {
        Group {
            if let announcements = model.announcements {
                AnnouncementsView(announcements: announcements) {
                    await model.markAllAnnouncementsRead()
                }
            } else {
                ProgressView()
            }
        }
        .refreshable(actionTitle: "Announcements Refresh", webBrowserURL: FAURLs.announcementsUrl) {
            try await model.fetchAnnouncements()
        }
        .task {
            guard model.announcements == nil else { return }
            await storeLocalizedError(in: model.errorStorage, action: "Announcements Fetch",
                                      webBrowserURL: FAURLs.announcementsUrl) {
                try await model.fetchAnnouncements()
            }
        }
    }
}

#Preview {
    NavigationStack {
        withAsync({ try await Model.demo }) {
            RemoteAnnouncementsView()
                .environment($0)
                .environment($0.errorStorage)
        }
    }
}
