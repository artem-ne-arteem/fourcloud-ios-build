import Foundation

enum ServiceError: LocalizedError {
    case unauthorized, notFound, invalidResponse, interrupted, rejected(String)
    var errorDescription: String? {
        switch self {
        case .unauthorized: return String(localized: "Please sign in again.")
        case .notFound: return String(localized: "This conversation is unavailable.")
        case .invalidResponse: return String(localized: "Fourcloud returned an invalid response.")
        case .interrupted: return String(localized: "Connection interrupted. Reopen the chat to see saved results.")
        case .rejected(let reason): return reason
        }
    }
}

struct FourcloudAPI {
    static let origin = URL(string: "https://fourcloud.vercel.app")!
    let token: String?
    let baseURL: URL
    let session: URLSession

    init(token: String? = nil, baseURL: URL = origin, session: URLSession? = nil) {
        self.token = token
        self.baseURL = baseURL
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = 100
        config.timeoutIntervalForResource = 320
        self.session = session ?? URLSession(configuration: config)
    }

    private func request(_ path: String, method: String = "GET", data: Data? = nil, query: [URLQueryItem] = []) throws -> URLRequest {
        guard var url = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else { throw ServiceError.invalidResponse }
        url.path = path
        url.queryItems = query.isEmpty ? nil : query
        guard let address = url.url else { throw ServiceError.invalidResponse }
        var request = URLRequest(url: address)
        request.httpMethod = method
        request.httpBody = data
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if data != nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        if let token { request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        return request
    }

    private func validate(_ response: URLResponse, data: Data? = nil) throws {
        guard let http = response as? HTTPURLResponse else { throw ServiceError.invalidResponse }
        if http.statusCode == 401 { throw ServiceError.unauthorized }
        if http.statusCode == 404 { throw ServiceError.notFound }
        guard (200..<300).contains(http.statusCode) else {
            struct Problem: Decodable { let error: String }
            if let data, let error = try? JSONDecoder().decode(Problem.self, from: data), error.error.count < 300 {
                throw ServiceError.rejected(error.error)
            }
            throw ServiceError.invalidResponse
        }
    }

    private func json<Value: Decodable>(_ request: URLRequest) async throws -> Value {
        let (data, response) = try await session.data(for: request)
        try validate(response, data: data)
        return try JSONDecoder().decode(Value.self, from: data)
    }

    func today() async throws -> TodayReport {
        let start = Calendar.current.startOfDay(for: Date())
        return try await json(request("/api/today", query: [URLQueryItem(name: "start", value: String(Int(start.timeIntervalSince1970)))]))
    }

    func workspace(_ chat: String? = nil, threadOnly: Bool = false) async throws -> Workspace {
        var query = [URLQueryItem(name: "directory", value: "false")]
        if threadOnly { query.append(URLQueryItem(name: "threadOnly", value: "true")) }
        if let chat { query.append(URLQueryItem(name: "chat", value: chat)) }
        return try await json(request("/api/workspace", query: query))
    }
    func history(archived: Bool, search: String, offset: Int) async throws -> HistoryPage {
        try await json(request("/api/mobile/history", query: [
            URLQueryItem(name: "archived", value: String(archived)),
            URLQueryItem(name: "q", value: search),
            URLQueryItem(name: "offset", value: String(offset))
        ]))
    }
    func older(_ chat: String, before: String) async throws -> MessagePage {
        try await json(request("/api/workspace", query: [
            URLQueryItem(name: "chat", value: chat), URLQueryItem(name: "before", value: before)
        ]))
    }
    func removeChat(_ chat: String) async throws {
        let (_, response) = try await session.data(for: request("/api/mobile/history", method: "DELETE", query: [
            URLQueryItem(name: "chat", value: chat)
        ]))
        try validate(response)
    }
    func account() async throws -> Account {
        try await json(request("/api/mobile/account"))
    }
    func imageStudio() async throws -> ImageStudioSnapshot {
        try await json(request("/api/images"))
    }

    func imageStatus(_ id: UUID) async throws -> ImageStudioResult {
        try await json(request("/api/images", query: [URLQueryItem(name: "job", value: id.uuidString.lowercased())]))
    }

    func createImage(_ input: ImageStudioRequest) async throws -> ImageStudioResult {
        try await json(request("/api/images", method: "POST", data: JSONEncoder().encode(input)))
    }
    func storeKitConfiguration() async throws -> StoreKitConfiguration {
        try await json(request("/api/mobile/storekit"))
    }
    func verifyStoreKitTransaction(_ receipt: String) async throws {
        let body = try JSONEncoder().encode(["signedTransaction": receipt])
        let _: Reply = try await json(request("/api/mobile/storekit", method: "POST", data: body))
    }
    func estimate(_ chain: ChainDraft) async throws -> ChainEstimate {
        let payload = ChainEstimateRequest(text: chain.prompt, modelIds: chain.stages.map(\.model),
                                           automatic: chain.automatic, stages: chain.stages.map(\.settings))
        return try await json(request("/api/chains/estimate", method: "POST", data: JSONEncoder().encode(payload)))
    }
    func edit(_ edit: ChatEdit) async throws {
        let _: Reply = try await json(request("/api/workspace", method: "PATCH", data: JSONEncoder().encode(edit)))
    }
    func signOut() async throws {
        let (_, response) = try await session.data(for: request("/api/mobile/session", method: "DELETE"))
        try validate(response)
    }
    func reconcile(_ run: String? = nil) async throws {
        let _: Reply = try await json(request("/api/credits/reconcile", method: "POST",
            query: run.map { [URLQueryItem(name: "run", value: $0)] } ?? []))
    }
    func exchange(code: String, verifier: String) async throws -> NativeSession {
        try await json(request("/api/mobile/session", method: "POST", data: JSONEncoder().encode(["code": code, "verifier": verifier])))
    }

    func run<Payload: Encodable>(_ payload: Payload, receive: (StreamEvent) -> Void) async throws {
        var request = try request("/api/chat", method: "POST", data: JSONEncoder().encode(payload))
        if (payload as? RunRequest)?.photo != nil {
            request.setValue("1", forHTTPHeaderField: "X-Fourcloud-Photo")
        }
        request.setValue("application/x-ndjson", forHTTPHeaderField: "Accept")
        request.setValue("ios", forHTTPHeaderField: "X-Fourcloud-Client")
        let (bytes, response) = try await session.bytes(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            var body = Data()
            for try await byte in bytes {
                if body.count >= 4096 { break }
                body.append(byte)
            }
            try validate(response, data: body)
        } else { try validate(response) }
        let decoder = JSONDecoder()
        for try await line in bytes.lines where !line.isEmpty {
            try Task.checkCancellation()
            let event = try decoder.decode(StreamEvent.self, from: Data(line.utf8))
            receive(event)
            if event.type == "done" { return }
        }
        throw ServiceError.interrupted
    }
}
