import SwiftUI
import PhotosUI
import UIKit

struct ChatScreen: View {
    @Environment(WorkspaceStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var appearance
    @AppStorage("lessMotion") private var lessMotion = false
    @AppStorage("chatShowCost") private var showCost = true
    @AppStorage("chatMarkdown") private var renderMarkdown = true
    @AppStorage("includeHistory") private var includeHistory = true
    @AppStorage("defaultModel") private var preferred = ""
    @AppStorage("requestBudget") private var requestBudget = 0
    @AppStorage("compactChat") private var compact = false
    @State private var picked: PhotosPickerItem?
    @State private var todayOpen = false
    @State private var shortcutsOpen = false
    @State private var studio = false
    @State private var versions = false
    @State private var showChats = false
    @State private var showFind = false
    @State private var website: ChatWebsite?
    @State private var messageTarget: String?
    @State private var quote: Int?
    @State private var quoting = false
    @FocusState private var composing: Bool
    private var palette: SoftUI { SoftUI(appearance: appearance) }
    private var motion: Animation? { reduceMotion || lessMotion ? nil : SoftUI.motion }

    private var mention: String? {
        guard let last = store.draft.split(whereSeparator: \.isWhitespace).last, last.hasPrefix("@"),
              let end = store.draft.last, !end.isWhitespace else { return nil }
        return String(last.dropFirst())
    }

    var body: some View {
        @Bindable var store = store
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: compact ? 12 : 20) {
                    if store.loading && store.thread == nil { WorkspaceLoading(title: "Loading conversation") }
                    if let issue = store.chatIssue {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(issue).foregroundStyle(palette.error)
                            Button("Try again") { Task { await store.refresh() } }.buttonStyle(.bordered)
                        }
                    }
                    if !store.loading && store.chatIssue == nil && store.thread?.messages.isEmpty != false && !store.showsLiveChat {
                        if let recent = store.resumeChat, store.selectedChat == nil, store.draft.isEmpty, store.photoData == nil {
                            Button { store.open(recent.id) } label: {
                                VStack(alignment: .leading, spacing: 5) {
                                    Label("Resume work", systemImage: "arrow.uturn.right.circle").font(.subheadline.bold())
                                    Text(recent.title).font(.headline).foregroundStyle(palette.ink).lineLimit(1)
                                    if let preview = recent.preview { Text(preview).font(.subheadline).foregroundStyle(palette.muted).lineLimit(2) }
                                }.frame(maxWidth: .infinity, alignment: .leading).padding(14).plankton(18)
                            }.buttonStyle(WorkspacePressStyle())
                        }
                        ChatStart { prompt in
                            store.draft = prompt
                            composing = true
                        } openChains: { store.tab = .chains } openImages: { studio = true } openModels: { store.tab = .models } openToday: { todayOpen = true }
                    }
                    if store.thread?.nextBefore != nil {
                        Button("Load older messages") {
                            Task { await store.olderMessages() }
                        }.disabled(store.loadingOlder || store.loading)
                    }
                    ForEach(store.thread?.messages ?? []) { message in
                        if !store.showsLiveChat || store.replacingMessage != message.id {
                            MessageCard(text: message.text, sender: modelName(message.model), fromUser: message.role == "user",
                                        date: message.createdAt.flatMap(serverDate), renderMarkdown: renderMarkdown, modelID: message.model,
                                        edit: message.role == "user" ? { store.draft = message.text; composing = true } : nil,
                                        reply: { store.draftQuote = MessageQuote(message: message); store.persist(); composing = true },
                                        quote: message.quote, quoteAuthor: quoteAuthor(message.quote),
                                        locate: quoteLocator(message.quote),
                                        previewWebsite: { website = $0 }, original: message)
                            .id(message.id)
                        }
                    }
                    if store.showsLiveChat {
                        if let route = store.route {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    if let id = route.model { ModelBadge(modelID: id, size: 20) }
                                    Text(modelName(route.model))
                                }
                                Text(routingTitle(route.reason)).foregroundStyle(.secondary)
                            }.font(.caption)
                        }
                        if let prompt = store.pendingPrompt {
                            MessageCard(text: prompt, sender: "", fromUser: true, renderMarkdown: renderMarkdown,
                                        quote: store.pendingQuote, quoteAuthor: quoteAuthor(store.pendingQuote))
                        }
                        if store.liveSteps.isEmpty { WorkspaceLoading(title: "Waiting for a model") }
                        ForEach(store.liveSteps) { step in
                            if let text = step.output, !text.isEmpty {
                                MessageCard(text: text, sender: modelName(step.model), renderMarkdown: renderMarkdown, modelID: step.model)
                            }
                            else { WorkspaceLoading(title: "Generating a response") }
                        }
                    }
                    if let runs = store.thread?.runs, runs.contains(where: { $0.receipt?.isEmpty == false }) {
                        ChatExpenses(runs: runs)
                    }
                    ForEach(store.thread?.runs.filter { $0.steps.count > 1 || $0.status != "completed" } ?? []) { run in
                        Button {
                            store.showRun(run.id, chat: store.selectedChat)
                        } label: {
                            HStack {
                                Label("View chain results", systemImage: "point.3.connected.trianglepath.dotted")
                                Spacer()
                                if let cost = run.spentFc { Text(verbatim: "\(cost) FC").monospacedDigit() }
                                Image(systemName: "chevron.right")
                            }.font(.subheadline.weight(.medium)).padding(14).plankton(18)
                        }.buttonStyle(WorkspacePressStyle())
                    }
                    Color.clear.frame(height: 1).id("end")
                }
                .padding()
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: store.thread?.messages.last?.id) { _, last in
                if last != nil { withAnimation(motion) { scroll.scrollTo("end", anchor: .bottom) } }
            }
            .onChange(of: store.pendingPrompt) { _, prompt in
                if prompt != nil {
                    withAnimation(motion) { scroll.scrollTo("end", anchor: .bottom) }
                }
            }
            .onChange(of: composing) { _, active in
                if active { withAnimation(motion) { scroll.scrollTo("end", anchor: .bottom) } }
            }
            .onChange(of: messageTarget) { _, id in
                if let id { withAnimation(motion) { scroll.scrollTo(id, anchor: .center) }; messageTarget = nil }
            }
        }
        .background(Paper())
        .navigationTitle("Chat")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    composing = false
                    showChats = true
                } label: {
                    Image("BrandMark").resizable().scaledToFit().frame(width: 25, height: 25)
                }
                .accessibilityLabel("Open chats")
                .accessibilityIdentifier("chat-directory")
            }
            ToolbarItem(placement: .principal) {
                VStack(spacing: 2) {
                    if let title = store.thread?.title { Text(title).font(.headline).lineLimit(1) }
                    else { Text("Chat").font(.headline) }
                    modelMenu
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { store.open(nil) } label: { Label("New chat", systemImage: "square.and.pencil") }
                    .accessibilityIdentifier("chat-new")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Today", systemImage: "calendar") { todayOpen = true }
                    Button("My shortcuts", systemImage: "bookmark") { shortcutsOpen = true }
                    Button("Open history", systemImage: "clock") { store.tab = .history }
                    Button("Find in chat", systemImage: "magnifyingglass") { composing = false; showFind = true }
                        .disabled(store.thread?.messages.isEmpty != false)
                    if store.thread?.messages.last?.role == "assistant" {
                        Button("Regenerate", systemImage: "arrow.clockwise") {
                            store.regenerate(includeHistory: includeHistory, limit: requestBudget)
                        }.disabled(store.running || !store.chatReady || store.thread?.messages.dropLast().last?.text.hasPrefix("📷 ") == true)
                        Button("Continue answer", systemImage: "text.append") {
                            store.draft = String(localized: "Continue from your last response.")
                            composing = true
                        }
                    }
                    Button("Images", systemImage: "photo.on.rectangle") { studio = true }
                    Button("Saved versions", systemImage: "square.stack.3d.up") { versions = true }
                    if let id = store.selectedChat { ShareLink(item: ChatLink.share(id)) }
                } label: { Label("Chat actions", systemImage: "ellipsis.circle") }
            }
        }
        .sheet(isPresented: $todayOpen) { TodayScreen() }
        .sheet(isPresented: $shortcutsOpen) { PromptLibraryView(initial: store.draft) }
        .sheet(isPresented: $studio) {
            NavigationStack {
                ImageStudio().toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { studio = false } } }
            }
        }
        .sheet(isPresented: $versions) { AnswerLab() }
        .sheet(isPresented: $showChats) { NavigationStack { HistoryScreen(quickAccess: true) } }
        .sheet(isPresented: $showFind) {
            ConversationFind(messages: store.thread?.messages ?? []) { messageTarget = $0 }
        }
        .fullScreenCover(item: $website) { site in
            ChatSafariPreview(site: site) { website = nil }.ignoresSafeArea()
        }
        .refreshable { await store.refresh() }
        .onChange(of: store.model) { quote = nil; store.persist() }
        .onChange(of: store.chatRouting) { quote = nil; store.persist() }
        .onChange(of: store.selectedChat) { quote = nil }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                if let daily = store.daily, daily.used * 5 >= daily.limit * 4 {
                    Text("24h reservations including released FC · \(daily.used) / \(daily.limit)").font(.caption).foregroundStyle(palette.muted)
                }
                if store.photoToken != nil || store.photoData != nil { ChatPhotoRow() }
                if let quote = store.draftQuote {
                    ChatQuoteRow(excerpt: quote.text, author: quoteAuthor(quote), clear: {
                        store.draftQuote = nil
                        store.persist()
                    })
                }
                if let mention {
                    let choices = store.catalog.filter {
                        mention.isEmpty || $0.id.localizedCaseInsensitiveContains(mention) || $0.name.localizedCaseInsensitiveContains(mention)
                    }.prefix(4)
                    ForEach(choices) { model in
                        Button {
                            store.draft = String(store.draft.dropLast(mention.count + 1)) + "@" + model.id + " "
                            composing = true
                        } label: {
                            HStack {
                                ModelBadge(modelID: model.id)
                                VStack(alignment: .leading) {
                                    Text(model.name)
                                    Text("@" + model.id).font(.caption).foregroundStyle(.secondary)
                                }
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }.buttonStyle(.bordered)
                    }
                }
                if store.directory?.catalogUnavailable != false && !store.loading {
                    Button("Reload models") { Task { await store.bootstrap() } }.font(.footnote)
                }
                HStack(alignment: .bottom) {
                    TextField("Message Fourcloud", text: $store.draft,
                              prompt: Text("Message Fourcloud").foregroundColor(palette.muted), axis: .vertical)
                        .accessibilityIdentifier("chat-composer")
                        .lineLimit(1...5)
                        .fixedSize(horizontal: false, vertical: true)
                        .focused($composing)
                        .onChange(of: store.draft) { _, value in
                            quote = nil
                            if value.utf16.count > 4000 { store.draft = boundedInput(value, limit: 4000) }
                        }
                        .padding(9)
                    if store.showsLiveChat {
                        Button { store.stop() } label: { Image(systemName: "stop.fill") }
                            .accessibilityLabel("Stop")
                            .buttonStyle(ComposerActionStyle())
                    } else {
                        Button {
                            composing = false
                            store.send(includeHistory: includeHistory, priority: store.chatRouting, preferred: preferred, limit: requestBudget)
                        } label: { Image(systemName: "arrow.up") }
                            .accessibilityLabel("Send")
                            .accessibilityIdentifier("chat-send")
                            .buttonStyle(ComposerActionStyle())
                            .disabled(store.photoBlocked || store.photoToken != nil || (store.photoData == nil && store.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) ||
                                      store.catalog.isEmpty || store.directory?.providerConfigured != true || store.loading ||
                                      !store.chatReady || store.running)
                    }
                }
                HStack(alignment: .center) {
                    Button {
                        let needsSpace = store.draft.last.map { !$0.isWhitespace } ?? false
                        if mention == nil, store.draft.utf16.count < 3999 {
                            store.draft += needsSpace ? " @" : "@"
                        }
                        composing = true
                    } label: {
                        Image(systemName: "at").frame(minWidth: SoftUI.touch, minHeight: SoftUI.touch)
                    }.accessibilityLabel("Mention a model")
                        .disabled(store.running || store.catalog.isEmpty)
                    PhotosPicker(selection: $picked, matching: .images) {
                        Image(systemName: "photo.badge.plus").frame(width: 40, height: 44)
                    }
                    .accessibilityLabel("Attach photo")
                    .disabled(store.running || store.loading || store.photoToken != nil)
                    .onChange(of: picked) { _, value in
                        guard let value else { return }
                        picked = nil
                        quote = nil
                        store.loadPhoto(value)
                    }
                    Button { store.tab = .chains } label: { Label("Chains", systemImage: "point.3.connected.trianglepath.dotted").labelStyle(.iconOnly) }.frame(minWidth: 40, minHeight: 44)
                    Spacer()
                    if showCost && store.photoData == nil && store.draftQuote == nil && store.chatRouting == "off" && !store.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !store.running {
                        Button { Task { await estimateDraft() } } label: {
                            Image(systemName: "equal.circle").frame(minWidth: SoftUI.touch, minHeight: SoftUI.touch)
                        }.accessibilityLabel("Estimate FC").disabled(quoting || store.model.isEmpty)
                    }
                    if showCost {
                        if store.showsLiveChat, let usage = store.liveSteps.last?.usage {
                            if let charged = usage.chargedFc { Text("\(charged) FC charged").monospacedDigit() }
                            else if let reserved = usage.reservedFc { Text("\(reserved) FC reserved").monospacedDigit() }
                        } else {
                            Text(store.credits.map { String($0) + " FC" } ?? "— FC").monospacedDigit()
                        }
                    }
                }.font(.footnote).foregroundStyle(palette.muted)
                if store.photoData == nil, let quote { Text("Draft estimate \(quote) FC · excludes chat history").font(.caption).foregroundStyle(palette.muted) }
            }
            .padding(8)
            .plankton()
            .overlay { RoundedRectangle(cornerRadius: SoftUI.panelRadius).strokeBorder(composing ? palette.blueStrong : palette.border).allowsHitTesting(false) }
            .animation(motion, value: composing)
            .padding(.horizontal, 12).padding(.bottom, 6)
        }
    }

    private var modelMenu: some View {
        @Bindable var store = store
        return Menu {
            Picker("Model", selection: $store.model) {
                ForEach(store.catalog) { item in
                    Label { Text(item.name + (item.vision == true ? " 📷" : "")) } icon: { ModelBadge(modelID: item.id, size: 20) }.tag(item.id)
                }
            }
            Picker("Auto Router", selection: $store.chatRouting) {
                Text("Off").tag("off")
                Text("Quality").tag("quality")
                Text("Speed").tag("speed")
                Text("Economy").tag("economy")
            }
        } label: {
            HStack(spacing: 5) {
                if store.chatRouting == "off" {
                    if store.model.isEmpty { Image(systemName: "cpu") }
                    else { ModelBadge(modelID: store.model, size: 14) }
                    Text(modelName(store.model))
                } else {
                    Label("Auto Router", systemImage: "slider.horizontal.3")
                }
                Image(systemName: "chevron.down").font(.caption2.weight(.semibold))
            }
            .lineLimit(1)
            .font(.caption.weight(.medium))
            .padding(.horizontal, 7).padding(.vertical, 4)
            .foregroundStyle(palette.blueStrong)
        }
        .accessibilityIdentifier("chat-model-menu")
        .disabled(store.running || store.catalog.isEmpty)
    }

    private func estimateDraft() async {
        let text = store.draft
        let model = store.model
        let chat = store.selectedChat
        quoting = true
        defer { quoting = false }
        do {
            let estimate = try await store.estimate(ChainDraft(stages: [DraftStage(model: model, settings: StageSettings())], prompt: text))
            if text == store.draft && model == store.model && chat == store.selectedChat { quote = estimate.ceilingFc }
        } catch { store.failure(error) }
    }

    private func modelName(_ id: String?) -> String {
        store.catalog.first(where: { $0.id == id })?.name ?? id ?? "Fourcloud"
    }

    private func quoteAuthor(_ quote: MessageQuote?) -> String? {
        guard let quote, quote.role != "user" else { return nil }
        return modelName(quote.model)
    }

    private func quoteLocator(_ quote: MessageQuote?) -> (() -> Void)? {
        guard let quote, store.thread?.messages.contains(where: { $0.id == quote.id }) == true else { return nil }
        return { messageTarget = quote.id }
    }

    private func routingTitle(_ reason: String?) -> LocalizedStringKey {
        switch reason {
        case "quality": return "Matched quality preference"
        case "speed": return "Matched speed preference"
        case "economy": return "Matched cost preference"
        case "mention": return "Selected by @mention"
        default: return "Used an available fallback model"
        }
    }
}

