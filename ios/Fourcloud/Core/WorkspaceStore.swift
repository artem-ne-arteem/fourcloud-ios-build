import Foundation
import Observation
import StoreKit

@MainActor @Observable
final class WorkspaceStore {
    enum Tab: String, Hashable { case chat, chains, models, history, profile }
    var tab: Tab = .chat
    private(set) var resumeChat: ChatSummary?
    private(set) var daily: DailyReservations?
    private(set) var directory: WorkspaceDirectory?
    private(set) var thread: ConversationContent?
    var account: Account?
    var selectedChat: String? { focus.id }
    var model: String {
        get {
            let preferred = UserDefaults.standard.string(forKey: "defaultModel")
            return conversationModels[selectedChat ?? ""] ?? catalog.first { $0.id == preferred }?.id ?? catalog.first?.id ?? ""
        }
        set { conversationModels[selectedChat ?? ""] = newValue.isEmpty ? nil : newValue }
    }
    var chatRouting: String {
        get { conversationRouting[selectedChat ?? ""] ?? UserDefaults.standard.string(forKey: "routerPriority") ?? "off" }
        set { conversationRouting[selectedChat ?? ""] = newValue }
    }
    var photoData: Data?
    var photoToken: UUID?
    func clearPhoto() { photoToken = nil; photoData = nil }

    var draft: String {
        get { drafts[selectedChat ?? ""] ?? "" }
        set { drafts[selectedChat ?? ""] = newValue.isEmpty ? nil : newValue }
    }
    var draftQuote: MessageQuote? {
        get { selectedChat.flatMap { conversationQuotes[$0] } }
        set { if let selectedChat { conversationQuotes[selectedChat] = newValue } }
    }
    var pendingQuote: MessageQuote?
    var chain = ChainDraft()
    var savedChains: [LocalChain] = []
    var favoriteModels: Set<String> = []
    var recentModels: [String] = []
    var routerPreferred: Set<String> = []
    var routerExcluded: Set<String> = []
    var route: StreamEvent?
    var completedChainNotice = 0
    var liveSteps: [Step] = []
    var pendingPrompt: String?
    var replacingMessage: String?
    var visibleRun: String?
    var issue: String?
    var signingIn = false
    var loading = false
    var loadingOlder = false
    var chatIssue: String?
    var running = false
    var activeChain = false
    var activePlan: [DraftStage] = []
    var consentPrompt = false
    var aiConsent = false
    var signedIn: Bool { api.token != nil }
    var catalog: [ModelChoice] { directory?.models ?? [] }
    var credits: Int? { directory?.fc ?? account?.fc }
    var chatReady: Bool { selectedChat == nil || thread?.id == selectedChat && chatIssue == nil }
    var showsLiveChat: Bool { running && !activeChain && selectedChat == streamChat && (streamChat != nil || focus.selection == streamSelection) }
    var timeline: [Step] { running && (streamChat == selectedChat || streamSelection == focus.selection) ? liveSteps : selectedRun?.steps ?? [] }
    var selectedRun: Run? {
        if let visibleRun, let match = thread?.runs.first(where: { $0.id == visibleRun }) { return match }
        return thread?.runs.first { ($0.plannedModels?.count ?? $0.steps.count) > 1 || $0.status != "completed" }
    }

    var shortcuts: [String] = []
    var checkpoints: [AnswerVersion] = []
    var forkProgress: String?
    var forkError: String?
    var forkGroup: UUID?

    func saveVersion(_ message: Message) {
        guard let chat = selectedChat, message.role == "assistant", thread?.id == chat,
              !checkpoints.contains(where: { $0.source == chat && $0.text == message.text }) else { return }
        checkpoints.insert(AnswerVersion(source: chat, text: message.text, model: message.model), at: 0)
        persist()
    }

