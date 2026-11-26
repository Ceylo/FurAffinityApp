//
//  ImageLoadFailureTests.swift
//  FurAffinityTests
//

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Kingfisher
import Testing
#if FA_SKIP_MODULE
@testable import FurAffinityUI
#else
@testable import Fur_Affinity
#endif

struct ImageLoadFailureTests {
    private static let url = URL(string: "https://t.furaffinity.net/1@600-1.jpg")!

    private static func statusError(_ status: Int, headers: [String: String] = [:]) -> KingfisherError {
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: headers)!
        return .responseError(reason: .invalidHTTPStatusCode(response: response))
    }

    private static func urlError(_ code: Int) -> KingfisherError {
        .responseError(reason: .URLSessionError(error: NSError(domain: NSURLErrorDomain, code: code)))
    }

    @Test func a502IsAServerError() {
        let failure = ImageLoadFailure(Self.statusError(502), url: Self.url)!
        #expect(failure.kind == .serverError)
        #expect(failure.technicalSummary == "HTTP 502 Bad Gateway · t.furaffinity.net")
    }

    @Test func aChallenged403IsCloudflare() {
        let failure = ImageLoadFailure(Self.statusError(403, headers: ["cf-mitigated": "challenge"]), url: Self.url)!
        #expect(failure.kind == .cloudflareChallenge)
        #expect(failure.technicalSummary == "HTTP 403 · cf-mitigated: challenge · t.furaffinity.net")
    }

    @Test func aPlain403IsAnHTTPStatus() {
        let failure = ImageLoadFailure(Self.statusError(403), url: Self.url)!
        #expect(failure.kind == .httpStatus)
        #expect(failure.technicalSummary == "HTTP 403 Forbidden · t.furaffinity.net")
    }

    @Test func theHostFallsBackToTheResponse() {
        #expect(ImageLoadFailure(Self.statusError(502), url: nil)!.technicalSummary.hasSuffix("t.furaffinity.net"))
    }

    @Test func aTimeout() {
        let failure = ImageLoadFailure(Self.urlError(NSURLErrorTimedOut), url: Self.url)!
        #expect(failure.kind == .timedOut)
        #expect(failure.technicalSummary == "NSURLErrorDomain -1001 · t.furaffinity.net")
    }

    @Test func offline() {
        #expect(ImageLoadFailure(Self.urlError(NSURLErrorNotConnectedToInternet), url: Self.url)!.kind == .offline)
        #expect(ImageLoadFailure(Self.urlError(NSURLErrorNetworkConnectionLost), url: Self.url)!.kind == .offline)
    }

    @Test func anotherURLErrorKeepsItsCode() {
        let failure = ImageLoadFailure(Self.urlError(NSURLErrorBadServerResponse), url: Self.url)!
        #expect(failure.kind == .other)
        #expect(failure.technicalSummary == "NSURLErrorDomain -1011 · t.furaffinity.net")
    }

    @Test func aProcessorErrorIsUndecodable() {
        let error = KingfisherError.processorError(
            reason: .processingFailed(processor: DefaultImageProcessor.default, item: .data(Data()))
        )
        let failure = ImageLoadFailure(error, url: Self.url)!
        #expect(failure.kind == .undecodable)
        #expect(failure.technicalSummary == "Kingfisher processorError · t.furaffinity.net")
    }

    @Test func aDelegateCancelledStatusKeepsIt() {
        let response = HTTPURLResponse(url: Self.url, statusCode: 404, httpVersion: nil, headerFields: nil)!
        let failure = ImageLoadFailure(KingfisherError.responseError(reason: .cancelledByDelegate(response: response)), url: Self.url)
        #expect(failure?.kind == .httpStatus)
        #expect(failure?.technicalSummary == "HTTP 404 Not Found · t.furaffinity.net")
    }

    @Test func aCancelledLoadIsNoFailure() {
        #expect(ImageLoadFailure(KingfisherError.requestError(reason: .asyncTaskContextCancelled), url: Self.url) == nil)
        #expect(ImageLoadFailure(Self.urlError(NSURLErrorCancelled), url: Self.url) == nil)
    }

    @Test func theRawDescriptionIsKept() {
        let error = Self.urlError(NSURLErrorTimedOut)
        #expect(ImageLoadFailure(error, url: Self.url)!.rawDescription == error.localizedDescription)
    }

    // MARK: - Android's FAImageError

    private static func androidFailure(_ error: FAImageError) -> ImageLoadFailure {
        ImageLoadFailure(KingfisherError.responseError(reason: .URLSessionError(error: error)), url: url)!
    }

    @Test func androidChallenge() {
        let failure = Self.androidFailure(.challenged)
        #expect(failure.kind == .cloudflareChallenge)
        #expect(failure.technicalSummary == "cf-mitigated: challenge · t.furaffinity.net")
    }

    @Test func androidStatus() {
        #expect(Self.androidFailure(.httpStatus(503)).kind == .serverError)
        #expect(Self.androidFailure(.httpStatus(404)).kind == .httpStatus)
        #expect(Self.androidFailure(.httpStatus(502)).technicalSummary == "HTTP 502 Bad Gateway · t.furaffinity.net")
    }

    @Test func androidTransport() {
        let timeout = Self.androidFailure(.transport("java.net.SocketTimeoutException: timeout conn=12 new=true"))
        #expect(timeout.kind == .timedOut)
        #expect(timeout.technicalSummary == "SocketTimeoutException · t.furaffinity.net")
        let offline = Self.androidFailure(.transport("java.net.UnknownHostException: Unable to resolve host"))
        #expect(offline.kind == .offline)
        let unreachable = Self.androidFailure(.transport("java.net.SocketException: connect failed: ENETUNREACH (Network is unreachable)"))
        #expect(unreachable.kind == .offline)
        #expect(Self.androidFailure(.transport("java.io.IOException: unexpected end of stream")).kind == .other)
    }

    @Test func androidUnavailable() {
        #expect(Self.androidFailure(.unavailable).kind == .other)
    }
}