private struct ChatStart: View {
    @Environment(\.colorScheme) private var appearance
    @Environment(\.dynamicTypeSize) private var typeSize
    var fill: (String) -> Void
    var openChains: () -> Void
    var openImages: () -> Void
    var openModels: () -> Void
    var openToday: () -> Void

    var body: some View {
        let palette = SoftUI(appearance: appearance)
        VStack(alignment: .leading, spacing: 14) {
            Text("What shall we create?").font(.custom("Onest-Regular", size: 34, relativeTo: .largeTitle).bold()).foregroundStyle(palette.ink)
                .accessibilityAddTraits(.isHeader)
            Text("Pick a starting point or write your own request.").font(.subheadline).foregroundStyle(palette.muted)
            launch("Today", "calendar", openToday)
            launch("Build a chain", "point.3.connected.trianglepath.dotted", openChains)
            launch("Create an image", "photo.on.rectangle.angled", openImages)
            launch("Models", "square.stack.3d.up", openModels)
            DisclosureGroup("More prompts") {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: typeSize.isAccessibilitySize ? 1 : 2), spacing: 8) {
                starter("Draft a text", "square.and.pencil", String(localized: "Draft a clear announcement about "))
                starter("Build a website", "safari", String(localized: "Make a standalone HTML website for "))
                starter("Analyze text", "doc.text.magnifyingglass", String(localized: "Analyze this text and list the main findings: "))
                starter("Review code", "chevron.left.forwardslash.chevron.right", String(localized: "Review this code and suggest a focused improvement: "))
                starter("Compare models", "rectangle.split.2x1", String(localized: "Compare the models suited to this task: "))
            }
            }
        }
        .padding(.vertical, 14)
    }

    private func launch(_ title: LocalizedStringKey, _ symbol: String, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            HStack(spacing: 14) {
                Image(systemName: symbol).frame(width: 38, height: 38)
                    .foregroundStyle(Color.accentColor)
                    .background(Color.accentColor.opacity(0.13), in: RoundedRectangle(cornerRadius: 13))
                Text(title).font(.headline)
                Spacer()
                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
            }.padding(14).plankton(21)
        }.buttonStyle(WorkspacePressStyle())
    }

    private func starter(_ title: LocalizedStringKey, _ symbol: String, _ prompt: String) -> some View {
        action(title, symbol) { fill(prompt) }
    }

    private func action(_ title: LocalizedStringKey, _ symbol: String, _ tap: @escaping () -> Void) -> some View {
        let palette = SoftUI(appearance: appearance)
        return Button(action: tap) {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(palette.blueStrong)
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: SoftUI.touch, alignment: .leading)
                .plankton(17)
        }
        .buttonStyle(WorkspacePressStyle())
    }
}

