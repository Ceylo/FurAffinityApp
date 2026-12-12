//
//  HTTPCookie+Logging.swift
//  FAKit
//
//  Created by Ceylo on 29/05/2026.
//

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

extension HTTPCookie {
    var loggingDescription: String {
        var expiry = ""
        if name == "cf_clearance", let expiresDate {
            expiry = ", expires=\(expiresDate.ISO8601Format())"
        }
        return "[\(self.name)=\(self.value.prefix(8))…, domain=\(self.domain), path=\(self.path)\(expiry)]"
    }
}

extension Collection where Element == HTTPCookie {
    var loggingDescription: String {
        map(\.loggingDescription).joined(separator: ", ")
    }
}