    func fork(_ source: Message, directions: [String], models: [String], limit: Int) {
        guard let chat = selectedChat, thread?.id == chat, signedIn, !running, !loading,
              directions.count == 2, models.count == 2, (2...120).contains(limit),
              models.allSatisfy({ id in catalog.contains { $0.id == id } }), allowAI() else { return }
        let client = api
        let group = UUID()
        forkGroup = group
        forkError = nil
        running = true
        activeChain = false
        streamChat = nil
        streamSelection = nil
        liveSteps = []
        saveVersion(source)
        task = Task {
            do {
                for index in 0..<2 {
                    try Task.checkCancellation()
                    guard client.token == api.token else { return }
                    let name = index == 0 ? "A" : "B"
                    forkProgress = name
                    let prompt = AnswerVersion.prompt(source.text, directions[index])
                    let request = RunRequest(text: prompt, model: models[index], chat: nil, reviewers: [],
                        requestId: UUID().uuidString.lowercased(), includeHistory: false,
                        budgetFc: AnswerVersion.split(limit)[index], chainName: name + " · " + String(directions[index].prefix(30)))
                    var result = ""
                    var target: String?
                    var actual = models[index]
                    var complete = false
                    var failureMessage: String?
                    var cost: Int?
                    try await client.run(request) { event in
                        switch event.type {
                        case "chat": target = event.id
                        case "step": actual = event.model ?? actual
                        case "delta": result += event.delta ?? ""
                        case "stepCompleted": cost = event.chargedFc
                        case "error": failureMessage = event.error
                        case "done": complete = event.status == "completed"
                        default: break
                        }
                    }
                    guard client.token == api.token else { return }
                    guard complete, let target, !result.isEmpty else {
                        forkError = failureMessage ?? String(localized: "Branch interrupted")
                        break
                    }
                    let version = AnswerVersion(source: chat, text: result, model: actual,
                                                target: target, group: group, label: name, cost: cost)
                    checkpoints.insert(version, at: 0)
                    persist()
                }
            } catch {
                if client.token == api.token && !Task.isCancelled { forkError = error.localizedDescription }
            }
            guard client.token == api.token else { return }
            forkProgress = nil
            running = false
            task = nil
            Task { await refresh() }
        }
    }

    private var api: FourcloudAPI
    private let browser = BrowserSignIn()
    private var task: Task<Void, Never>?
    private var focus = ConversationFocus()
    private var navigationTask: Task<Void, Never>?
    private var drafts: [String: String] = [:]
    private var conversationModels: [String: String] = [:]
    private var conversationRouting: [String: String] = [:]
    private var conversationQuotes: [String: MessageQuote] = [:]
    private var streamChat: String?
    private var streamSelection: UInt?
    private var userId: String?
    private var pendingDeepLink: String?

    init(api: FourcloudAPI? = nil) {
        self.api = api ?? FourcloudAPI(token: SecureSession.read())
    }

    func signIn() async {
        guard !signingIn else { return }
        signingIn = true
        issue = nil
        defer { signingIn = false }
        do {
            let session = try await browser.authenticate()
            try SecureSession.write(session.token)
            api = FourcloudAPI(token: session.token)
        } catch { failure(error) }
    }

    func bootstrap() async {
        guard signedIn else { return }
        if userId == nil {
            let openingToken = api.token
            let openingSelection = focus.selection
            let openingTab = tab
            await refreshAccount()
            guard api.token == openingToken, !Task.isCancelled else { return }
            if userId != nil { await refresh(); return }
            guard let id = account?.user.id else { return }
            userId = id
            let key = "fourcloud." + id
            aiConsent = UserDefaults.standard.bool(forKey: key + ".ai-consent")
            let storedChat = UserDefaults.standard.string(forKey: key + ".chat")
            let link = pendingDeepLink
            if let link { focus.select(link); thread = nil }
            else if focus.selection == openingSelection { focus.select(storedChat) }
            if let stored = try? WorkspaceDrafts.read(id) {
                var restored = stored.conversationDrafts ?? [:]
                if stored.conversationDrafts == nil, !stored.message.isEmpty { restored[storedChat ?? ""] = stored.message }
                drafts = restored.merging(drafts) { _, edited in edited }
                conversationModels = (stored.conversationModels ?? [:]).merging(conversationModels) { _, current in current }
                conversationRouting = (stored.conversationRouting ?? [:]).merging(conversationRouting) { _, current in current }
                conversationQuotes = (stored.conversationQuotes ?? [:]).merging(conversationQuotes) { _, current in current }
                shortcuts = stored.shortcuts ?? []
                checkpoints = stored.checkpoints ?? []
                chain = stored.chain
                savedChains = stored.saved
                favoriteModels = stored.favoriteModels ?? []
                recentModels = stored.recentModels ?? []
                routerPreferred = stored.routerPreferred ?? []
                routerExcluded = stored.routerExcluded ?? []
            }
            if link != nil { tab = .chat }
            else if tab == openingTab, selectedChat == storedChat {
                tab = UserDefaults.standard.string(forKey: key + ".tab").flatMap(Tab.init(rawValue:)) ?? .chat
                visibleRun = UserDefaults.standard.string(forKey: key + ".run")
            }
            pendingDeepLink = nil
        }
        await refresh()
    }

