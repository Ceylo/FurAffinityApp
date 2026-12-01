//
//  WhatsNewView.swift
//  FurAffinity
//

import SwiftUI
import FAKit

struct WhatsNewView: View {
    let announcement: WhatsNew.Announcement
    let onContinue: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    Text("What's New in \(announcement.version)")
                        .font(.largeTitle)
                        .fontWeight(.bold)
                    ReleaseNotesView(blocks: announcement.blocks)
                    if let releaseURL = announcement.releaseURL {
                        Link("Full release notes", destination: releaseURL)
                    }
                }
                .padding(.horizontal, 28)
                .padding(.top, 40)
                .padding(.bottom, 24)
            }

            Button(action: onContinue) {
                Text("Continue")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .padding(.horizontal, 28)
            .padding(.vertical, 16)
        }
    }
}

extension View {
    func whatsNewSheet(model: Model) -> some View {
        let challenge = CloudflareChallengeCoordinator.shared
        return sheet(isPresented: Binding(
            get: { model.whatsNew != nil && !challenge.pending },
            set: { isPresented in
                if !isPresented && !challenge.pending {
                    model.dismissWhatsNew()
                }
            }
        )) {
            if let announcement = model.whatsNew {
                WhatsNewView(announcement: announcement, onContinue: { model.dismissWhatsNew() })
            }
        }
        .task { model.checkWhatsNew() }
    }
}

#if DEBUG
#Preview {
    WhatsNewView(
        announcement: WhatsNew.Announcement(
            version: "1.20",
            blocks: ReleaseNotes.blocks(from: ReleaseNotes.fixture_1_20, for: .current, includingPreamble: false),
            releaseURL: URL(string: "https://github.com/Ceylo/FurAffinityApp/releases/tag/1.20")
        ),
        onContinue: {}
    )
}
#endif
