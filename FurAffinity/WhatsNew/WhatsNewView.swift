//
//  WhatsNewView.swift
//  FurAffinity
//

import SwiftUI

struct WhatsNewView: View {
    let version: String
    let notes: String
    let releaseURL: URL?
    let onContinue: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Text("What's New in \(version)")
                        .font(.largeTitle)
                        .fontWeight(.bold)
                    ReleaseNotesView(blocks: ReleaseNotes.blocks(
                        from: notes, for: .current, includingPreamble: false
                    ))
                    if let releaseURL {
                        Link("Full release notes", destination: releaseURL)
                    }
                }
                .padding()
                .padding(.top, 16)
            }

            Button(action: onContinue) {
                Text("Continue")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .padding()
        }
    }
}

extension View {
    func whatsNewSheet(model: Model, challengePending: Bool) -> some View {
        sheet(isPresented: Binding(
            get: { model.whatsNewRelease != nil && !challengePending },
            set: { isPresented in
                if !isPresented && !challengePending {
                    model.whatsNewRelease = nil
                }
            }
        )) {
            if let release = model.whatsNewRelease {
                WhatsNewView(
                    version: release.version.shortDescription,
                    notes: release.body,
                    releaseURL: URL(string: release.html_url),
                    onContinue: { model.whatsNewRelease = nil }
                )
            }
        }
        .task { model.checkWhatsNew() }
    }
}

#if DEBUG
#Preview {
    WhatsNewView(
        version: "1.20",
        notes: ReleaseNotes.fixture_1_20,
        releaseURL: URL(string: "https://github.com/Ceylo/FurAffinityApp/releases/tag/1.20"),
        onContinue: {}
    )
}
#endif
