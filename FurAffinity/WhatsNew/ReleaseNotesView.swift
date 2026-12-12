//
//  ReleaseNotesView.swift
//  FurAffinity
//

import SwiftUI

struct ReleaseNotesView: View {
    let blocks: [ReleaseNotes.Block]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(blocks.indices, id: \.self) { index in
                row(blocks[index])
                    .padding(.top, index > 0 && blocks[index].headingLevel != nil ? 16 : 0)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func row(_ block: ReleaseNotes.Block) -> some View {
        switch block {
        case let .heading(level, text):
            Text(markdown: text)
                .font(level == 1 ? .title2 : .title3)
                .fontWeight(.bold)
        case let .bullet(depth, text):
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("•")
                    .foregroundStyle(.secondary)
                Text(markdown: text)
                    .lineSpacing(3)
            }
            .padding(.leading, CGFloat(depth) * 20)
        case let .paragraph(text):
            Text(markdown: text)
                .lineSpacing(3)
        }
    }
}

#if DEBUG
#Preview {
    ScrollView {
        ReleaseNotesView(blocks: ReleaseNotes.blocks(
            from: ReleaseNotes.fixture_1_20, for: .android, includingPreamble: true
        ))
        .padding()
    }
}
#endif
