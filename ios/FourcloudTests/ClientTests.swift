import XCTest
@testable import Fourcloud

final class ClientTests: XCTestCase {
    func testPhotoIsOptIn() throws {
        var request = RunRequest(text: "Read", model: "test", chat: nil, reviewers: [], requestId: "test")
        func body() throws -> [String: Any] {
            try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(request)) as? [String: Any])
        }
        XCTAssertNil(try body()["photo"])
        request.photo = "data:image/jpeg;base64,AAAA"
        XCTAssertEqual(try body()["photo"] as? String, request.photo)
    }
    func testSplitCapAndUnicodeContext() {
        for limit in 2...120 {
            let parts = AnswerVersion.split(limit)
            XCTAssertEqual(parts.reduce(0, +), limit)
            XCTAssertTrue(parts.allSatisfy { (1...60).contains($0) })
        }
        let prompt = AnswerVersion.prompt(String(repeating: "🌊", count: 5000), "Уточни")
        XCTAssertTrue(prompt.contains("Уточни"))
        XCTAssertFalse(AnswerVersion.prompt("@provider/model", "text").contains("@provider/"))
        XCTAssertLessThanOrEqual(prompt.utf16.count, 4000)
    }

    func testApprovalIsExplicit() throws {
        let step = Step(position: 1, model: "test", status: "failed", error: "FC_APPROVAL:32")
        XCTAssertEqual(step.approval, 32)
        let retry = RetryRequest(retryRunId: "run", requestId: "attempt", retryModel: "test", approvedFc: step.approval)
        let body = try JSONSerialization.jsonObject(with: JSONEncoder().encode(retry)) as? [String: Any]
        XCTAssertEqual(body?["approvedFc"] as? Int, 32)
    }
    func testWebsitePreviewsUseWebLinksOutsideCode() throws {
        let message = "[Docs](https://example.com/docs)\n\n```js\nfetch('https://hidden.example/data')\n```"
        XCTAssertEqual(ChatWebsite.sites(in: message).map(\.host), ["example.com"])
        XCTAssertNil(ChatWebsite(try XCTUnwrap(URL(string: "file:///test.txt"))))
        XCTAssertNil(ChatWebsite(try XCTUnwrap(URL(string: "https://user:password@example.com"))))
    }

    func testReplySendsTheSourceIdentifierAndDecodesSavedQuote() throws {
        var request = RunRequest(text: "Explain", model: "owner/model", chat: "A", reviewers: [],
                                 requestId: UUID().uuidString, includeHistory: false)
        request.replyToId = "original"
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(request)) as? [String: Any])
        XCTAssertEqual(body["replyToId"] as? String, "original")
        let payload = Data(#"{"id":"reply","role":"user","text":"Explain","quote":{"id":"original","role":"assistant","text":"Original","model":"owner/model"}}"#.utf8)
        let reply = try JSONDecoder().decode(Message.self, from: payload)
        XCTAssertEqual(reply.quote?.text, "Original")
    }

    func testHTMLReplyCreatesAFileAndPreservesNeighboringCode() {
        let input = "Готово\n```html demo.html\n<h1>Example</h1>\n```\n```swift\nlet answer = 1\n```"
        XCTAssertEqual(ReplyBlock.parse(input), [
            .prose("Готово"),
            .html(HTMLDocument(source: "<h1>Example</h1>", hint: "demo.html")),
            .code(language: "swift", source: "let answer = 1")
        ])
        let raw = "<!DOCTYPE html>\n<html><body>Hi</body></html>"
        XCTAssertEqual(ReplyBlock.parse(raw), [.html(HTMLDocument(source: raw))])
        XCTAssertEqual(HTMLDocument(source: "", hint: "../../bad.html").name, "index.html")
        XCTAssertEqual(ModelBadge.asset(for: "google/gemini-2.5/variant"), "ModelGemini")
        XCTAssertNil(ModelBadge.asset(for: "unknown/model"))
    }
    func testOpeningAThenBRejectsLateAAndIncorrectResponseID() {
        var focus = ConversationFocus()
        focus.select("A")
        let a = focus.beginRequest()
        focus.select("B")
        let b = focus.beginRequest()
        XCTAssertFalse(focus.accepts(a, responseID: "A"))
        XCTAssertFalse(focus.accepts(b, responseID: "A"))
        XCTAssertTrue(focus.accepts(b, responseID: "B"))
        focus.select("C")
        XCTAssertFalse(focus.accepts(b, responseID: "B"))
        focus.select("A")
        let reopened = focus.beginRequest()
        XCTAssertTrue(focus.accepts(reopened, responseID: "A"))
    }

    func testTruncatedHTMLRemainsAvailableAsSourceWithoutOfferingABlankPreview() {
        let incomplete = "<!doctype html>\n<html><head><style>body{background:#161521}"
        let blocks = ReplyBlock.parse("Начинаю\n```htm example.htm\n" + incomplete)
        guard case let .html(document)? = blocks.last else { return XCTFail("Missing HTML file") }
        XCTAssertEqual(document.name, "example.htm")
        XCTAssertEqual(document.source, incomplete)
        XCTAssertFalse(document.canPreview)
        XCTAssertEqual(ReplyBlock.parse(incomplete), [.html(HTMLDocument(source: incomplete))])
        XCTAssertFalse(HTMLDocument(source: "<script>document.body.innerText = 'x'").canPreview)
        XCTAssertTrue(HTMLDocument(source: "<h1>Example</h1>").canPreview)
        XCTAssertTrue(HTMLDocument(source: "<!doctype html><html><body>Hi</body></html>", fenceClosed: false).canPreview)
    }

    func testNewChatResponseDoesNotStealASelectionChangedDuringStreaming() {
        var focus = ConversationFocus()
        focus.select(nil)
        let newChat = focus.selection
        focus.select("B")
        XCTAssertFalse(focus.followNewConversation("C", from: newChat))
        XCTAssertEqual(focus.id, "B")
        focus.select(nil)
        let unchanged = focus.selection
        XCTAssertTrue(focus.followNewConversation("D", from: unchanged))
        XCTAssertEqual(focus.id, "D")
    }

    func testLegacyDraftDecodesAndDraftMapRemainsScoped() throws {
        let legacy = Data("{\"message\":\"draft A\",\"chain\":{\"name\":\"\",\"stages\":[],\"automatic\":false,\"budget\":60,\"prompt\":\"\"},\"saved\":[]}".utf8)
        let stored = try JSONDecoder().decode(WorkspaceDrafts.self, from: legacy)
        XCTAssertEqual(stored.message, "draft A")
        XCTAssertNil(stored.conversationDrafts)
        let scoped = WorkspaceDrafts(message: "", chain: stored.chain, saved: [], conversationDrafts: ["A": "draft A", "B": "draft B"])
        let restored = try JSONDecoder().decode(WorkspaceDrafts.self, from: JSONEncoder().encode(scoped))
        XCTAssertEqual(restored.conversationDrafts?["B"], "draft B")
        XCTAssertNil(restored.conversationDrafts?["C"])
    }
    func testNewRunSendsExplicitNullAndRetainsStageSettings() throws {
        let request = RunRequest(text: "Draft", model: "owner/model", chat: nil, reviewers: ["owner/b"],
                                 requestId: UUID().uuidString, includeHistory: false, budgetFc: 9,
                                 stages: [StageSettings(role: "review", context: "previous")])
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(request)) as? [String: Any])
        XCTAssertTrue(json["chat"] is NSNull)
        XCTAssertEqual(json["budgetFc"] as? Int, 9)
        XCTAssertEqual(json["includeHistory"] as? Bool, false)
        XCTAssertEqual((json["stages"] as? [[String: String]])?.first?["context"], "previous")
    }

    func testStreamDecodesReportedFC() throws {
        let payload = try JSONSerialization.data(withJSONObject: ["type": "stepCompleted", "position": 1, "chargedFc": 5])
        let event = try JSONDecoder().decode(StreamEvent.self, from: payload)
        XCTAssertEqual(event.type, "stepCompleted")
        XCTAssertEqual(event.position, 1)
        XCTAssertEqual(event.chargedFc, 5)
    }

    func testDeepLinkRejectsForeignOriginAndBadConversationId() throws {
        XCTAssertNil(ChatLink.conversation(try XCTUnwrap(URL(string: "https://example.com/workspace?chat=abc"))))
        XCTAssertNil(ChatLink.conversation(try XCTUnwrap(URL(string: "fourcloud://chat?id=a%2Fb"))))
        XCTAssertEqual(ChatLink.conversation(try XCTUnwrap(URL(string: "fourcloud://chat?id=abc_1"))), "abc_1")
        XCTAssertEqual(ChatLink.conversation(ChatLink.share("abc_1")), "abc_1")
    }

    func testLoginRejectsWrongState() throws {
        let login = try LoginChallenge()
        XCTAssertEqual(login.verifier.count, 43)
        XCTAssertEqual(login.challenge.count, 43)
        let code = String(repeating: "a", count: 43)
        let wrong = try XCTUnwrap(URL(string: "fourcloud://auth?state=wrong&code=" + code))
        let valid = try XCTUnwrap(URL(string: "fourcloud://auth?state=" + login.state + "&code=" + code))
        XCTAssertThrowsError(try login.code(from: wrong))
        XCTAssertEqual(try login.code(from: valid), code)
    }

    func testLimitsMatchServerUTF16WithoutSplittingEmoji() {
        XCTAssertEqual(boundedInput("ab👋c", limit: 3), "ab")
        XCTAssertEqual(boundedInput("ab👋c", limit: 4), "ab👋")
    }
}
