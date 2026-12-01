//
//  ImageFetchResultTests.swift
//  FurAffinityUITests (Android)
//

import Foundation
import Testing
@testable import FurAffinityUI

struct ImageFetchResultTests {
    private func error(_ json: String) throws -> FAImageError {
        try JSONDecoder().decode(ImageFetchBridge.FetchResult.self, from: Data(json.utf8)).error
    }

    @Test func aStatusWins() throws {
        let json = #"{"attempts":5,"status":502,"failures":["HTTP 502 ray=abc conn=1 new=true"]}"#
        #expect(try error(json) == .httpStatus(502))
    }

    @Test func aSocketFailureIsTransport() throws {
        let failure = "java.net.SocketTimeoutException: timeout conn=1 new=true"
        let json = #"{"attempts":5,"failures":["\#(failure)"]}"#
        #expect(try error(json) == .transport(failure))
    }

    @Test func nothingKnownIsUnavailable() throws {
        #expect(try error(#"{"attempts":0,"failures":[]}"#) == .unavailable)
    }
}
