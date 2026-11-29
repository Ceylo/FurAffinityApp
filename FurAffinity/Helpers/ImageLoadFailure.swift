//
//  ImageLoadFailure.swift
//  FurAffinity
//

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import FAKit
import Kingfisher

/// Why `FAOkHttpDownloader` (Android) failed to fetch an image's bytes.
enum FAImageError: LocalizedError, Equatable {
    /// Cloudflare challenged the connection and no solve repaired it.
    case challenged
    case httpStatus(Int)
    /// A socket-level failure, as the Kotlin exception's text.
    case transport(String)
    /// No reason is known: the bridge itself failed.
    case unavailable

    var errorDescription: String? {
        switch self {
        case .challenged: "Image blocked by a Cloudflare challenge"
        case let .httpStatus(status): "Image request failed with HTTP \(status)"
        case let .transport(description): "Image request failed: \(description)"
        case .unavailable: "Image load failed"
        }
    }
}

struct ImageLoadFailure: Equatable {
    enum Kind: Equatable {
        case cloudflareChallenge
        /// 5xx, including Cloudflare's 52x.
        case serverError
        /// Any other non-2xx.
        case httpStatus
        case timedOut
        case offline
        case undecodable
        case other
    }

    var kind: Kind
    /// One line free of platform API names, e.g. "HTTP 502 Bad Gateway · t.furaffinity.net".
    var summary: String
    var details: String

    /// Nil for a cancelled load: a replaced load still reports, and it is no failure.
    init?(_ error: any Error, url: URL?) {
        if let error = error as? KingfisherError, error.isTaskCancelled { return nil }
        if case let .responseError(.URLSessionError(underlying))? = error as? KingfisherError,
           (underlying as NSError).domain == NSURLErrorDomain,
           (underlying as NSError).code == NSURLErrorCancelled {
            return nil
        }
        var host = url?.host
        let (kind, http, code): (Kind, String?, String?)

        switch error {
        case let error as KingfisherError:
            switch error {
            case let .responseError(.invalidHTTPStatusCode(response)),
                 let .responseError(.cancelledByDelegate(response as HTTPURLResponse)):
                host = host ?? response.url?.host
                (kind, http) = Self.classify(
                    status: response.statusCode,
                    challenged: response.isCloudflareChallenge
                )
                code = nil
            case let .responseError(.URLSessionError(underlying)):
                (kind, http, code) = Self.classify(underlying)
            case .processorError, .imageSettingError(.dataProviderError):
                (kind, http, code) = (.undecodable, nil, "Kingfisher \(Self.caseName(of: error))")
            default:
                (kind, http, code) = (.other, nil, "Kingfisher \(Self.caseName(of: error))")
            }
        default:
            (kind, http, code) = Self.classify(error)
        }

        self.kind = kind
        summary = [http, host].compactMap(\.self).joined(separator: " · ")
        details = [code, error.localizedDescription].compactMap(\.self).joined(separator: "\n")
    }

    private static func classify(status: Int, challenged: Bool) -> (Kind, String) {
        if challenged {
            return (.cloudflareChallenge, "HTTP \(status) · cf-mitigated: challenge")
        }
        let phrase = HTTPURLResponse.localizedString(forStatusCode: status).capitalized
        let facts = "HTTP \(status) \(phrase)"
        return ((500..<600).contains(status) ? .serverError : .httpStatus, facts)
    }

    /// Anything that is not a `KingfisherError`, or what one wraps.
    private static func classify(_ error: any Error) -> (Kind, String?, String?) {
        switch error {
        case let error as FAImageError:
            switch error {
            case .challenged:
                return (.cloudflareChallenge, "cf-mitigated: challenge", nil)
            case let .httpStatus(status):
                let (kind, http) = classify(status: status, challenged: false)
                return (kind, http, nil)
            case let .transport(description):
                if description.contains("SocketTimeoutException") {
                    return (.timedOut, nil, description)
                }
                return (isUnreachableTransportMessage(description) ? .offline : .other, nil, description)
            case .unavailable:
                return (.other, nil, nil)
            }
        default:
            let error = error as NSError
            let code = "\(error.domain) \(error.code)"
            guard error.domain == NSURLErrorDomain else { return (.other, nil, code) }
            switch error.code {
            case NSURLErrorTimedOut:
                return (.timedOut, nil, code)
            case NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost,
                 NSURLErrorCannotConnectToHost, NSURLErrorCannotFindHost,
                 NSURLErrorDNSLookupFailed:
                return (.offline, nil, code)
            default:
                return (.other, nil, code)
            }
        }
    }

    private static func caseName(of error: KingfisherError) -> String {
        String(String(describing: error).prefix { $0 != "(" })
    }
}

func isUnreachableTransportMessage(_ message: String) -> Bool {
    ["UnknownHostException", "NoRouteToHostException", "ConnectException", "ENETUNREACH", "Network is unreachable"]
        .contains { message.contains($0) }
}
