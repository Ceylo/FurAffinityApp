//
//  BlockedContentOverlay.swift
//  FurAffinity
//
//  Created by Ceylo on 26/11/2026.
//

import SwiftUI
import FAKit

struct BlockedContentOverlay: ViewModifier {
    let reasons: [FABlockReason]
    let revealable: Bool
    let onReveal: () -> Void

    // Not private: skipstone can't bridge a private @State/@Environment.
    @State var isRevealed = false

    #if os(Android)
    // skip-ui maps no Material icon to `eye.slash`.
    private static let symbol = "lock"
    private static let coversContent = !AndroidAppInfo.supportsBlur
    #else
    private static let symbol = "eye.slash"
    private static let coversContent = false
    #endif

    private var isHidden: Bool { !reasons.isEmpty && !isRevealed }

    func body(content: Content) -> some View {
        content
            .blur(radius: isHidden ? 30 : 0)
            .clipped()
            .overlay {
                if isHidden {
                    ZStack {
                        if Self.coversContent { Color(white: 0.25) }
                        label
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        isRevealed = true
                        onReveal()
                    }
                    .allowsHitTesting(revealable)
                }
            }
    }

    private var label: some View {
        VStack(spacing: 6) {
            Image(systemName: Self.symbol)
                .font(.title2)
            ForEach(reasons.map { Self.description(of: $0) }, id: \.self) { line in
                Text(line)
                    .font(.subheadline)
                    .multilineTextAlignment(.center)
            }
            if revealable {
                Text("Tap to show")
                    .font(.caption)
            }
        }
        .foregroundStyle(.white)
        .padding(12)
        .background(Color.black.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
        .padding(10)
    }

    private static func description(of reason: FABlockReason) -> String {
        switch reason {
        case let .tags(tags): "Blocked tags: \(tags.joined(separator: ", "))"
        case .noTags: "No tags"
        case .user: "Blocked user"
        }
    }
}

extension View {
    func blockedContent(_ reasons: [FABlockReason], revealable: Bool, onReveal: @escaping () -> Void = {}) -> some View {
        modifier(BlockedContentOverlay(reasons: reasons, revealable: revealable, onReveal: onReveal))
    }
}
