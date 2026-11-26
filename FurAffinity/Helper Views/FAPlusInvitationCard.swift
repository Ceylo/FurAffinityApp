//
//  FAPlusInvitationCard.swift
//  FurAffinity
//
//  Created by Ceylo on 26/11/2026.
//

import SwiftUI

struct FAPlusInvitationCard: View {
    var overlay: FAPlusOverlay
    var onLearnMore: () -> Void
    var onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Group {
                switch overlay {
                case .invitation:
                    Text("Support Fur Affinity")
                        .font(.headline)
                case .thanks:
                    Text("Thanks for choosing to support Fur Affinity! You're the best ❤️")
                        .font(.subheadline)
                }
            }
            .padding(.trailing, 28)

            if overlay == .invitation {
                Text("This app doesn't show furaffinity.net's ads, and ads help pay for the site, which costs over $20,000 a month to run. An FA+ subscription funds Fur Affinity directly, and gives you ad-free browsing and other perks on the website.")
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)

                HStack {
                    Button("Learn about FA+", action: onLearnMore)
                        .buttonStyle(.glassProminent)
                    Button("Not now", action: onDismiss)
                        .buttonStyle(.glass)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: 500, alignment: .leading)
        .overlay(alignment: .topTrailing) {
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .foregroundStyle(.secondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
            .padding(4)
        }
        .floatingGlass(in: RoundedRectangle(cornerRadius: 20))
        #if !os(Android)
        .gesture(
            DragGesture().onEnded { value in
                if value.translation.height > 40 { onDismiss() }
            }
        )
        #endif
    }
}

#Preview("Invitation", traits: .sizeThatFitsLayout) {
    FAPlusInvitationCard(overlay: .invitation, onLearnMore: {}, onDismiss: {})
        .padding()
}

#Preview("Thanks", traits: .sizeThatFitsLayout) {
    FAPlusInvitationCard(overlay: .thanks, onLearnMore: {}, onDismiss: {})
        .padding()
}
