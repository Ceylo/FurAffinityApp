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
    // Not private: skipstone can't bridge a private @State/@Environment.
    @State var loadFailed = false

    var body: some View {
        Group {
            if let announcements = model.announcements {
                AnnouncementsView(announcements: announcements) {
                    await model.markAllAnnouncementsRead()
                }
            } else if loadFailed {
                ScrollView {
                    Text("Announcements could not be loaded. You may pull to refresh.")
                        .multilineTextAlignment(.center)
                        .foregroundColor(.secondary)
                        .padding()
                }
            } else {
                ProgressView()
            }
        }
        .refreshable(actionTitle: "Announcements Refresh", webBrowserURL: FAURLs.announcementsUrl) {
            try await model.fetchAnnouncements()
        }
        .task {
            guard model.announcements?.unreadCount != model.announcementsSummary?.unreadCount
                    || model.announcements == nil else { return }
            await storeLocalizedError(in: model.errorStorage, action: "Announcements Fetch",
                                      webBrowserURL: FAURLs.announcementsUrl) {
                try await model.fetchAnnouncements()
            } onFailure: {
                loadFailed = true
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
