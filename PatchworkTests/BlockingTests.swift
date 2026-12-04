// SPDX-License-Identifier: MPL-2.0
import XCTest
@testable import Patchwork

/// Blocking as values (web PR #494): what a hidden notice, reply and comment
/// decode to — the words gone, the id, author and place kept — what the
/// profile says about a block, the blocked list, and who is offered Block.
final class BlockingTests: XCTestCase {
    private func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try decoder().decode(type, from: Data(json.utf8))
    }

    // MARK: Hidden, and still in its place

    /// The server's shape for a notice by somebody the reader blocked: blank
    /// title, body and image, and who wrote it. The row keeps its id, its
    /// author and its reply count, so the board and the thread keep their shape.
    func testAHiddenNoticeKeepsItsIdAndAuthor() throws {
        let page = try decode(NoticePage.self, """
        {"items":[{"id":"n2","node_id":"p1","author_id":"u2","title":"","body":"","image_url":"","image_alt":"",
          "replies_open":false,"members_told":false,"created_at":"2026-11-28T10:00:00Z","updated_at":"2026-11-28T10:00:00Z",
          "author_username":"imani","author_display_name":"Imani Osei","reply_count":1,"hidden_by_block":true},
          {"id":"n1","author_id":"u1","title":"Kiln","author_username":"rowan","author_display_name":"Rowan Hale"}],
         "next_cursor":""}
        """)
        let hidden = page.items[0]
        XCTAssertTrue(hidden.hiddenByBlock)
        XCTAssertEqual(hidden.id, "n2")
        XCTAssertEqual(hidden.authorId, "u2")
        XCTAssertEqual(hidden.authorUsername, "imani")
        XCTAssertEqual(hidden.author, "Imani Osei")
        XCTAssertEqual(hidden.replyCount, 1, "other people's replies are still counted")
        XCTAssertEqual(hidden.title, "")
        XCTAssertNil(hidden.image)
        XCTAssertFalse(page.items[1].hiddenByBlock, "an absent mark is a notice shown whole")
    }

    func testAHiddenReplyKeepsItsIdAndAuthor() throws {
        let page = try decode(ReplyPage.self, """
        {"items":[{"id":"r2","notice_id":"n4","author_id":"u2","body":"","author_username":"imani",
          "author_display_name":"Imani Osei","hidden_by_block":true},
          {"id":"r3","notice_id":"n4","author_id":"me","body":"Mine","author_username":"samplereader"}],
         "next_cursor":""}
        """)
        XCTAssertEqual(page.items.map(\.id), ["r2", "r3"], "the hidden reply keeps its place in the thread")
        XCTAssertTrue(page.items[0].hiddenByBlock)
        XCTAssertEqual(page.items[0].authorId, "u2")
        XCTAssertEqual(page.items[0].author, "Imani Osei")
        XCTAssertEqual(page.items[0].body, "")
        XCTAssertFalse(page.items[1].hiddenByBlock)
    }

    /// A comment keeps its parent and its replies, and now names its
    /// author's username for the line's link.
    func testAHiddenCommentKeepsItsIdAuthorAndReplies() throws {
        let page = try decode(CommentPage.self, """
        {"items":[{"id":"c1","body":"","author_name":"Imani Osei","author_id":"u2","author_username":"imani",
          "hidden_by_block":true,"parent_id":null,
          "replies":[{"id":"c2","body":"Agreed.","author_name":"Rowan Hale","author_id":"u1","author_username":"rowan",
                      "hidden_by_block":false,"parent_id":"c1"}]}]}
        """)
        let comment = try XCTUnwrap(page.items?.first)
        XCTAssertTrue(comment.hidden)
        XCTAssertEqual(comment.id, "c1")
        XCTAssertEqual(comment.authorId, "u2")
        XCTAssertEqual(comment.authorUsername, "imani")
        XCTAssertEqual(comment.author, "Imani Osei")
        XCTAssertEqual(comment.replies?.map(\.id), ["c2"], "replies under a hidden comment are still there")
        XCTAssertFalse(comment.replies?.first?.hidden ?? true)
        XCTAssertEqual(comment.replies?.first?.parentId, "c1")
        let older = try decode(ProposalComment.self, #"{"id":"c9","body":"Hi"}"#)
        XCTAssertFalse(older.hidden, "a server from before blocking sends no mark")
        XCTAssertNil(older.authorUsername)
    }

    // MARK: The profile

    func testTheProfileSaysWhetherTheReaderBlockedThem() throws {
        let blocked = try decode(Person.self, #"{"id":"u2","username":"imani","display_name":"Imani Osei","blocked_by_viewer":true}"#)
        XCTAssertTrue(blocked.blockedByViewer)
        let not = try decode(Person.self, #"{"id":"u2","username":"imani","blocked_by_viewer":false}"#)
        XCTAssertFalse(not.blockedByViewer)
        let signedOut = try decode(Person.self, #"{"id":"u2","username":"imani"}"#)
        XCTAssertFalse(signedOut.blockedByViewer, "absent, as it is signed out, is not blocked")
    }

    // MARK: The list

    func testTheBlockedListDecodesNewestFirst() throws {
        let page = try decode(BlockedPage.self, """
        {"items":[{"user_id":"u2","username":"imani","display_name":"Imani Osei","avatar_url":"","blocked_at":"2026-12-04T09:30:00Z"},
                  {"user_id":"u3","username":"theo","display_name":"","avatar_url":"https://example.org/theo.png","blocked_at":"2026-11-02T09:30:00Z"}]}
        """)
        XCTAssertEqual(page.items.map(\.id), ["u2", "u3"], "kept in the server's order")
        XCTAssertEqual(page.items[0].name, "Imani Osei")
        XCTAssertEqual(page.items[0].initial, "I")
        XCTAssertNil(page.items[0].avatar, "an empty address is no avatar")
        XCTAssertEqual(page.items[1].name, "theo", "no display name falls back to the handle")
        XCTAssertEqual(page.items[1].avatar?.absoluteString, "https://example.org/theo.png")
        XCTAssertTrue(page.items[0].metaLine.hasPrefix("@imani · blocked "))
        XCTAssertTrue(page.items[0].metaLine.contains("2026"))
        XCTAssertTrue(try decode(BlockedPage.self, #"{"items":[]}"#).items.isEmpty)
        XCTAssertTrue(try decode(BlockedPage.self, "{}").items.isEmpty)
    }

    func testTheMetaLineWithoutADateIsTheHandle() {
        XCTAssertEqual(Blocking.meta(username: "imani", blockedAt: ""), "@imani")
    }

    // MARK: Who is offered Block

    func testBlockIsForSomebodyElsesWordsStillShown() {
        XCTAssertTrue(Blocking.canBlock(authorId: "u2", username: "imani", hidden: false, me: "me"))
        XCTAssertFalse(Blocking.canBlock(authorId: "u2", username: "imani", hidden: false, me: nil), "signed out")
        XCTAssertFalse(Blocking.canBlock(authorId: "me", username: "samplereader", hidden: false, me: "me"), "your own")
        XCTAssertFalse(Blocking.canBlock(authorId: "u2", username: "imani", hidden: true, me: "me"), "already hidden")
        XCTAssertFalse(Blocking.canBlock(authorId: "gone", username: "", hidden: false, me: "me"), "a deleted account")
        XCTAssertFalse(Blocking.canBlock(authorId: "", username: "imani", hidden: false, me: "me"), "no account to block")
    }

    // MARK: The words

    func testTheWordsNameThePerson() {
        XCTAssertEqual(Blocking.trigger("Imani Osei"), "Block Imani Osei")
        XCTAssertEqual(Blocking.question("Imani Osei"), "Block Imani Osei?")
        XCTAssertEqual(Blocking.hiddenLine("Imani Osei"), "Hidden. You blocked Imani Osei.")
        XCTAssertEqual(Blocking.done("Imani Osei"), "You blocked Imani Osei.")
        XCTAssertTrue(Blocking.whatItDoes("Imani").hasSuffix("Imani isn’t told."))
        XCTAssertEqual(Blocking.alsoReport("Imani"), "Also report Imani to this quilt’s stewards")
    }
}
