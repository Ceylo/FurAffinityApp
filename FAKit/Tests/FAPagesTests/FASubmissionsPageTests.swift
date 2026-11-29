//
//  FASubmissionsPageTests.swift
//
//
//  Created by Ceylo on 17/10/2021.
//

import Testing
import Foundation
@testable import FAPages

struct FASubmissionsPageTests {
    @Test
    func firstSubmissionsPage_72SubmissionsParsed() throws {
        let data = testData("www.furaffinity.net:msg:submissions-firstpage.html")
        let page = try FASubmissionsPage(data: data, url: FAURLs.latest72SubmissionsUrl)
        #expect(page.submissions.count == 72)

        let submission = FASubmissionsPage.Submission(
            sid: 60097041,
            url: URL(string: "https://www.furaffinity.net/view/60097041/")!,
            thumbnailUrl: URL(string: "https://t.furaffinity.net/60097041@400-1741112300.jpg")!,
            thumbnailWidthOnHeightRatio: 1.94175,
            title: "On The Wings of Light",
            author: "leilryu",
            displayAuthor: "leilryu",
            rating: .general
        )
        #expect(page.submissions[0] == submission)
    }

    @Test
    func submissionsPage_namesLoggedInUser() throws {
        let data = testData("www.furaffinity.net:msg:submissions-firstpage.html")
        let page = try FASubmissionsPage(data: data, url: FAURLs.latest72SubmissionsUrl)
        #expect(page.loggedInUser == FALoggedInUser(username: "furrycount", displayUsername: "Furrycount"))
    }

    @Test
    func loggedOutPage_hasNoLoggedInUser() throws {
        let data = testData("www.furaffinity.net:loggedout.html")
        let page = try FASubmissionsPage(data: data, url: FAURLs.latest72SubmissionsUrl)
        #expect(page.loggedInUser == nil)
        #expect(page.submissions.isEmpty)
    }

    @Test
    func firstSubmissionsPage_NextPageUrlParsed() throws {
        let data = testData("www.furaffinity.net:msg:submissions-firstpage.html")
        let page = try FASubmissionsPage(data: data, url: FAURLs.submissionsUrl)
        #expect(page.previousPageUrl == nil)
        #expect(page.nextPageUrl?.absoluteString == "https://www.furaffinity.net/msg/submissions/new~58873864@72/")
    }

    @Test
    func lastSubmissionsPage_PreviousPageUrlParsed() throws {
        let data = testData("www.furaffinity.net:msg:submissions-lastpage.html")
        let page = try FASubmissionsPage(data: data, url: FAURLs.submissionsUrl)
        #expect(page.nextPageUrl == nil)
        #expect(page.previousPageUrl?.absoluteString == "https://www.furaffinity.net/msg/submissions/new~57208617@72/")
    }

    @Test
    func middleSubmissionsPage_PreviousAndNextPageUrlsParsed() throws {
        let data = testData("www.furaffinity.net:msg:submissions-middlepage.html")
        let page = try FASubmissionsPage(data: data, url: FAURLs.submissionsUrl)
        #expect(page.nextPageUrl?.absoluteString == "https://www.furaffinity.net/msg/submissions/new~57208617@72/")
        #expect(page.previousPageUrl?.absoluteString == "https://www.furaffinity.net/msg/submissions/new~60097041@72/")
    }

    @Test
    func oldestFirstPage_ascendingWithNextPageUrl() throws {
        let data = testData("www.furaffinity.net:msg:submissions-oldfirstpage.html")
        let url = FAURLs.submissionsUrl(order: .oldestFirst, from: nil)
        let page = try FASubmissionsPage(data: data, url: url)
        let sids = page.submissions.compactMap { $0?.sid }
        #expect(sids.count == 72)
        #expect(sids == sids.sorted())
        #expect(sids.first == 65217484)
        #expect(page.previousPageUrl == nil)
        #expect(page.nextPageUrl?.absoluteString == "https://www.furaffinity.net/msg/submissions/old~65262325@72/")
    }

    @Test
    func ratingFromSubmissionFigureClass() {
        #expect(Rating(submissionFigureClass: "r-general t-image") == .general)
        #expect(Rating(submissionFigureClass: "r-mature t-image") == .mature)
        #expect(Rating(submissionFigureClass: "r-adult t-image") == .adult)
        #expect(Rating(submissionFigureClass: "t-image") == nil)
        #expect(Rating(submissionFigureClass: "") == nil)
    }
}
