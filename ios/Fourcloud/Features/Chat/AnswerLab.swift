import SwiftUI

struct AnswerVersion: Codable, Identifiable {
    var id = UUID()
    let source: String
    let text: String
    let model: String?
    var target: String?
    var group: UUID?
    var label: String?
    var cost: Int?
    var created = Date()

    static func split(_ limit: Int) -> [Int] { [limit / 2, limit - limit / 2] }
    static func prompt(_ source: String, _ direction: String) -> String {
        let header = "Revision: " + boundedInput(direction, limit: 500) + "\nSource material:\n"
        // Quoted @mentions must never reroute either branch to an unintended model.
        let safe = (header + source).replacingOccurrences(of: #"(?<!\S)@(?=[\w.-]+/)"#, with: "＠", options: .regularExpression)
        return boundedInput(safe, limit: 4000)
    }
}

struct BudgetThreshold: View {
    @AppStorage("stopAboveFc") private var threshold = 0
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle("Stop budget", isOn: Binding(get: { threshold > 0 }, set: { threshold = $0 ? 20 : 0 }))
            if threshold > 0 {
                Stepper(value: $threshold, in: 1...60) {
                    LabeledContent("Ask above", value: "\(threshold) FC")
                }
                Text("Pause before reserving more than this for one stage.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
}

struct AnswerLab: View {
    @Environment(WorkspaceStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var source: Message?
    @State private var models = ["", ""]
    @State private var directions = ["", ""]
    @State private var budget = 30
    @State private var mode = 0
    @State private var compare = Set<UUID>()
    @State private var confirm = false
    private var versions: [AnswerVersion] {
        store.checkpoints.filter { $0.source == store.selectedChat }
    }
    private var valid: Bool {
        directions.allSatisfy { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            && !models.contains("") && !store.running && !store.loading
    }
    var body: some View {
        NavigationStack {
            List {
                if source != nil {
                    Picker("Mode", selection: $mode) {
                        Text("Branch").tag(0)
                        Text("Saved versions").tag(1)
                    }.pickerStyle(.segmented)
                }
                if let progress = store.forkProgress {
                    HStack { ProgressView(); Text(verbatim: progress); Spacer(); Button("Stop") { store.stop() } }
                }
                if let error = store.forkError { Text(error).foregroundStyle(.red) }
                if let source, mode == 0 {
                    inputs(source)
                } else {
                    library
                }
            }
            .scrollContentBackground(.hidden).background(Paper())
            .navigationTitle(source != nil && mode == 0 ? Text("Branch") : Text("Saved versions"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .onAppear {
                if models[0].isEmpty { models = [store.model, store.catalog.first { $0.id != store.model }?.id ?? store.model] }
            }
            .onChange(of: store.selectedChat) { dismiss() }
            .onChange(of: store.forkGroup) { _, group in if group != nil { mode = 1; compare.removeAll() } }
        }
    }

    @ViewBuilder private func inputs(_ message: Message) -> some View {
        Section("Shared context") {
            Text("Two new chats, one copy of this answer each. No other history.")
            Text(verbatim: String(message.text.prefix(155))).lineLimit(3).foregroundStyle(.secondary)
            if message.text.utf16.count > 3450 {
                Text("Long source: only the beginning fits in the request.").foregroundStyle(.orange)
            }
        }
        ForEach(0..<2, id: \.self) { i in
            Section {
                Picker("Model", selection: $models[i]) {
                    ForEach(store.catalog) { model in Text(model.name).tag(model.id) }
                }
                TextField("Direction", text: $directions[i], axis: .vertical)
                    .lineLimit(2...5)
                    .onChange(of: directions[i]) { _, text in
                        if text.utf16.count > 500 { directions[i] = boundedInput(text, limit: 500) }
                    }
                LabeledContent("Run limit", value: "\(AnswerVersion.split(budget)[i]) FC")
            } header: { Text(verbatim: i == 0 ? "A" : "B") }
        }
        Section {
            Stepper(value: $budget, in: 2...120) { LabeledContent("Shared limit", value: "\(budget) FC") }
            Button("Run both versions") { confirm = true }.disabled(!valid)
                .confirmationDialog("Run up to \(budget) FC?", isPresented: $confirm, titleVisibility: .visible) {
                    Button("Run both versions") {
                        store.fork(message, directions: directions, models: models, limit: budget)
                    }
                } message: { Text("Requests run in sequence. Completed work is charged even if the second request fails.") }
        }
    }

    @ViewBuilder private var library: some View {
        if versions.isEmpty && store.forkProgress == nil {
            ContentUnavailableView("No saved versions", systemImage: "square.stack.3d.up")
        }
        if compare.count == 2 {
            NavigationLink("Compare answers") {
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        ForEach(versions.filter { compare.contains($0.id) }) { item in
                            detail(item)
                            Divider()
                        }
                    }.padding()
                }.background(Paper()).navigationTitle("Compare answers")
            }
        }
        ForEach(versions) { item in
            HStack {
                Button {
                    if !compare.insert(item.id).inserted { compare.remove(item.id) }
                } label: {
                    Image(systemName: compare.contains(item.id) ? "checkmark.circle.fill" : "circle")
                }.buttonStyle(.borderless).accessibilityLabel("Compare answers")
                .disabled(compare.count == 2 && !compare.contains(item.id))
                NavigationLink {
                    ScrollView { detail(item).padding() }.background(Paper())
                } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        heading(item)
                        Text(verbatim: item.text).font(.subheadline).lineLimit(2)
                    }
                }
            }.swipeActions {
                Button("Delete", role: .destructive) {
                    store.checkpoints.removeAll { $0.id == item.id }
                    compare.remove(item.id)
                    store.persist()
                }
            }
        }
    }
    private func heading(_ item: AnswerVersion) -> some View {
        VStack(alignment: .leading) {
            Text(verbatim: [item.label, item.model].compactMap { $0 }.joined(separator: " · ")).font(.headline)
            HStack {
                Text(item.created, style: .date)
                Text(item.created, style: .time)
                if let cost = item.cost { Text(verbatim: "\(cost) FC") }
            }.font(.caption).foregroundStyle(.secondary)
        }
    }
    private func detail(_ item: AnswerVersion) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            heading(item)
            if let chat = item.target {
                Button("Continue in this chat") { dismiss(); store.open(chat) }.buttonStyle(.borderedProminent)
            } else {
                Button("Use as draft") { store.draft = item.text; store.persist(); dismiss() }
                    .disabled(item.text.utf16.count > 4000 || !store.draft.isEmpty)
            }
            MarkdownReply(text: item.text)
            ShareLink(item: item.text)
        }
    }
}
