//
//  FAPlusPageTests.swift
//  FAKit
//
//  Created by Ceylo on 26/11/2026.
//

import Testing
@testable import FAPages

struct FAPlusPageTests {
    @Test
    func inactivePage_parsedAsInactive() throws {
        let data = testData("www.furaffinity.net:plus:inactive.html")
        let page = try FAPlusPage(data: data, url: FAURLs.plusUrl)
        #expect(page.status == .inactive)
    }

    @Test
    func loggedOutPage_throws() {
        let data = testData("www.furaffinity.net:loggedout.html")
        #expect(throws: (any Error).self) {
            try FAPlusPage(data: data, url: FAURLs.plusUrl)
        }
    }
}
