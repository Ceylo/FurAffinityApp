//
//  ReleaseNotesView.swift
//  FurAffinity
//

import SwiftUI

struct ReleaseNotesView: View {
    let blocks: [ReleaseNotes.Block]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(blocks.indices, id: \.self) { index in
                row(blocks[index])
                    .padding(.top, index > 0 && blocks[index].headingLevel != nil ? 8 : 0)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func row(_ block: ReleaseNotes.Block) -> some View {
        switch block {
        case let .heading(level, text):
            Text(markdown: text)
                .font(level == 1 ? .title3 : .headline)
                .fontWeight(.bold)
        case let .bullet(depth, text):
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("•")
                Text(markdown: text)
            }
            .padding(.leading, CGFloat(depth) * 16)
        case let .paragraph(text):
            Text(markdown: text)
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
