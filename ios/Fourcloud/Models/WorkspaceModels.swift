import Foundation

func serverDate(_ value: String) -> Date? {
    (try? Date(value, strategy: .iso8601.time(includingFractionalSeconds: true))) ??
    (try? Date(value, strategy: .iso8601))
}

func boundedInput(_ text: String, limit: Int) -> String {
    var length = 0
    let prefix = text.prefix { character in
        length += String(character).utf16.count
        return length <= limit
    }
    return String(prefix)
}

struct ModelChoice: Codable, Identifiable, Hashable {
    struct Price: Codable, Hashable { let prompt: String; let completion: String }
    struct Description: Codable, Hashable { let en: String; let ru: String }
    let id: String
    let name: String
    var provider: String?
    var vision: Bool?
    var pricing: Price?
    var description: Description?
    var providerName: String { provider ?? id.split(separator: "/").first.map(String.init) ?? id }
}
struct ChatSummary: Codable, Identifiable {
    let id: String
    let title: String
    var pinnedAt: String?
    var archivedAt: String?
    var updatedAt: String?
    var preview: String?
}
struct Message: Codable, Identifiable {
    let id: String
    let role: String
    var text: String
    var model: String?
    var createdAt: String?
    var quote: MessageQuote?
}

struct MessageQuote: Codable, Identifiable, Equatable {
    let id: String
    let text: String
    let role: String
    let model: String?

    init(message: Message) {
        id = message.id
        text = boundedInput(message.text, limit: 800)
        role = message.role
        model = message.model
    }
}
struct HistoryPage: Codable { let items: [ChatSummary]; let nextOffset: Int? }
struct MessagePage: Codable { let conversationId: String; let messages: [Message]; let nextBefore: String? }
struct Usage: Codable { var chargedFc: Int?; var reservedFc: Int? }
struct Handoff: Codable { let model: String; let task: String }
struct Step: Codable, Identifiable {
    var id: Int { position }
    let position: Int
    var model: String
    var status: String
    var output: String?
    var error: String?
    var approval: Int? {
        guard let error, error.hasPrefix("FC_APPROVAL:") else { return nil }
        return Int(error.dropFirst("FC_APPROVAL:".count))
    }
    var usage: Usage?
    var handoff: Handoff?
    var startedAt: String?
    var finishedAt: String?
}
struct ExpenseLine: Codable, Identifiable {
    let model: String
    let position: Int
    let attempt: Int
    let reservedFc: Int
    let chargedFc: Int?
    let releasedFc: Int?
    var id: String { String(position) + "-" + String(attempt) }
}
struct DailyReservations: Codable { let used: Int; let limit: Int }
struct Run: Codable, Identifiable {
    var receipt: [ExpenseLine]?
    var startedAt: String?
    let id: String
    let status: String
    var steps: [Step]
    var retryPosition: Int?
    var retryExcludedModels: [String]?
    var spentFc: Int?
    var reservedFc: Int?
    var plannedModels: [String]?
    var stageSettings: [StageSettings]?
}
struct Workspace: Codable {
    var resume: ChatSummary?
    var daily: DailyReservations?
    let models: [ModelChoice]
    let conversations: [ChatSummary]
    let archivedConversations: [ChatSummary]
    let messages: [Message]
    let runs: [Run]
    let fc: Int
    let providerConfigured: Bool
    let catalogUnavailable: Bool
    var conversationId: String?
    var conversationTitle: String?
    var nextBefore: String?
}
struct WorkspaceDirectory {
    let models: [ModelChoice]
    let fc: Int
    let catalogUnavailable: Bool
    let providerConfigured: Bool
}
struct ConversationContent {
    let id: String
    let title: String?
    var messages: [Message]
    var runs: [Run]
    var nextBefore: String?
}
struct Account: Codable {
    struct User: Codable { let id: String; let name: String?; let email: String? }
    struct Plan: Codable, Identifiable { let id: String; let name: String; let grant: Int; let cap: Int; var priceKopecks: Int? }
    struct Charge: Codable, Identifiable {
        struct Detail: Codable { let model: String; let runId: String; let run: ChatPointer }
        struct ChatPointer: Codable { let conversationId: String }
        var id: String { stepId }
        let stepId: String
        let createdAt: String
        let chargedFc: Int?
        let reservedFc: Int
        let step: Detail
    }
    struct ModelTotal: Codable, Identifiable { let id: String; let fc: Int }
    struct RunTotal: Codable, Identifiable { let id: String; let title: String; let chat: String; let fc: Int }
    struct Grant: Codable, Identifiable { let id: String; let createdAt: String; let delta: Int }
    let user: User
    let fc: Int
    let activePlan: String?
    let paidThrough: String?
    let plans: [Plan]
    let charges: [Charge]
    let byModel: [ModelTotal]
    let byRun: [RunTotal]
    var grants: [Grant]?
}
struct NativeSession: Decodable { let token: String; let userId: String }
struct StoreKitConfiguration: Decodable {
    let available: Bool
    let accountToken: UUID?
    let productIds: [String]
    let periodDays: Int?
}
struct StageSettings: Codable, Equatable {
    var role = "draft"
    var instruction = ""
    var context = "all"
}
struct DraftStage: Codable, Identifiable, Equatable {
    var id = UUID()
    var model: String
    var settings: StageSettings
}
struct ChainDraft: Codable, Equatable {
    var name = ""
    var stages: [DraftStage] = []
    var automatic = false
    var budget = 60
    var prompt = ""
    var description: String?
}
struct ChainEstimate: Decodable {
    var supportsStopBudget: Bool?
    let ceilingFc: Int
    let firstStepOverLimit: Bool
}
struct ChainEstimateRequest: Encodable {
    let text: String
    let modelIds: [String]
    let automatic: Bool
    let stages: [StageSettings]
}
struct LocalChain: Codable, Identifiable, Equatable {
    let id: UUID
    let draft: ChainDraft
}