struct MessageCard: View {
    @Environment(\.colorScheme) private var appearance
    let text: String
    let sender: String
    var fromUser = false
    var date: Date?
    var renderMarkdown = true
    var modelID: String?
    var edit: (() -> Void)? = nil
    var reply: (() -> Void)? = nil
    var quote: MessageQuote?
    var quoteAuthor: String?
    var locate: (() -> Void)? = nil
    var previewWebsite: ((ChatWebsite) -> Void)? = nil
    @Environment(WorkspaceStore.self) private var workspace
    @State private var branching = false
    var original: Message?
    var body: some View {
        let palette = SoftUI(appearance: appearance)
        if fromUser {
            VStack(alignment: .trailing, spacing: 5) {
                HStack(spacing: 7) {
                    Text("You").fontWeight(.semibold)
                    if let date { Text(date, style: .time) }
                    if reply != nil { actionMenu }
                }.font(.caption).foregroundStyle(palette.muted)
                VStack(alignment: .leading, spacing: 8) {
                    if let quote { ChatQuoteRow(excerpt: quote.text, author: quoteAuthor, locate: locate) }
                    Text(verbatim: text).textSelection(.enabled).contextMenu { messageActions }
                    websiteRows
                }
                .padding(12)
                .background(palette.blue.opacity(0.13), in: RoundedRectangle(cornerRadius: 21))
            }
            .padding(.leading, 32)
            .frame(maxWidth: .infinity, alignment: .trailing)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image("ChatMark").resizable().frame(width: 30, height: 22)
                        .clipShape(RoundedRectangle(cornerRadius: 6)).accessibilityHidden(true)
                    Text("Fourcloud").font(.footnote.weight(.semibold))
                    if let modelID { ModelBadge(modelID: modelID, size: 15) }
                    Text(sender).font(.caption).foregroundStyle(palette.muted)
                    if let date { Text(date, style: .time).font(.caption2).foregroundStyle(palette.muted) }
                }
                MarkdownReply(text: text, formatProse: renderMarkdown, previewWebsite: previewWebsite)
                websiteRows
                HStack(spacing: 3) {
                    Button { UIPasteboard.general.string = text } label: {
                        Image(systemName: "doc.on.doc").frame(minWidth: SoftUI.touch, minHeight: SoftUI.touch)
                    }.accessibilityLabel("Copy")
                    if let original {
                        Button("Branch", systemImage: "arrow.triangle.branch") { branching = true }
                            .buttonStyle(.bordered).buttonBorderShape(.capsule)
                            .sheet(isPresented: $branching) { AnswerLab(source: original) }
                    }
                    actionMenu
                }.font(.footnote).foregroundStyle(palette.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private var websiteRows: some View {
        if let previewWebsite {
            ForEach(ChatWebsite.sites(in: text)) { site in ChatWebsiteRow(site: site) { previewWebsite(site) } }
        }
    }

    private var actionMenu: some View {
        Menu { messageActions } label: {
            Image(systemName: "ellipsis").frame(minWidth: SoftUI.touch, minHeight: SoftUI.touch)
        }.accessibilityLabel("Message actions")
    }

    private var messageActions: some View {
        Group {
            Button { UIPasteboard.general.string = text } label: { Label("Copy", systemImage: "doc.on.doc") }
            if let original, !fromUser {
                Button("Save version", systemImage: "bookmark") { workspace.saveVersion(original) }
                Button("Branch", systemImage: "arrow.triangle.branch") { branching = true }
            }
            if let reply { Button("Reply with quote", systemImage: "arrowshape.turn.up.left", action: reply) }
            if let edit { Button("Edit as draft", systemImage: "pencil", action: edit) }
            ShareLink(item: text)
        }
    }
}

struct MarkdownReply: View {
    let text: String
    var formatProse = true
    var previewWebsite: ((ChatWebsite) -> Void)? = nil
    var body: some View {
        let sections = ReplyBlock.parse(text)
        VStack(alignment: .leading, spacing: 9) {
            ForEach(sections.indices, id: \.self) { index in
                switch sections[index] {
                case .prose(let text):
                    if formatProse { formattedText(text) }
                    else { Text(verbatim: text).textSelection(.enabled) }
                case .html(let document):
                    HTMLArtifactCard(document: document)
                case .code(let language, let source):
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(language.isEmpty ? "Code" : language).font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            Button { UIPasteboard.general.string = source } label: { Image(systemName: "doc.on.doc") }
                                .accessibilityLabel("Copy code")
                        }
                        ScrollView(.horizontal) {
                            highlight(source).font(.system(.footnote, design: .monospaced)).textSelection(.enabled)
                        }
                    }
                    .padding(10).background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
                }
            }
        }
        .environment(\.openURL, OpenURLAction { url in
            guard let site = ChatWebsite(url) else { return .discarded }
            if let previewWebsite { previewWebsite(site); return .handled }
            return .systemAction
        })
    }

