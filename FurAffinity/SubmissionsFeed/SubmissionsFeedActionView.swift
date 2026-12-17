//
//  SubmissionsFeedActionView.swift
//  FurAffinity
//
//  Created by Ceylo on 15/01/2023.
//

import SwiftUI
import FAKit

struct SubmissionsFeedActionView: View {
    @Environment(Model.self) private var model
    @Environment(ErrorStorage.self) private var errorStorage
    @State private var showNukeAlert = false

    private var feedOrder: Binding<FASubmissionsFeedOrder> {
        Binding {
            model.feedOrder
        } set: { order in
            Task {
                await storeLocalizedError(
                    in: errorStorage, action: "Submissions Refresh", webBrowserURL: FAURLs.submissionsUrl
                ) {
                    try await model.setFeedOrder(order)
                }
            }
        }
    }
    
    var body: some View {
        Menu {
            Picker("Order", selection: feedOrder) {
                Label("Newest First", systemImage: "arrow.up").tag(FASubmissionsFeedOrder.newestFirst)
                Label("Oldest First", systemImage: "arrow.down").tag(FASubmissionsFeedOrder.oldestFirst)
            }
            Button(role: .destructive) {
                showNukeAlert = true
            } label: {
                Label("Nuke All Submissions", systemImage: "trash")
            }
        } label: {
            ActionControl()
                .opaque()
        }
        .nukeAlert("Submissions", "submission notifications", show: $showNukeAlert) {
            await model.nukeAllSubmissions()
        }
    }
}

#Preview {
    withAsync({ try await Model.demo }) {
        SubmissionsFeedActionView()
            .padding()
            .background(.yellow)
            .environment($0)
            .environment($0.errorStorage)
    }
}