struct WorkspaceDrafts: Codable {
    let message: String
    let chain: ChainDraft
    let saved: [LocalChain]
    var conversationDrafts: [String: String]?
    var conversationModels: [String: String]?
    var conversationRouting: [String: String]?
    var conversationQuotes: [String: MessageQuote]?
    var favoriteModels: Set<String>?
    var recentModels: [String]?
    var routerPreferred: Set<String>?
    var routerExcluded: Set<String>?
    var checkpoints: [AnswerVersion]?
    var shortcuts: [String]?

    static func location(_ userId: String) throws -> URL {
        let directory = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                     appropriateFor: nil, create: true)
        var folder = directory.appendingPathComponent("FourcloudDrafts", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var attributes = URLResourceValues()
        attributes.isExcludedFromBackup = true
        try folder.setResourceValues(attributes)
        return folder.appendingPathComponent(userId + ".json", isDirectory: false)
    }

    static func read(_ userId: String) throws -> Self {
        try JSONDecoder().decode(Self.self, from: Data(contentsOf: location(userId)))
    }

    func write(_ userId: String) throws {
        try JSONEncoder().encode(self).write(to: Self.location(userId), options: [.atomic, .completeFileProtection])
    }
}
struct RunRequest: Encodable {
    let text: String
    let model: String
    let chat: String?
    let reviewers: [String]
    let requestId: String
    var includeHistory = true
    var automatic = false
    var budgetFc: Int?
    var stopAboveFc: Int?
    var stages: [StageSettings]?
    var routingPriority: String?
    var chainName: String?
    var regenerateId: String?
    var replyToId: String?
    var preferredModels: [String]?
    var excludedModels: [String]?
    var photo: String?
 
    // The existing API requires an explicit null when creating a conversation.
    enum CodingKeys: String, CodingKey {
        case text, model, chat, reviewers, requestId, includeHistory, automatic, budgetFc, stages, routingPriority, chainName, regenerateId
        case photo, preferredModels, excludedModels, replyToId, stopAboveFc
    }
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(text, forKey: .text)
        try container.encode(model, forKey: .model)
        try container.encode(chat, forKey: .chat)
        try container.encode(reviewers, forKey: .reviewers)
        try container.encode(requestId, forKey: .requestId)
        try container.encode(includeHistory, forKey: .includeHistory)
        try container.encode(automatic, forKey: .automatic)
        try container.encodeIfPresent(budgetFc, forKey: .budgetFc)
        try container.encodeIfPresent(stopAboveFc, forKey: .stopAboveFc)
        try container.encodeIfPresent(stages, forKey: .stages)
        try container.encodeIfPresent(routingPriority, forKey: .routingPriority)
        try container.encodeIfPresent(chainName, forKey: .chainName)
        try container.encodeIfPresent(regenerateId, forKey: .regenerateId)
        try container.encodeIfPresent(replyToId, forKey: .replyToId)
        try container.encodeIfPresent(preferredModels, forKey: .preferredModels)
        try container.encodeIfPresent(photo, forKey: .photo)
        try container.encodeIfPresent(excludedModels, forKey: .excludedModels)
    }
}
struct RetryRequest: Encodable { let retryRunId: String; let requestId: String; let retryModel: String; var approvedFc: Int? }
struct ChatEdit: Encodable { let id: String; var title: String?; var pinned: Bool?; var archived: Bool? }
struct Reply: Decodable {}
struct StreamEvent: Decodable {
    let type: String
    var id: String?
    var position: Int?
    var model: String?
    var delta: String?
    var error: String?
    var status: String?
    var reservedFc: Int?
    var task: String?
    var chargedFc: Int?
    var reason: String?
}
