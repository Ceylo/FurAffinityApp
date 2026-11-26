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
    /// One line, e.g. "HTTP 502 Bad Gateway · t.furaffinity.net".
    var technicalSummary: String
    var rawDescription: String

    /// Nil for a cancelled load: a replaced load still reports, and it is no failure.
    init?(_ error: any Error, url: URL?) {
        if let error = error as? KingfisherError, error.isTaskCancelled { return nil }
        if case let .responseError(.URLSessionError(underlying))? = error as? KingfisherError,
           (underlying as NSError).domain == NSURLErrorDomain,
           (underlying as NSError).code == NSURLErrorCancelled {
            return nil
        }
        rawDescription = error.localizedDescription
        var host = url?.host
        let (kind, facts): (Kind, String)

        switch error {
        case let error as KingfisherError:
            switch error {
            case let .responseError(.invalidHTTPStatusCode(response)),
                 let .responseError(.cancelledByDelegate(response as HTTPURLResponse)):
                host = host ?? response.url?.host
                (kind, facts) = Self.classify(
                    status: response.statusCode,
                    challenged: response.isCloudflareChallenge
                )
            case let .responseError(.URLSessionError(underlying)):
                (kind, facts) = Self.classify(underlying)
            case .processorError, .imageSettingError(.dataProviderError):
                (kind, facts) = (.undecodable, "Kingfisher \(Self.caseName(of: error))")
            default:
                (kind, facts) = (.other, "Kingfisher \(Self.caseName(of: error))")
            }
        default:
            (kind, facts) = Self.classify(error)
        }

        self.kind = kind
        technicalSummary = [facts, host].compactMap(\.self).joined(separator: " · ")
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
    private static func classify(_ error: any Error) -> (Kind, String) {
        switch error {
        case let error as FAImageError:
            switch error {
            case .challenged:
                return (.cloudflareChallenge, "cf-mitigated: challenge")
            case let .httpStatus(status):
                return classify(status: status, challenged: false)
            case let .transport(description):
                // "java.net.SocketTimeoutException: timeout conn=12 new=true"
                let className = description.prefix { $0 != ":" && $0 != " " }
                let name = String(className.split(separator: ".").last ?? className[...])
                if description.contains("SocketTimeoutException") {
                    return (.timedOut, name)
                }
                return (isUnreachableTransportMessage(description) ? .offline : .other, name)
            case .unavailable:
                return (.other, "No response")
            }
        default:
            let error = error as NSError
            let facts = "\(error.domain) \(error.code)"
            guard error.domain == NSURLErrorDomain else { return (.other, facts) }
            switch error.code {
            case NSURLErrorTimedOut:
                return (.timedOut, facts)
            case NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost,
                 NSURLErrorCannotConnectToHost, NSURLErrorCannotFindHost,
                 NSURLErrorDNSLookupFailed:
                return (.offline, facts)
            default:
                return (.other, facts)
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
