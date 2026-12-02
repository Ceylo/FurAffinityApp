//
//  SubmissionAudioContent.swift
//  FurAffinity
//
//  Created by Ceylo on 21/06/2026.
//

import FAKit
import SwiftUI

/// Renders an audio/music submission: the cover art plus an inline native player
/// that streams the mp3 progressively, with background/lock-screen playback driven
/// by `AudioPlaybackController`. In the background the mp3 is downloaded, and the
/// controller exposes its file URL (for Save/Share); playback does not wait on that
/// download.
struct SubmissionAudioContent: View {
    // Not private: skipstone can't bridge a private @State/@Environment.
    @Environment(ErrorStorage.self) var errorStorage
    @Environment(\.isPresented) var isPresented

    var audioContent: FASubmission.AudioContent
    var title: String
    var author: String
    var thumbnail: DynamicThumbnail?
    var thumbnailWidthOnHeightRatio: Float?
    var blockReasons: [FABlockReason]
    @Binding var controller: AudioPlaybackController?
    var downloadDocument: (_ url: URL) async throws -> Data

    var body: some View {
        VStack(spacing: 12) {
            SubmissionMainImage(
                widthOnHeightRatio: thumbnailWidthOnHeightRatio ?? 1,
                thumbnailImage: thumbnail,
                fullResolutionMediaUrl: audioContent.coverImageUrl,
                allowZoomableSheet: false,
                fullResolutionMediaFileUrl: .constant(nil)
            )
            .blockedContent(blockReasons, revealable: true)

            playerArea
                .padding(.horizontal, 10)
        }
        .task { await prepareController() }
        #if os(Android)
        // iOS stops on pop through deinit; Skip frees @State only once GC runs
        .onChange(of: isPresented) { _, presented in
            if !presented { controller?.tearDown() }
        }
        #endif
    }

    @ViewBuilder
    private var playerArea: some View {
        if let controller {
            AudioPlayerControls(controller: controller)
        } else {
            ProgressView()
        }
    }

    private func prepareController() async {
        guard controller == nil else { return }  // idempotent across recycle/reappear
        let controller = AudioPlaybackController(
            streamUrl: audioContent.streamUrl,
            title: title,
            author: author,
            coverImageUrl: blockReasons.isEmpty ? audioContent.coverImageUrl : nil,
            downloadUrl: audioContent.downloadUrl,
            downloadDocument: downloadDocument,
            errorStorage: errorStorage
        )
        self.controller = controller
        await controller.prepare()
        controller.startFileDownload()
    }
}

#Preview {
    @Previewable
    @State var errorStorage = ErrorStorage()
    @Previewable
    @State var controller: AudioPlaybackController?

    withAsync({ await FASubmission.demoAudio }) { submission in
        let audio: FASubmission.AudioContent = {
            guard case .audio(let audio) = submission.content else {
                fatalError("demoAudio must be an audio submission")
            }
            return audio
        }()
        return SubmissionAudioContent(
            audioContent: audio,
            title: submission.title,
            author: submission.author,
            thumbnail: nil,
            thumbnailWidthOnHeightRatio: nil,
            blockReasons: [],
            controller: $controller,
            downloadDocument: { try await OfflineFASession.default.file(at: $0) }
        )
        .environment(errorStorage)
    }
}
