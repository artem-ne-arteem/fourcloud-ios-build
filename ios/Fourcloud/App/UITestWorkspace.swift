#if DEBUG
import Foundation

enum UITestWorkspace {
    static func client() -> FourcloudAPI? {
        let arguments = ProcessInfo.processInfo.arguments
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [WorkspaceFixtureProtocol.self]
        let origin = URL(string: "https://fourcloud.invalid")!
        if arguments.contains("--ui-test-signed-out") {
            return FourcloudAPI(baseURL: origin, session: URLSession(configuration: config))
        }
        guard let id = ProcessInfo.processInfo.environment["FOURCLOUD_UI_FIXTURE_ID"] else { return nil }
        UserDefaults.standard.set(true, forKey: "fourcloud.fixture-" + id + ".ai-consent")
        return FourcloudAPI(token: "ui-test-session", baseURL: origin, session: URLSession(configuration: config))
    }
}

private final class WorkspaceFixtureProtocol: URLProtocol {
    private let fixtureID = ProcessInfo.processInfo.environment["FOURCLOUD_UI_FIXTURE_ID"] ?? "signed-out"
    private let models = [
        ["id": "test/model-one", "name": "Fixture Model One"],
        ["id": "test/model-two", "name": "Fixture Model Two"]
    ]

    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "fourcloud.invalid" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url else { return }
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let id = query.first { $0.name == "chat" }?.value
        switch (request.httpMethod, url.path) {
        case ("GET", "/api/mobile/account"):
            json(["user": ["id": "fixture-" + fixtureID, "name": "Workspace Tester"],
                  "fc": 100, "plans": [], "charges": [], "byModel": [], "byRun": []])
        case ("GET", "/api/mobile/history"):
            let items = ["A", "B", "C"].filter { $0 != "C" || !messages($0).isEmpty }.map {
                ["id": $0, "title": "Conversation " + $0, "preview": messages($0).last?["text"] ?? ""]
            }
            json(["items": items])
        case ("GET", "/api/workspace"):
            var result: [String: Any] = ["models": models, "conversations": [], "archivedConversations": [],
                "messages": id.map(messages) ?? [], "runs": [], "fc": 100,
                "catalogUnavailable": false, "providerConfigured": true]
            if let id { result["conversationId"] = id; result["conversationTitle"] = "Conversation " + id }
            json(result)
        case ("POST", "/api/chat"):
            guard let body = bodyData(), let values = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
                  let prompt = values["text"] as? String, let chosen = values["model"] as? String else {
                json(["error": "Invalid fixture request"], status: 400)
                return
            }
            let target = values["chat"] as? String ?? "C"
            let answer = prompt == "Build HTML" ? """
            ```html demo.html
            <!doctype html><html lang="en"><body><p id="result">Preview loaded</p>
            <button onclick="document.getElementById('result').textContent='Local script worked'">Test script</button>
            </body></html>
            ```
            """ : "Reply in " + target + ": " + prompt
            var saved = messages(target)
            saved.append(["id": UUID().uuidString, "text": prompt, "role": "user"])
            saved.append(["id": UUID().uuidString, "text": answer, "role": "assistant", "model": chosen])
            UserDefaults.standard.set(saved, forKey: key(target))
            let events: [[String: Any]] = [
                ["type": "chat", "id": target], ["type": "step", "position": 0, "model": chosen, "reservedFc": 0],
                ["type": "delta", "position": 0, "delta": answer], ["type": "stepCompleted", "position": 0, "chargedFc": 0],
                ["type": "done", "status": "completed"],
            ]
            var ndjson = Data()
            for event in events {
                if let data = try? JSONSerialization.data(withJSONObject: event) {
                    ndjson.append(data)
                    ndjson.append(10)
                }
            }
            respond(ndjson, type: "application/x-ndjson")
        default:
            json(["error": "Unexpected fixture route"], status: 404)
        }
    }

    private func key(_ chat: String) -> String { "fourcloud-ui-fixture." + fixtureID + "." + chat }

    private func messages(_ chat: String) -> [[String: String]] {
        if let saved = UserDefaults.standard.array(forKey: key(chat)) as? [[String: String]] { return saved }
        return chat == "C" ? [] : [["id": "first-" + chat, "text": "Original message in " + chat, "role": "user"]]
    }

    private func bodyData() -> Data? {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }
        var result = Data()
        let capacity = 4096
        var bytes = [UInt8](repeating: 0, count: capacity)
        var length = stream.read(&bytes, maxLength: capacity)
        while length > 0 {
            result.append(contentsOf: bytes.prefix(length))
            length = stream.read(&bytes, maxLength: capacity)
        }
        return result
    }

    private func json(_ data: [String: Any], status: Int = 200) {
        guard let bytes = try? JSONSerialization.data(withJSONObject: data) else { return }
        respond(bytes, type: "application/json", status: status)
    }

    private func respond(_ bytes: Data, type: String, status: Int = 200) {
        guard let url = request.url, let response = HTTPURLResponse(url: url, statusCode: status,
          httpVersion: "HTTP/1.1", headerFields: ["Content-Type": type]) else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: bytes)
        client?.urlProtocolDidFinishLoading(self)
    }
}
#endif
