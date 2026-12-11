import SwiftUI

struct ProfileScreen: View {
    @Environment(WorkspaceStore.self) private var store
    @Environment(\.colorScheme) private var appearance
    @State private var confirmExit = false
    var body: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    Image("BrandMark").resizable().scaledToFit().frame(width: 42, height: 42)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading) {
                        Text(store.account?.user.name ?? "Fourcloud").font(.title2.weight(.semibold))
                        if let email = store.account?.user.email { Text(email).font(.subheadline).foregroundStyle(.secondary) }
                        if let plan = store.account?.activePlan {
                            Text(store.account?.plans.first { $0.id == plan }?.name ?? plan).font(.caption)
                        }
                    }
                }.padding(.vertical, 8)
                    .listRowBackground(PlanktonRow(selected: false))
                NavigationLink { WalletScreen() } label: {
                    WalletSummary(balance: store.credits, plan: store.account.map { $0.activePlan ?? "free" })
                }
                .listRowBackground(PlanktonRow(selected: true))
            }
            Section("Preferences") {
                NavigationLink { AppearanceSettings() } label: { Label("Appearance", systemImage: "paintpalette") }
                NavigationLink { ChatSettings() } label: { Label("Chat and Auto Router", systemImage: "slider.horizontal.3") }
                NavigationLink { ChainPreferences() } label: { Label("Chains", systemImage: "point.3.connected.trianglepath.dotted") }
                NavigationLink { PrivacySettings() } label: { Label("Context and privacy", systemImage: "hand.raised") }
                NavigationLink { FeedbackSettings() } label: { Label("Notifications and haptics", systemImage: "bell") }
                NavigationLink { SecuritySettings() } label: { Label("Security", systemImage: "lock.shield") }
                NavigationLink {
                    List {
                        Section {
                            Text("One cloud. Many minds.").font(.title2.weight(.semibold))
                            Text("Pick a model, keep the conversation, and review each step of a chain.")
                                .foregroundStyle(.secondary)
                        }
                        LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—")
                    }.scrollContentBackground(.hidden).background(Paper()).navigationTitle("About Fourcloud")
                } label: { Label("About Fourcloud", systemImage: "info.circle") }
            }.listRowBackground(PlanktonRow(selected: false))
            Button("Sign out", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                confirmExit = true
            }
        }
        .navigationTitle("Profile")
        .scrollContentBackground(.hidden).background(Paper())
        .refreshable { await store.refreshAccount() }
        .confirmationDialog("Sign out of Fourcloud?", isPresented: $confirmExit, titleVisibility: .visible) {
            Button("Sign out", role: .destructive) { Task { await store.signOut() } }
        }
    }
}

private struct FeedbackSettings: View {
    @AppStorage("workspaceHaptics") private var haptics = true
    @AppStorage("showCompletionNotice") private var showCompletion = true
    var body: some View {
        Form {
            Section {
                Toggle("Show completion notices", isOn: $showCompletion)
                Toggle("Haptic feedback", isOn: $haptics)
            } header: {
                Text("In-app notifications")
            } footer: { Text("Completion notices appear in Fourcloud while the app is open.") }
        }
        .scrollContentBackground(.hidden).background(Paper())
        .navigationTitle("Notifications and haptics")
    }
}

private struct AppearanceSettings: View {
    @AppStorage("theme") private var theme = "dark"
    @AppStorage("accent") private var accent = "plankton"
    @AppStorage("planktonLights") private var lights = true
    @AppStorage("language") private var language = "system"
    @AppStorage("lessMotion") private var lessMotion = false
    @AppStorage("compactChat") private var compactChat = false
    @Environment(\.colorScheme) private var appearance
    var body: some View {
        Form {
            Section("Preview") {
                let palette = SoftUI(appearance: appearance)
                Label("Fourcloud", systemImage: "bubble.left.and.bubble.right")
                    .font(.headline).foregroundStyle(Color.accentColor)
                    .padding(8)
                Text("Text size follows your iPhone settings.").font(.footnote).foregroundStyle(palette.muted)
            }
            Picker("Theme", selection: $theme) {
                Text("System").tag("system")
                Text("Light").tag("light")
                Text("Dark").tag("dark")
            }
            Toggle("Plankton lights", isOn: $lights)
            Picker("Accent", selection: $accent) {
                Label("Plankton", systemImage: "sparkles").tag("plankton")
                Label("Blue", systemImage: "circle.fill").foregroundStyle(.blue).tag("blue")
                Label("Lavender", systemImage: "circle.fill").foregroundStyle(.purple).tag("lavender")
                Label("Teal", systemImage: "circle.fill").foregroundStyle(.teal).tag("teal")
            }
            Picker("Language", selection: $language) {
                Text("System").tag("system")
                Text(verbatim: "English").tag("en")
                Text(verbatim: "Русский").tag("ru")
            }
            Toggle("Reduce animations", isOn: $lessMotion)
            Toggle("Compact chat", isOn: $compactChat)
        }.scrollContentBackground(.hidden).background(Paper()).navigationTitle("Appearance")
    }
}

