//
//  FASubmission.swift
//  
//
//  Created by Ceylo on 21/11/2021.
//

import Foundation
import FAPages

public typealias Rating = FAPages.Rating
public typealias FABlockReason = FAPages.FABlockReason

public struct FASubmission: Equatable, Sendable {
    public typealias Metadata = FASubmissionPage.Metadata
    public typealias Content = FASubmissionPage.Content
    public typealias ImageContent = FASubmissionPage.ImageContent
    public typealias TextContent = FASubmissionPage.TextContent
    public typealias AudioContent = FASubmissionPage.AudioContent

    public let url: URL
    public let previewImageUrl: URL
    public let content: Content
    public let metadata: Metadata
    public var author: String { metadata.author }
    public var displayAuthor: String { metadata.displayAuthor }
    public var title: String { metadata.title }
    public var datetime: String { metadata.datetime }
    public var naturalDatetime: String { metadata.naturalDatetime }
    public let description: AttributedString
    public let isFavorite: Bool
    public var favoriteCount: Int {metadata.favoriteCount }
    public let favoriteUrl: URL
    public let comments: [FAComment]
    public let targetCommentId: Int?
    public let acceptsNewComments: Bool
    public let blockReasons: [FABlockReason]
    public var isBlocked: Bool { !blockReasons.isEmpty }
    
    public init(
        url: URL, previewImageUrl: URL,
        content: Content,
        metadata: Metadata,
        description: AttributedString,
        isFavorite: Bool,
        favoriteUrl: URL,
        comments: [FAComment],
        targetCommentId: Int?,
        acceptsNewComments: Bool,
        blockReasons: [FABlockReason] = []
    ) {
        self.url = url
        self.previewImageUrl = previewImageUrl
        self.content = content
        self.metadata = metadata
        self.description = description
        self.isFavorite = isFavorite
        self.favoriteUrl = favoriteUrl
        self.comments = comments
        self.targetCommentId = targetCommentId
        self.acceptsNewComments = acceptsNewComments
        self.blockReasons = blockReasons
    }
    
    public func togglingFavorite() -> FASubmission {
        .init(
            url: url,
            previewImageUrl: previewImageUrl,
            content: content,
            metadata: metadata.togglingFavorite(isFavorite),
            description: description,
            isFavorite: !isFavorite,
            favoriteUrl: favoriteUrl,
            comments: comments,
            targetCommentId: targetCommentId,
            acceptsNewComments: acceptsNewComments,
            blockReasons: blockReasons
        )
    }
}


extension FASubmission {
    public init(_ page: FASubmissionPage, url: URL) async throws {
        try self.init(
            url: url,
            previewImageUrl: page.previewImageUrl,
            content: page.content,
            metadata: page.metadata,
            description: await AttributedString(FAHTML: page.htmlDescription.selfContainedFAHtmlSubmission),
            isFavorite: page.isFavorite,
            favoriteUrl: page.favoriteUrl,
            comments: await FAComment.buildCommentsTree(page.comments),
            targetCommentId: page.targetCommentId,
            acceptsNewComments: page.acceptsNewComments,
            blockReasons: page.blockReasons
        )
    }
}