    func persist() {
        guard let userId else { return }
        let key = "fourcloud." + userId
        UserDefaults.standard.set(selectedChat, forKey: key + ".chat")
        UserDefaults.standard.set(visibleRun, forKey: key + ".run")
        UserDefaults.standard.set(tab.rawValue, forKey: key + ".tab")
        try? WorkspaceDrafts(message: "", chain: chain, saved: savedChains, conversationDrafts: drafts,
                             conversationModels: conversationModels, conversationRouting: conversationRouting, conversationQuotes: conversationQuotes,
                             favoriteModels: favoriteModels, recentModels: recentModels,
                             routerPreferred: routerPreferred, routerExcluded: routerExcluded, checkpoints: checkpoints, shortcuts: shortcuts).write(userId)
    }

    func refresh(preferThreadOnly: Bool = false) async {
        guard signedIn, !Task.isCancelled else { return }
        let ticket = focus.beginRequest()
        let threadOnly = preferThreadOnly && directory != nil && ticket.id != nil
        let client = api
        loading = true
        defer { if focus.isCurrent(ticket) { loading = false } }
        do {
            let fetched = try await client.workspace(ticket.id, threadOnly: threadOnly)
            guard !Task.isCancelled, client.token == api.token, focus.isCurrent(ticket) else { return }
            guard focus.accepts(ticket, responseID: fetched.conversationId) else { throw ServiceError.invalidResponse }
            resumeChat = fetched.resume
            daily = fetched.daily
            if !threadOnly {
                directory = WorkspaceDirectory(models: fetched.models, fc: fetched.fc,
                                               catalogUnavailable: fetched.catalogUnavailable, providerConfigured: fetched.providerConfigured)
            }
            if let id = ticket.id {
                thread = ConversationContent(id: id, title: fetched.conversationTitle,
                                             messages: fetched.messages, runs: fetched.runs, nextBefore: fetched.nextBefore)
                if conversationModels[id] == nil,
                   let priorModel = fetched.messages.reversed().compactMap(\.model).first,
                   catalog.contains(where: { $0.id == priorModel }) {
                    conversationModels[id] = priorModel
                }
            }
            chatIssue = nil
            if !threadOnly && !fetched.catalogUnavailable && !fetched.models.contains(where: { $0.id == model }) {
                let preferred = UserDefaults.standard.string(forKey: "defaultModel")
                model = fetched.models.first { $0.id == preferred }?.id ?? fetched.models.first?.id ?? ""
            }
        } catch {
            if !Task.isCancelled, client.token == api.token, focus.isCurrent(ticket) {
                if ticket.id != nil { chatIssue = error.localizedDescription }
                failure(error)
            }
        }
    }

    func olderMessages() async {
        guard let id = selectedChat, let before = thread?.nextBefore, !loadingOlder, !loading else { return }
        let selection = focus.selection
        let client = api
        loadingOlder = true
        defer { if selection == focus.selection { loadingOlder = false } }
        do {
            let page = try await client.older(id, before: before)
            guard selection == focus.selection, client.token == api.token, page.conversationId == thread?.id,
                  thread?.nextBefore == before else { return }
            thread?.messages.insert(contentsOf: page.messages, at: 0)
            thread?.nextBefore = page.nextBefore
        } catch { if selection == focus.selection && !Task.isCancelled { failure(error) } }
    }

    func today() async throws -> TodayReport {
        let client = api
        let report = try await client.today()
        guard client.token == api.token else { throw CancellationError() }
        return report
    }

    func history(archived: Bool, search: String, offset: Int) async throws -> HistoryPage {
        let client = api
        let page = try await client.history(archived: archived, search: search, offset: offset)
        guard client.token == api.token else { throw CancellationError() }
        return page
    }