private struct ChatSettings: View {
    @Environment(WorkspaceStore.self) private var store
    @AppStorage("defaultModel") private var model = ""
    @AppStorage("routerPriority") private var router = "off"
    @AppStorage("requestBudget") private var limit = 0
    @AppStorage("chatShowCost") private var showCost = true
    @AppStorage("chatMarkdown") private var renderMarkdown = true

    var body: some View {
        Form {
            Section("Chat") {
                Picker("Default model", selection: $model) {
                    Text("Catalog default").tag("")
                    ForEach(store.catalog) { Text($0.name).tag($0.id) }
                }
                Toggle("Show FC in chat", isOn: $showCost)
                Toggle("Render Markdown", isOn: $renderMarkdown)
            }
            Section {
                Picker("Priority", selection: $router) {
                    Text("Off").tag("off")
                    Text("Quality").tag("quality")
                    Text("Speed").tag("speed")
                    Text("Economy").tag("economy")
                }
                Stepper(value: $limit, in: 0...180) {
                    if limit == 0 { LabeledContent("Request limit", value: "Server default") }
                    else { LabeledContent("Request limit", value: "\(limit) FC") }
                }
                NavigationLink("Preferred models") { RouterModels(excluding: false) }
                NavigationLink("Excluded models") { RouterModels(excluding: true) }
            } header: { Text("Auto Router") } footer: {
                Text("An explicit @mention takes priority. The server still enforces the spending limit.")
            }
        }.scrollContentBackground(.hidden).background(Paper()).navigationTitle("Chat and Auto Router")
        .onChange(of: model) { _, value in if !value.isEmpty { store.model = value } }
    }
}

private struct RouterModels: View {
    @Environment(WorkspaceStore.self) private var store
    let excluding: Bool

    var body: some View {
        List(store.catalog) { model in
            Toggle(model.name, isOn: Binding(
                get: { (excluding ? store.routerExcluded : store.routerPreferred).contains(model.id) },
                set: { chosen in
                    if excluding {
                        if chosen { store.routerExcluded.insert(model.id); store.routerPreferred.remove(model.id) }
                        else { store.routerExcluded.remove(model.id) }
                    } else {
                        if chosen { store.routerPreferred.insert(model.id); store.routerExcluded.remove(model.id) }
                        else { store.routerPreferred.remove(model.id) }
                    }
                    store.persist()
                }
            ))
        }.scrollContentBackground(.hidden).background(Paper()).navigationTitle(excluding ? "Excluded models" : "Preferred models")
    }
}

private struct ChainPreferences: View {
    @Environment(WorkspaceStore.self) private var store
    @AppStorage("confirmChainRun") private var confirmRun = true
    var body: some View {
        @Bindable var store = store
        Form {
            Toggle("Automatic handoffs", isOn: $store.chain.automatic)
            Toggle("Confirm chain runs", isOn: $confirmRun)
            BudgetThreshold()
            Stepper(value: $store.chain.budget, in: 1...180) {
                LabeledContent("Run limit", value: "\(store.chain.budget) FC")
            }
        }
        .disabled(store.running)
        .scrollContentBackground(.hidden).background(Paper())
        .navigationTitle("Chains")
    }
}

private struct PrivacySettings: View {
    @AppStorage("includeHistory") private var includeHistory = true
    @Environment(WorkspaceStore.self) private var store
    var body: some View {
        Form {
            Section {
                Toggle("Include conversation history", isOn: $includeHistory)
            } footer: {
                Text("With history off, only the new request is sent for regular chats. Chain stages use their own context setting.")
            }
            Section {
                Toggle("Share requests with AI providers", isOn: Binding(
                    get: { store.aiConsent }, set: { store.setConsent($0) }))
            } footer: {
                Text("Fourcloud sends requests and selected context to its AI gateway and the providers processing them. Avoid including private information you do not need to share.")
            }
        }.scrollContentBackground(.hidden).background(Paper()).navigationTitle("Context and privacy")
    }
}

