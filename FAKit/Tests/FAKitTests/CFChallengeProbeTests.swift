//
//  CFChallengeProbeTests.swift
//  FAKitTests
//
//  Created by Ceylo on 06/11/2026.
//

#if !os(Android)

import Testing
import Foundation
@testable import FAKit

struct CFChallengeProbeTests {
    @Test func decodesASample() throws {
        let json = """
        {"innerWidth":4,"innerHeight":1,"devicePixelRatio":3,"visibilityState":"hidden",\
        "hasFocus":false,"mainWidth":0,"mainHeight":69,"now":1234.5,"raf":0,"timers":12}
        """
        let sample = try #require(CFChallengeProbe.sample(fromEvaluated: json))
        #expect(sample.innerWidth == 4)
        #expect(sample.visibilityState == "hidden")
        #expect(!sample.hasFocus)
        #expect(sample.mainWidth == 0)
        #expect(sample.mainHeight == 69)
        #expect(sample.now == 1234.5)
        #expect(sample.raf == 0)
        #expect(sample.timers == 12)
    }

    @Test func decodesASampleWithoutMainContent() throws {
        let json = """
        {"innerWidth":390,"innerHeight":844,"devicePixelRatio":3,"visibilityState":"visible",\
        "hasFocus":true,"mainWidth":null,"mainHeight":null,"now":10,"raf":-1,"timers":-1}
        """
        let sample = try #require(CFChallengeProbe.sample(fromEvaluated: json))
        #expect(sample.mainWidth == nil)
        #expect(sample.raf == -1)
    }

    @Test func noSampleFromAMissingOrGarbledResult() {
        #expect(CFChallengeProbe.sample(fromEvaluated: nil) == nil)
        #expect(CFChallengeProbe.sample(fromEvaluated: "") == nil)
        #expect(CFChallengeProbe.sample(fromEvaluated: "{\"innerWidth\":") == nil)
        #expect(CFChallengeProbe.sample(fromEvaluated: "{\"innerWidth\":1}") == nil)
    }

    @MainActor @Test func responsePolicyIsWebKitsOwnWithoutAProbe() {
        let selector = NSSelectorFromString("webView:decidePolicyForNavigationResponse:decisionHandler:")
        #expect(!CFProbingNavigationDelegate(probe: nil).responds(to: selector))
        #expect(CFProbingNavigationDelegate(probe: CFChallengeProbe(label: "test")).responds(to: selector))
    }
}

#endif
