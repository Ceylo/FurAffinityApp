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
            Text(failure.kind.title)
                .font(.headline)
            if let explanation = failure.kind.explanation {
                Text(explanation)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Text(failure.technicalSummary)
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)

            HStack {
                Button("Retry", action: retry)
                Button(showsDetails ? "Hide Details" : "Details") {
                    showsDetails.toggle()
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .padding(.top, 4)

            if showsDetails {
                ScrollView {
                    Text(failure.rawDescription)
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

    var title: LocalizedStringKey {
        switch self {
        case .cloudflareChallenge: "Blocked by Cloudflare"
        case .serverError: "FA's image server failed"
        case .httpStatus: "Image unavailable"
        case .timedOut: "Image took too long"
        case .offline: "No connection"
        case .undecodable: "Unreadable image"
        case .other: "Image failed to load"
        }
    }

    var explanation: LocalizedStringKey? {
        switch self {
        case .cloudflareChallenge:
            "furaffinity.net wants to check you're human, and the check wasn't completed. Retry to verify."
        case .serverError: "The server answered with an error. This is usually temporary."
        case .httpStatus: "The server refused this image."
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
        )
        failure.kind = kind
        failure.technicalSummary = summary
        return failure
    }

    static let previews: [Self] = [
        .preview(.cloudflareChallenge, summary: "HTTP 403 · cf-mitigated: challenge · t.furaffinity.net"),
        .preview(.serverError(status: 502), summary: "HTTP 502 Bad Gateway · t.furaffinity.net"),
        .preview(.httpStatus(403), summary: "HTTP 403 Forbidden · t.furaffinity.net"),
        .preview(.timedOut, summary: "NSURLErrorDomain -1001 · t.furaffinity.net"),
        .preview(.offline, summary: "NSURLErrorDomain -1009 · t.furaffinity.net"),
        .preview(.undecodable, summary: "Kingfisher processorError · t.furaffinity.net"),
        .preview(.other, summary: "NSURLErrorDomain -1011 · t.furaffinity.net"),
    ]
}

#Preview("All kinds") {
    ScrollView {
        VStack(spacing: 0) {
            ForEach(ImageLoadFailure.previews, id: \.technicalSummary) { failure in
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
        ),
        widthOnHeightRatio: 4 / 3,
        retry: {},
        showsDetails: true
    )
}
