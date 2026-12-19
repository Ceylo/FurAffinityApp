//
//  ImageLoadFailureView.swift
//  FurAffinity
//

import Kingfisher
import SwiftUI

struct ImageLoadFailureView: View {
    var failure: ImageLoadFailure
    var widthOnHeightRatio: Double
    var retry: () -> Void

    @State private var showsDetails: Bool

    init(
        failure: ImageLoadFailure,
        widthOnHeightRatio: Double,
        showsDetails: Bool = false,
        retry: @escaping () -> Void
    ) {
        self.failure = failure
        self.widthOnHeightRatio = widthOnHeightRatio
        self._showsDetails = State(initialValue: showsDetails)
        self.retry = retry
    }

    var body: some View {
        ZStack {
            Color.clear
                .aspectRatio(widthOnHeightRatio, contentMode: .fit)
            content
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var content: some View {
        VStack(spacing: 6) {
            Image(systemName: failure.kind.symbolName)
                .font(.title2)
                .foregroundStyle(.secondary)
            Text("Image loading failed")
                .font(.headline)
            if let explanation = failure.kind.explanation {
                Text(explanation)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Text(failure.summary)
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)

            HStack {
                Button("Retry", action: retry)
                Button("Details") { showsDetails = true }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .padding(.top, 4)
        }
        .multilineTextAlignment(.center)
        .padding()
        .frame(maxWidth: .infinity)
        .sheet(isPresented: $showsDetails) {
            detailsSheet
        }
    }

    private var detailsSheet: some View {
        NavigationStack {
            ScrollView {
                Text(failure.details)
                    .font(.callout.monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
            .navigationTitle("Details")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
    }
}

extension ImageLoadFailure.Kind {
    var symbolName: String {
        switch self {
        case .cloudflareChallenge: "lock.shield"
        case .serverError: "exclamationmark.icloud"
        case .httpStatus: "nosign"
        case .timedOut: "clock.badge.exclamationmark"
        case .offline: "wifi.slash"
        case .unreachable: "network.slash"
        case .undecodable: "photo.badge.exclamationmark"
        case .other: "exclamationmark.triangle"
        }
    }

    var explanation: LocalizedStringKey? {
        switch self {
        case .cloudflareChallenge:
            "furaffinity.net wants to check you're human, and the check wasn't completed. Retry to verify."
        case .serverError: "FA's image server failed. This is usually temporary."
        case .httpStatus: "The server didn't return this image."
        case .timedOut: "furaffinity.net didn't respond in time."
        case .offline: "Check your internet connection."
        case .unreachable: "Couldn't reach FA's server. Check your connection, or the server may be down."
        case .undecodable: "The downloaded data isn't a valid image."
        case .other: nil
        }
    }
}

private extension ImageLoadFailure {
    static func preview(_ kind: Kind, summary: String) -> Self {
        var failure = ImageLoadFailure(
            NSError(domain: NSURLErrorDomain, code: NSURLErrorUnknown),
            url: URL(string: "https://t.furaffinity.net/1@600-1.jpg")
        )!
        failure.kind = kind
        failure.summary = summary
        return failure
    }

    static let previews: [Self] = [
        .preview(.cloudflareChallenge, summary: "HTTP 403 · cf-mitigated: challenge · t.furaffinity.net"),
        .preview(.serverError, summary: "HTTP 502 Bad Gateway · t.furaffinity.net"),
        .preview(.httpStatus, summary: "HTTP 403 Forbidden · t.furaffinity.net"),
        .preview(.timedOut, summary: "t.furaffinity.net"),
        .preview(.offline, summary: "t.furaffinity.net"),
        .preview(.unreachable, summary: "t.furaffinity.net"),
        .preview(.undecodable, summary: "t.furaffinity.net"),
        .preview(.other, summary: "t.furaffinity.net"),
    ]
}

#Preview("All kinds") {
    ScrollView {
        VStack(spacing: 0) {
            ForEach(ImageLoadFailure.previews, id: \.kind) { failure in
                ImageLoadFailureView(failure: failure, widthOnHeightRatio: 4 / 3) {}
                Divider()
            }
        }
    }
}

#Preview("Details") {
    let timeout = NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut, userInfo: [
        NSLocalizedDescriptionKey: "The request timed out.",
        NSURLErrorFailingURLStringErrorKey: "https://t.furaffinity.net/1@600-1.jpg",
    ])
    ImageLoadFailureView(
        failure: ImageLoadFailure(
            KingfisherError.responseError(reason: .URLSessionError(error: timeout)),
            url: URL(string: "https://t.furaffinity.net/1@600-1.jpg")
        )!,
        widthOnHeightRatio: 4 / 3,
        showsDetails: true,
        retry: {}
    )
}
