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

    // Not private: skipstone bridges no private `@State`.
    @State var showsDetails = false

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
                Button(showsDetails ? "Hide Details" : "Details") {
                    showsDetails.toggle()
                }
                // A new button: the old one's release effect would play where the layout moved it from.
                .id(showsDetails)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .padding(.top, 4)

            if showsDetails {
                ScrollView {
                    Text(failure.details)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                        #if !os(Android)
                        .textSelection(.enabled)
                        #endif
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                }
                .frame(maxHeight: 120)
                .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            }
        }
        .multilineTextAlignment(.center)
        .padding()
        .frame(maxWidth: .infinity)
    }
}

extension ImageLoadFailure.Kind {
    var symbolName: String {
        #if os(Android)
        // The only two of these Skip maps to a Material icon.
        self == .cloudflareChallenge ? "lock" : "exclamationmark.triangle"
        #else
        switch self {
        case .cloudflareChallenge: "lock.shield"
        case .serverError: "exclamationmark.icloud"
        case .httpStatus: "nosign"
        case .timedOut: "clock.badge.exclamationmark"
        case .offline: "wifi.slash"
        case .undecodable: "photo.badge.exclamationmark"
        case .other: "exclamationmark.triangle"
        }
        #endif
    }

    var explanation: LocalizedStringKey? {
        switch self {
        case .cloudflareChallenge:
            "furaffinity.net wants to check you're human, and the check wasn't completed. Retry to verify."
        case .serverError: "FA's image server failed. This is usually temporary."
        case .httpStatus: "The server didn't return this image."
        case .timedOut: "furaffinity.net didn't respond in time."
        case .offline: "Check your internet connection."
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
        retry: {},
        showsDetails: true
    )
}