    func removeChat(_ id: String) async throws {
        let client = api
        try await client.removeChat(id)
        guard client.token == api.token else { return }
        checkpoints.removeAll { $0.source == id || $0.target == id }
        drafts.removeValue(forKey: id)
        conversationModels.removeValue(forKey: id)
        conversationRouting.removeValue(forKey: id)
        conversationQuotes.removeValue(forKey: id)
        if selectedChat == id { select(nil, run: nil, tab: .history) }
        else { persist() }
    }

    func refreshAccount() async {
        guard signedIn else { return }
        let client = api
        do {
            let fetched = try await client.account()
            if client.token == api.token {
                account = fetched
                if let directory {
                    self.directory = WorkspaceDirectory(models: directory.models, fc: fetched.fc,
                                                        catalogUnavailable: directory.catalogUnavailable, providerConfigured: directory.providerConfigured)
                }
            }
        } catch {
            if client.token == api.token { failure(error) }
        }
    }

    func storeKitConfiguration() async throws -> StoreKitConfiguration {
        try await api.storeKitConfiguration()
    }

    func completeAppStorePurchase(_ result: VerificationResult<StoreKit.Transaction>) async throws {
        guard signedIn, case .verified(let transaction) = result, transaction.productType == .nonRenewable else {
            throw ServiceError.rejected(String(localized: "The App Store purchase could not be verified."))
        }
        let client = api
        try await client.verifyStoreKitTransaction(result.jwsRepresentation)
        await transaction.finish()
        if client.token == api.token { await refreshAccount() }
    }

    func watchStoreKitPurchases() async {
        for await result in StoreKit.Transaction.updates {
            if Task.isCancelled || !signedIn { break }
            // StoreKit retains unfinished purchases when delivery fails. The wallet offers a manual retry.
            try? await completeAppStorePurchase(result)
        }
    }

    func retryPendingStoreKitPurchases() async {
        guard let config = try? await storeKitConfiguration(), let account = config.accountToken else { return }
        for await result in StoreKit.Transaction.unfinished {
            if Task.isCancelled || !signedIn { break }
            guard case .verified(let transaction) = result, transaction.appAccountToken == account,
                  config.productIds.contains(transaction.productID) else { continue }
            try? await completeAppStorePurchase(result)
        }
    }

    func setConsent(_ value: Bool) {
        guard let userId else { return }
        aiConsent = value
        UserDefaults.standard.set(value, forKey: "fourcloud." + userId + ".ai-consent")
    }

    private func allowAI() -> Bool {
        if !aiConsent { consentPrompt = true }
        return aiConsent
    }

    func imageStudio() async throws -> ImageStudioSnapshot {
        try await api.imageStudio()
    }

    func imageStatus(_ id: UUID) async throws -> ImageStudioResult {
        try await api.imageStatus(id)
    }

    func createImage(_ input: ImageStudioRequest) async throws -> ImageStudioResult? {
        guard signedIn, allowAI() else { return nil }
        return try await api.createImage(input)
    }

    func open(_ id: String?) {
        select(id, run: nil, tab: .chat)
    }

    func showRun(_ id: String?, chat: String?) {
        select(chat, run: id, tab: .chains)
    }

    private func select(_ chat: String?, run: String?, tab: Tab) {
        clearPhoto()
        navigationTask?.cancel()
        issue = nil
        chatIssue = nil
        if selectedChat != chat { thread = nil }
        focus.select(chat)
        visibleRun = run
        self.tab = tab
        loadingOlder = false
        loading = true
        persist()
        navigationTask = Task { await refresh(preferThreadOnly: true) }
    }

    func deepLink(_ url: URL) {
        guard let id = ChatLink.conversation(url) else { return }
        if signedIn, userId != nil { open(id) }
        else { pendingDeepLink = id }
    }

    func changeChat(_ edit: ChatEdit) async throws {
        try await api.edit(edit)
        if edit.id == selectedChat { await refresh() }
    }