private struct SecuritySettings: View {
    @AppStorage("deviceLock") private var lock = false
    @State private var requested = false
    var body: some View {
        Form {
            Toggle("Require Face ID or device passcode", isOn: Binding(get: { lock }, set: { value in
                if !value { lock = false }
                else {
                    Task {
                        requested = true
                        lock = await AppLock.unlock()
                        requested = false
                    }
                }
            }))
            .disabled(!AppLock.available || requested)
        }.scrollContentBackground(.hidden).background(Paper()).navigationTitle("Security")
    }
}

private struct WalletScreen: View {
    @Environment(WorkspaceStore.self) private var store
    var body: some View {
        List {
            if let account = store.account {
                Section("Balance") {
                    WalletSummary(balance: account.fc, plan: account.activePlan ?? "free").padding(.vertical, 12).listRowBackground(PlanktonRow(selected: true))
                    if let end = account.paidThrough {
                        let date = end.formattedAPIDate
                        LabeledContent("Access until", value: date)
                    }
                }
                StoreKitPlansSection(account: account)
                if let grants = account.grants, !grants.isEmpty {
                    Section("FC grants") {
                        ForEach(grants) { grant in
                            LabeledContent(grant.createdAt.formattedAPIDate, value: "+\(grant.delta) FC")
                        }
                    }
                }
                if !account.byModel.isEmpty {
                    Section("Models · Last 30 days") {
                        ForEach(account.byModel) { row in
                            VStack(alignment: .leading, spacing: 6) {
                                LabeledContent(store.catalog.first { $0.id == row.id }?.name ?? row.id, value: "\(row.fc) FC")
                                ProgressView(value: Double(row.fc), total: Double(max(1, account.byModel.map(\.fc).max() ?? 1)))
                                    .accessibilityHidden(true)
                            }
                        }
                    }
                }
                if !account.byRun.isEmpty {
                    Section("Chains · Last 30 days") {
                        ForEach(account.byRun) { row in
                            Button {
                                store.showRun(row.id, chat: row.chat)
                            } label: { LabeledContent(row.title, value: "\(row.fc) FC") }
                            .disabled(store.running)
                        }
                    }
                }
                Section("Recent usage") {
                    if account.charges.isEmpty { Text("No requests yet").foregroundStyle(.secondary) }
                    ForEach(account.charges) { row in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(store.catalog.first { $0.id == row.step.model }?.name ?? row.step.model)
                                Spacer()
                                if let charged = row.chargedFc { Text("\(charged) FC").monospacedDigit() }
                                else { Text("Pending").font(.caption).foregroundStyle(.secondary) }
                            }
                            Text(row.createdAt.formattedAPIDate).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            } else {
                Button("Load FC balance") { Task { await store.refreshAccount() } }
            }
        }
        .navigationTitle("FC and plans")
        .scrollContentBackground(.hidden).background(Paper())
        .refreshable { await store.refreshAccount() }
        .task { await store.refreshAccount() }
    }
}

private struct WalletSummary: View {
    @Environment(\.colorScheme) private var appearance
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("lessMotion") private var lessMotion = false
    let balance: Int?
    let plan: String?

    var body: some View {
        let palette = SoftUI(appearance: appearance)
        VStack(alignment: .leading, spacing: 7) {
            Text("Available FC").font(.subheadline).foregroundStyle(palette.muted)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(balance.map { $0.formatted() } ?? "—")
                    .font(.largeTitle.weight(.semibold)).monospacedDigit()
                    .contentTransition(.numericText())
                Text("FC").font(.subheadline.weight(.semibold)).foregroundStyle(palette.blueStrong)
            }
            if let plan { Text(plan.uppercased()).font(.caption.weight(.semibold)).foregroundStyle(palette.lavender) }
        }
        .foregroundStyle(palette.ink)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 8)
        .animation(reduceMotion || lessMotion ? nil : SoftUI.motion, value: balance)
        .accessibilityElement(children: .combine)
    }
}

private extension String {
    var formattedAPIDate: String {
        let options: Date.ISO8601FormatStyle = .iso8601.time(includingFractionalSeconds: true)
        return (try? Date(self, strategy: options))?.formatted(date: .abbreviated, time: .omitted) ?? String(prefix(10))
    }
}
