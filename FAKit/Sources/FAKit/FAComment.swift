//
//  FAComment.swift
//  
//
//  Created by Ceylo on 16/04/2023.
//

import Foundation
import FAPages
import SwiftGraph
import OrderedCollections

public enum FACommentError: Error, Equatable {
    case orphanedComment(cid: Int)
}

public enum FAComment: Equatable, Sendable {
    case visible(FAVisibleComment)
    case hidden(FAHiddenComment)
}

public struct FAVisibleComment: Equatable, Sendable {
    public let cid: Int
    public let author: String
    public let displayAuthor: String
    public let datetime: String
    public let naturalDatetime: String
    public let message: AttributedString
    public let answers: [FAComment]
    
    public init(cid: Int, author: String, displayAuthor: String, datetime: String,
                naturalDatetime: String, message: AttributedString, answers: [FAComment]) {
        self.cid = cid
        self.author = author
        self.displayAuthor = displayAuthor
        self.datetime = datetime
        self.naturalDatetime = naturalDatetime
        self.message = message
        self.answers = answers
    }
}

public struct FAHiddenComment: Equatable, Sendable {
    public let cid: Int
    public let message: AttributedString
    public let answers: [FAComment]
    
    public init(cid: Int, message: AttributedString, answers: [FAComment]) {
        self.cid = cid
        self.message = message
        self.answers = answers
    }
}

extension FAComment {
    public var cid: Int {
        switch self {
        case let .visible(comment):
            comment.cid
        case let .hidden(comment):
            comment.cid
        }
    }
    
    public var message: AttributedString {
        switch self {
        case let .visible(comment):
            comment.message
        case let .hidden(comment):
            comment.message
        }
    }
    
    public var answers: [FAComment] {
        switch self {
        case let .visible(comment):
            comment.answers
        case let .hidden(comment):
            comment.answers
        }
    }
}

extension FAComment: Identifiable {
    public var id: Int { cid }
}

extension FAComment {
    init(_ comment: FAPageComment) async throws {
        let message = try await AttributedString.convertingFAHTMLComments([comment.htmlMessage])[0]
        self.init(comment, message: message)
    }

    init(_ comment: FAPageComment, message: AttributedString) {
        switch comment {
        case let .visible(comment):
            self = .visible(.init(
                cid: comment.cid,
                author: comment.author,
                displayAuthor: comment.displayAuthor,
                datetime: comment.datetime,
                naturalDatetime: comment.naturalDatetime,
                message: message,
                answers: []
            ))
        case let .hidden(comment):
            self = .hidden(.init(
                cid: comment.cid,
                message: message,
                answers: []
            ))
        }
    }
    
    func withAnswers(_ answers: [Self]) -> Self {
        switch self {
        case let .visible(comment):
            return .visible(.init(
                cid: comment.cid,
                author: comment.author,
                displayAuthor: comment.displayAuthor,
                datetime: comment.datetime,
                naturalDatetime: comment.naturalDatetime,
                message: comment.message,
                answers: answers
            ))
        case let .hidden(comment):
            return .hidden(.init(
                cid: comment.cid,
                message: comment.message,
                answers: answers
            ))
        }
    }
    
    static func childrenOf(cid: Int,
                           in graph: UnweightedGraph<Int>,
                           index: [Int: FAComment]) -> [FAComment] {
        graph.edgesForVertex(cid)!
            .filter { $0.u == graph.indexOfVertex(cid)! }
            .map { graph.vertexAtIndex($0.v) }
            .map { index[$0]!.withAnswers(childrenOf(cid: $0, in: graph, index: index)) }
    }
    
    static func buildCommentsTree(_ comments: [FAPageComment]) async throws -> [FAComment] {
        let graph = UnweightedGraph<Int>()
        var rootCommentIDs = [Int]()
        var lastCidAtIndentation = OrderedDictionary<Int, Int>()
        
        comments.forEach { _ = graph.addVertex($0.cid) }
        for comment in comments {
            lastCidAtIndentation[comment.indentation] = comment.cid
            lastCidAtIndentation.removeAll { (indentation: Int, cid: Int) in
                indentation > comment.indentation
            }
            
            if comment.indentation == 0 {
                rootCommentIDs.append(comment.cid)
            } else if let parentCid = lastCidAtIndentation.reversed().first(where: { (indentation: Int, cid: Int) in
                indentation < comment.indentation
            }) {
                graph.addEdge(from: parentCid.value, to: comment.cid, directed: true)
            } else {
                logger.error("\(String(describing: comment)) doesn't have any parent and is not a root")
                throw FACommentError.orphanedComment(cid: comment.cid)
            }
        }
        
        let messages = try await AttributedString.convertingFAHTMLComments(comments.map(\.htmlMessage))
        let converted = zip(comments, messages).map { FAComment($0, message: $1) }
        let index = Dictionary(uniqueKeysWithValues: zip(comments.map(\.cid), converted))
        return rootCommentIDs.map { cid in
            index[cid]!.withAnswers(childrenOf(cid: cid, in: graph, index: index))
        }
    }
}

extension Collection<FAComment> {
    public func recursiveFirst(where predicate: (FAComment) -> Bool) -> FAComment? {
        for comment in self {
            if predicate(comment) {
                return comment
            } else if let subcomment = comment.answers.recursiveFirst(where: predicate) {
                return subcomment
            }
        }
        
        return nil
    }
    
    public func recursiveForEach(_ closure: (FAComment) throws -> Void) rethrows {
        for comment in self {
            try closure(comment)
            try comment.answers.recursiveForEach(closure)
        }
    }
    
    public var recursiveCount: Int {
        var count = 0
        for comment in self {
            count += 1 + comment.answers.recursiveCount
        }
        return count
    }

    /// Path from a top-level comment down to and including the comment with `cid`
    /// (first element = top-level ancestor); nil if absent.
    public func recursivePath(toCid cid: Int) -> [FAComment]? {
        for comment in self {
            if comment.cid == cid { return [comment] }
            if let tail = comment.answers.recursivePath(toCid: cid) { return [comment] + tail }
        }
        return nil
    }
}