    func send(includeHistory: Bool, priority: String, preferred: String, limit: Int) {
        guard photoToken == nil, !photoBlocked else { return }
        var prompt = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if photoData != nil && prompt.isEmpty { prompt = String(localized: "Describe this photo") }
        let selected = catalog.contains(where: { $0.id == model }) ? model : preferred
        guard signedIn, chatReady, !loading, !prompt.isEmpty, !selected.isEmpty, !running, allowAI() else { return }
        let id = UUID().uuidString.lowercased()
        let quote = draftQuote
        let input = RunRequest(text: prompt, model: selected, chat: selectedChat, reviewers: [], requestId: id,
                               includeHistory: includeHistory, budgetFc: limit > 0 ? limit : nil,
                               routingPriority: priority == "off" ? nil : priority,
                               replyToId: quote?.id,
                               preferredModels: Array(routerPreferred.sorted().prefix(64)),
                               excludedModels: Array(routerExcluded.sorted().prefix(64)),
                               photo: photoData.map { "data:image/jpeg;base64," + $0.base64EncodedString() })
        clearPhoto()
        draft = ""
        draftQuote = nil
        execute(input, id: id, prompt: prompt, target: input.chat, chainRun: false, restoreOnFailure: true, quote: quote)
    }

    func startChain(stopAboveFc: Int? = nil) {
        let prompt = chain.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let ids = chain.stages.map(\.model)
        guard !prompt.isEmpty, !ids.isEmpty, ids.allSatisfy({ id in catalog.contains { $0.id == id } }), !running, allowAI() else { return }
        if chain.automatic && Set(ids).count != ids.count {
            issue = String(localized: "Choose different models for automatic chains.")
            return
        }
        let id = UUID().uuidString.lowercased()
        let name = chain.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let input = RunRequest(text: prompt, model: ids[0], chat: nil, reviewers: Array(ids.dropFirst()), requestId: id,
                               includeHistory: false, automatic: chain.automatic, budgetFc: chain.budget, stopAboveFc: stopAboveFc,
                               stages: chain.stages.map(\.settings), chainName: name.isEmpty ? nil : name)
        execute(input, id: id, prompt: prompt, target: nil, chainRun: true, restoreOnFailure: false)
        activePlan = chain.stages
    }

    func estimate(_ chain: ChainDraft) async throws -> ChainEstimate {
        try await api.estimate(chain)
    }

    func regenerate(includeHistory: Bool, limit: Int) {
        guard signedIn, chatReady, !loading, !running, !model.isEmpty, let chat = selectedChat,
              let messages = thread?.messages, messages.count >= 2,
              let answer = messages.last, answer.role == "assistant",
              let prompt = messages.dropLast().last, prompt.role == "user", allowAI() else { return }
        let id = UUID().uuidString.lowercased()
        let input = RunRequest(text: prompt.text, model: model, chat: chat, reviewers: [], requestId: id,
                               includeHistory: includeHistory, budgetFc: limit > 0 ? limit : nil, regenerateId: answer.id)
        saveVersion(answer)
        execute(input, id: id, prompt: nil, target: chat, chainRun: false, restoreOnFailure: false)
        replacingMessage = answer.id
    }

    func retry(_ run: Run, model: String, approvedFc: Int? = nil) {
        guard !running, !model.isEmpty, run.retryPosition != nil, allowAI() else { return }
        let input = RetryRequest(retryRunId: run.id, requestId: UUID().uuidString.lowercased(), retryModel: model, approvedFc: approvedFc)
        execute(input, id: run.id, prompt: nil, target: selectedChat, chainRun: true, restoreOnFailure: false)
        activePlan = (run.plannedModels ?? run.steps.map(\.model)).enumerated().map { index, id in
            let settings = run.stageSettings.flatMap { $0.indices.contains(index) ? $0[index] : nil } ?? StageSettings(role: "custom")
            return DraftStage(model: index == run.retryPosition ? model : id, settings: settings)
        }
        liveSteps = run.steps.filter { $0.status == "completed" }
    }

    func reconcile(_ run: String?) async {
        do {
            try await api.reconcile(run)
            await refresh()
            await refreshAccount()
        } catch { failure(error) }
    }

    func stop() { task?.cancel() }

    func signOut() async {
        task?.cancel()
        let client = api
        persist()
        clearSession()
        do { try await client.signOut() }
        catch {
            if !signedIn { issue = String(localized: "Signed out on this device. The server could not revoke the session.") }
        }
    }

