//
//  SubmissionsFeedActionView.swift
//  FurAffinity
//
//  Created by Ceylo on 15/01/2023.
//

import SwiftUI
import FAKit

struct SubmissionsFeedActionView: View {
    @Environment(Model.self) var model
    @Environment(ErrorStorage.self) var errorStorage
    @State var showNukeAlert = false

    /// Not a plain persisted binding: switching clears the feed and refetches.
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
                Text("Newest First").tag(FASubmissionsFeedOrder.newestFirst)
                Text("Oldest First").tag(FASubmissionsFeedOrder.oldestFirst)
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
