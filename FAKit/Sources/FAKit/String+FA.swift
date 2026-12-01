//
//  String+FA.swift
//  
//
//  Created by Ceylo on 11/04/2022.
//

import Foundation

extension String {
    #if !os(Android)
    static private let cssInliner = CSSInliner()
    static private let imageInliner = ImageInliner()
    #endif

    /// Whether this `Cookie:` header carries a Cloudflare clearance.
    ///
    /// Splits on `;` and matches the cookie *name* exactly — a plain
    /// `contains("cf_clearance=")` would also accept `xcf_clearance=`.
    public var carriesCloudflareClearance: Bool {
        cookieValue(named: "cf_clearance") != nil
    }

    public func cookieValue(named name: String) -> String? {
        cookieValues(named: name).first
    }

    public func cookieValues(named name: String) -> [String] {
        split(separator: ";").compactMap { pair in
            let trimmed = pair.trimmingCharacters(in: .whitespaces)
            guard let separator = trimmed.firstIndex(of: "="),
                  trimmed[trimmed.startIndex..<separator] == name else { return nil }
            return String(trimmed[trimmed.index(after: separator)...])
        }
    }

    private var fixingLinks: String {
        self.replacingOccurrences(of: "href=\"/", with: "href=\"https://www.furaffinity.net/")
            .replacingOccurrences(of: "src=\"//", with: "src=\"https://")
            .replacingOccurrences(of: "src=\"/", with: "src=\"https://www.furaffinity.net/")
    }

    #if !os(Android)
    public func inliningCSS() async throws -> String {
        try await Self.cssInliner.inlineCSS(in: self)
    }

    public func inliningImages() async -> String {
        await Self.imageInliner.inlineImages(in: self)
    }
    #endif


    public var selfContainedFAHtmlSubmission: String {
        let htmlPrefix = """
        <!DOCTYPE html PUBLIC "-//W3C//DTD XHTML 1.0 Transitional//EN" "http://www.w3.org/TR/xhtml1/DTD/xhtml1-transitional.dtd">
        <html lang="en" class="no-js" xmlns="http://www.w3.org/1999/xhtml">
        <head>
            <meta charset="utf-8" />
            <meta name="viewport" content="width=device-width, initial-scale=1.0" />
            <link type="text/css" rel="stylesheet" href="/themes/beta/css/ui_theme_dark.css" />
        </head>
        <body data-static-path="/themes/beta" class="c-bodyColor">
            <div class="section-body">
                <div class="submission-description user-submitted-links">
        """
        let htmlSuffix = "</div></div></body></html>"
        return (htmlPrefix + self + htmlSuffix)
            .fixingLinks
    }
    
    public var selfContainedFAHtmlComment: String {
        """
<!DOCTYPE html PUBLIC "-//W3C//DTD XHTML 1.0 Transitional//EN" "http://www.w3.org/TR/xhtml1/DTD/xhtml1-transitional.dtd">
<html lang="en" class="no-js" xmlns="http://www.w3.org/1999/xhtml">
    <head>
        <meta charset="utf-8" />
        <link type="text/css" rel="stylesheet" href="/themes/beta/css/ui_theme_dark.css" />
    </head>
    <body class="c-bodyColor">\(self)</body>
</html>
""".fixingLinks
    }
    
    public var selfContainedFAHtmlUserDescription: String { selfContainedFAHtmlComment }
    
    #if !os(Android)
    func using(theme: FATheme) -> String {
        if theme == .light {
            return replacingOccurrences(of: "ui_theme_dark.css", with: "ui_theme_light.css")
        } else {
            return self
        }
    }
    #endif
}