    private func clearSession() {
        clearPhoto()
        task?.cancel()
        navigationTask?.cancel()
        focus.select(nil)
        SecureSession.clear()
        api = FourcloudAPI()
        userId = nil
        account = nil
        directory = nil
        resumeChat = nil
        daily = nil
        thread = nil
        drafts = [:]
        conversationModels = [:]
        conversationRouting = [:]
        conversationQuotes = [:]
        pendingQuote = nil
        chatIssue = nil
        streamChat = nil
        streamSelection = nil
        chain = ChainDraft()
        shortcuts = []
        checkpoints = []
        forkGroup = nil
        forkProgress = nil
        forkError = nil
        savedChains = []
        favoriteModels = []
        recentModels = []
        routerPreferred = []
        routerExcluded = []
        route = nil
        visibleRun = nil
        pendingPrompt = nil
        replacingMessage = nil
        liveSteps = []
        issue = nil
        running = false
        completedChainNotice = 0
        activeChain = false
        activePlan = []
        aiConsent = false
        consentPrompt = false
        loading = false
        tab = .chat
    }

    private func execute<Payload: Encodable>(_ input: Payload, id: String, prompt: String?, target: String?, chainRun: Bool, restoreOnFailure: Bool, quote: MessageQuote? = nil) {
        guard signedIn, !running else { return }
        issue = nil
        running = true
        activeChain = chainRun
        streamChat = target
        let origin = focus.selection
        streamSelection = origin
        visibleRun = id
        liveSteps = []
        pendingPrompt = chainRun ? nil : prompt
        pendingQuote = quote
        route = nil
        let client = api
        var persisted = false
        task = Task {
            do {
                try await client.run(input) { event in
                    guard client.token == api.token else { return }
                    switch event.type {
                    case "chat":
                        if let chat = event.id {
                            persisted = true
                            streamChat = chat
                            if target == nil && !chainRun, let request = input as? RunRequest {
                                conversationModels[chat] = request.model
                                conversationRouting[chat] = request.routingPriority ?? "off"
                            }
                            if target == nil, focus.followNewConversation(chat, from: origin) {
                                navigationTask?.cancel()
                                thread = nil
                                loading = false
                            }
                            persist()
                        }
                    case "route": route = event
                    case "step":
                        guard let position = event.position, let model = event.model else { return }
                        for index in liveSteps.indices { liveSteps[index].status = "completed" }
                        liveSteps.append(Step(position: position, model: model, status: "running",
                                              usage: Usage(reservedFc: event.reservedFc)))
                        recentModels.removeAll { $0 == model }
                        recentModels.insert(model, at: 0)
                        if recentModels.count > 30 { recentModels.removeLast() }
                    case "delta":
                        if let index = liveSteps.firstIndex(where: { $0.position == event.position }), let delta = event.delta {
                            liveSteps[index].output = (liveSteps[index].output ?? "") + delta
                        }
                    case "handoff":
                        if let index = liveSteps.firstIndex(where: { $0.position == event.position }), let model = event.model, let task = event.task {
                            liveSteps[index].handoff = Handoff(model: model, task: task)
                        }
                    case "stepCompleted":
                        if let index = liveSteps.firstIndex(where: { $0.position == event.position }) {
                            liveSteps[index].status = "completed"
                            liveSteps[index].usage?.chargedFc = event.chargedFc
                        }
                    case "error":
                        if streamChat == selectedChat || focus.selection == origin { issue = event.error }
                    case "done":
                        if let last = liveSteps.indices.last, let status = event.status { liveSteps[last].status = status }
                        if event.status == "completed" && chainRun { completedChainNotice += 1 }
                    default: break
                    }
                }
            } catch {
                if client.token == api.token {
                    if !persisted && restoreOnFailure && drafts[target ?? ""] == nil {
                        drafts[target ?? ""] = prompt
                        if selectedChat == target, focus.selection == streamSelection, photoData == nil, photoToken == nil,
                           let uri = (input as? RunRequest)?.photo, let encoded = uri.split(separator: ",").last {
                            photoData = Data(base64Encoded: String(encoded))
                        }
                    }
                    if !persisted && restoreOnFailure, let target, conversationQuotes[target] == nil { conversationQuotes[target] = quote }
                    if !Task.isCancelled { failure(error) }
                }
            }
            guard client.token == api.token else { return }
            if !Task.isCancelled {
                await refresh()
                running = false
            } else {
                running = false
                Task { await refresh() }
            }
            pendingPrompt = nil
            pendingQuote = nil
            replacingMessage = nil
            persist()
            task = nil
        }
    }

    func failure(_ error: Error) {
        if let service = error as? ServiceError, case .unauthorized = service { persist(); clearSession() }
        issue = error.localizedDescription
    }
}