    private func formattedText(_ block: String) -> some View {
        let paragraphs = block.trimmingCharacters(in: .newlines).components(separatedBy: "\n\n")
        return ForEach(paragraphs.indices, id: \.self) { index in
            let lines = paragraphs[index].components(separatedBy: "\n")
            if lines.count >= 2, lines[0].contains("|"), lines[1].contains("|"),
               lines[1].allSatisfy({ "| :-\t".contains($0) }), lines[1].contains("-") {
                ScrollView(.horizontal) {
                    Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 8) {
                        ForEach(Array(([lines[0]] + Array(lines.dropFirst(2))).enumerated()), id: \.offset) { rowIndex, row in
                            GridRow {
                                ForEach(Array(cells(row).enumerated()), id: \.offset) { _, cell in
                                    inline(cell).font(rowIndex == 0 ? .subheadline.bold() : .subheadline)
                                }
                            }
                        }
                    }.padding(8)
                }
            } else {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(lines.indices, id: \.self) { i in
                        let line = lines[i]
                        if let heading = line.firstIndex(of: " "), line.hasPrefix("#"),
                           line[..<heading].allSatisfy({ $0 == "#" }) {
                            inline(String(line[line.index(after: heading)...])).font(.headline)
                                .accessibilityAddTraits(.isHeader)
                        } else if line.hasPrefix("- ") || line.hasPrefix("* ") {
                            HStack(alignment: .top, spacing: 8) {
                                Text("•").accessibilityHidden(true)
                                inline(String(line.dropFirst(2)))
                            }
                        } else if !line.isEmpty {
                            inline(line)
                        }
                    }
                }
            }
        }.textSelection(.enabled)
    }

    private func inline(_ value: String) -> Text {
        Text((try? AttributedString(markdown: value, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
             ?? AttributedString(value))
    }

    private func cells(_ line: String) -> [String] {
        line.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "|"))
            .components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private func highlight(_ code: String) -> Text {
        let keywords: Set<String> = ["import", "from", "func", "let", "var", "const", "return", "class", "struct", "if", "else", "for", "async", "await", "def", "interface", "private", "public"]
        guard let regex = try? NSRegularExpression(pattern: "[A-Za-z_][A-Za-z0-9_]*") else { return Text(code) }
        let matches = regex.matches(in: code, range: NSRange(code.startIndex..., in: code))
        var previous = code.startIndex
        var output = AttributedString()
        for match in matches {
            guard let range = Range(match.range, in: code), keywords.contains(String(code[range])) else { continue }
            output += AttributedString(String(code[previous..<range.lowerBound]))
            var word = AttributedString(String(code[range]))
            word.foregroundColor = Color.purple
            output += word
            previous = range.upperBound
        }
        output += AttributedString(String(code[previous...]))
        return Text(output)
    }
}
