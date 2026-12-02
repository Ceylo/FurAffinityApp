//
//  SubmissionTextContent.swift
//  FurAffinity
//
//  Created by Ceylo on 21/06/2026.
//

import SwiftUI
import FAKit

/// Renders a text/story submission: a rendered cover page plus a button that
/// downloads the document and opens it in a native reading view. The downloaded
/// file URL is exposed to the parent (for Save/Share) via `documentFileUrl`.
struct SubmissionTextContent: View {
    // Not private: skipstone can't bridge a private @State/@Environment.
    @Environment(ErrorStorage.self) var errorStorage

    var title: String
    var textContent: FASubmission.TextContent
    var thumbnail: DynamicThumbnail?
    var thumbnailWidthOnHeightRatio: Float?
    var blockReasons: [FABlockReason]
    @Binding var documentFileUrl: URL?
    var downloadDocument: (_ url: URL) async throws -> Data

    @State var isDownloading = false
    @State var readerContent: StoryReaderView.Content?
    /// Extracted once, reused so re-opening doesn't re-download or re-parse.
    @State var loadedContent: StoryReaderView.Content?
    @State var isCoverRevealed = false

    #if os(Android)
    private static let glyphSize: CGFloat = 18 // Material 3's button icon
    #else
    private static let glyphSize: CGFloat = 17
    #endif

    private var isLocked: Bool { !blockReasons.isEmpty && !isCoverRevealed }

    private var coverUrl: URL {
        textContent.renderedPreviewUrl
    }

    var body: some View {
        VStack(spacing: 12) {
            SubmissionMainImage(
                widthOnHeightRatio: thumbnailWidthOnHeightRatio ?? 1,
                thumbnailImage: thumbnail,
                fullResolutionMediaUrl: coverUrl,
                allowZoomableSheet: false,
                fullResolutionMediaFileUrl: .constant(nil)
            )
            .blockedContent(blockReasons, revealable: true, onReveal: { isCoverRevealed = true })
            .overlay {
                if isDownloading {
                    ZStack {
                        Color.black.opacity(0.25)
                        ProgressView()
                            .controlSize(.large)
                            .tint(.white)
                    }
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                readStory()
            }
            .disabled(isDownloading)

            Button {
                readStory()
            } label: {
                HStack {
                    // Keep the leading glyph slot a fixed, text-matched size so the
                    // button height stays steady when the spinner replaces the icon.
                    Group {
                        if isDownloading {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: "book")
                                #if os(Android)
                                .resizable()
                                #endif
                        }
                    }
                    .frame(width: Self.glyphSize, height: Self.glyphSize)
                    Text(isDownloading ? "Downloading…" : "Read story")
                }
            }
            .controlSize(.large)
            .buttonStyle(.glassProminent)
            .disabled(isDownloading || isLocked)
            .padding(.horizontal, 10)
        }
        #if os(Android)
        .fullScreenCover(item: $readerContent) { content in
            StoryReaderView(title: title, content: content)
        }
        #else
        .sheet(item: $readerContent) { content in
            StoryReaderView(title: title, content: content)
        }
        #endif
    }

    private func readStory() {
        if let loadedContent {
            readerContent = loadedContent
            return
        }

        isDownloading = true
        Task {
            await storeLocalizedError(
                in: errorStorage,
                action: "Story Download",
                webBrowserURL: textContent.documentUrl
            ) {
                let data = try await downloadDocument(textContent.documentUrl)
                let fileUrl = FileManager.default.temporaryDirectory
                    .appendingPathComponent(textContent.documentUrl.lastPathComponent)
                try await Task.detached {
                    try data.write(to: fileUrl, options: .atomic)
                }.value
                documentFileUrl = fileUrl

                let content = await StoryReaderView.Content.load(data: data, documentUrl: fileUrl)
                loadedContent = content
                readerContent = content
            }
            isDownloading = false
        }
    }
}

#Preview {
    @Previewable
    @State var errorStorage = ErrorStorage()

    withAsync({ () -> FASubmission.TextContent in
        let submission = await FASubmission.demoText
        guard case let .text(text) = submission.content else {
            fatalError("demoText must be a text submission")
        }
        return text
    }) { text in
        SubmissionTextContent(
            title: "Prepared for the Fallout",
            textContent: text,
            thumbnail: nil,
            thumbnailWidthOnHeightRatio: nil,
            blockReasons: [],
            documentFileUrl: .constant(nil),
            downloadDocument: { try await OfflineFASession.default.file(at: $0) }
        )
        .environment(errorStorage)
    }
}
