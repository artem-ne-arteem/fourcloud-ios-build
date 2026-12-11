import SwiftUI

struct HistoryScreen: View {
    var quickAccess = false
    private struct Query: Equatable { let archive: Bool; let search: String }
    @Environment(WorkspaceStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var appearance
    @State private var search = ""
    @State private var archive = false
    @State private var items: [ChatSummary] = []
    @State private var nextOffset: Int?
    @State private var error: String?
    @State private var loading = false
    @State private var generation = UUID()
    @State private var rename: ChatSummary?
    @State private var remove: ChatSummary?
    @State private var title = ""

    private var query: Query { Query(archive: archive, search: search.trimmingCharacters(in: .whitespacesAndNewlines)) }

    var body: some View {
        List {
            Picker("History", selection: $archive) {
                Text("Chats").tag(false)
                Text("Archived").tag(true)
            }.pickerStyle(.segmented)
                .listRowBackground(SoftUI(appearance: appearance).secondaryPaper)
            if let error {
                VStack(alignment: .leading, spacing: 8) {
                    Text(error).font(.footnote)
                    Button("Try again") { Task { await load(reset: true, query: query) } }
                }
            }
            if loading && items.isEmpty { WorkspaceLoading(title: "Loading conversations") }
            if !loading && items.isEmpty && error == nil {
                ContentUnavailableView {
                    Label(LocalizedStringKey(search.isEmpty ? "No conversations" : "No search results"), systemImage: "bubble.left")
                } actions: {
                    if !search.isEmpty { Button("Clear search") { search = "" } }
                    else if archive { Button("See recent conversations") { archive = false } }
                    else { Button("New chat") { open(nil) } }
                }
            }
            if archive {
                rows(items)
            } else {
                ForEach(historyGroups, id: \.kind) { group in
                    Section(group.kind.title) { rows(group.chats) }
                }
            }
            if nextOffset != nil {
                Button("Load more conversations") { Task { await load(reset: false, query: query) } }
                    .disabled(loading)
            }
        }
        .background(Paper()).scrollContentBackground(.hidden)
        .searchable(text: $search, prompt: "Search conversations")
        .navigationTitle("History")
        .toolbar {
            if quickAccess { ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } } }
            ToolbarItem(placement: .primaryAction) { Button { open(nil) } label: { Label("New chat", systemImage: "square.and.pencil") } }
        }
        .task(id: query) {
            let current = query
            items = []
            nextOffset = nil
            generation = UUID()
            await load(reset: true, query: current, debounce: !current.search.isEmpty)
        }
        .refreshable { await load(reset: true, query: query) }
        .alert("Rename", isPresented: Binding(get: { rename != nil }, set: { if !$0 { rename = nil } })) {
            TextField("Name", text: $title)
            Button("Save") {
                if let id = rename?.id, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    let name = boundedInput(title, limit: 120)
                    edit(ChatEdit(id: id, title: name))
                }
                rename = nil
            }
            Button("Cancel", role: .cancel) { rename = nil }
        }
        .confirmationDialog("Delete conversation?", isPresented: Binding(get: { remove != nil }, set: { if !$0 { remove = nil } }), titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                guard let id = remove?.id else { return }
                remove = nil
                Task {
                    do {
                        try await store.removeChat(id)
                        await load(reset: true, query: query)
                    } catch { display(error) }
                }
            }
            Button("Cancel", role: .cancel) { remove = nil }
        }
    }

    private func rows(_ conversations: [ChatSummary]) -> some View {
        ForEach(conversations) { item in
            Button { open(item.id) } label: {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Image(systemName: item.pinnedAt == nil ? "bubble.left" : "pin.fill").foregroundStyle(Color.accentColor)
                        Text(item.title).font(.headline).foregroundStyle(SoftUI(appearance: appearance).ink).lineLimit(2)
                        Spacer()
                        if let date = item.updatedAt.flatMap(serverDate) {
                            Text(date, style: .relative).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    if let preview = item.preview {
                        Text(preview).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
                .frame(minHeight: SoftUI.touch, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(WorkspacePressStyle())
            .listRowBackground(PlanktonRow(selected: item.id == store.selectedChat))
            .listRowSeparator(.hidden)
            .accessibilityIdentifier("history-chat-" + item.id)
            .accessibilityAddTraits(item.id == store.selectedChat ? .isSelected : [])
            .contextMenu {
                if item.id != store.selectedChat || !store.running {
                    if !archive {
                        Button(item.pinnedAt == nil ? "Pin" : "Unpin") { edit(ChatEdit(id: item.id, pinned: item.pinnedAt == nil)) }
                    }
                    Button("Rename") { rename = item; title = item.title }
                    Button(archive ? "Restore chat" : "Archive chat") { edit(ChatEdit(id: item.id, archived: !archive)) }
                    Button("Delete", role: .destructive) { remove = item }
                }
                ShareLink(item: ChatLink.share(item.id))
            }
        }
    }

    private enum HistoryGroup: CaseIterable, Hashable {
        case pinned, today, yesterday, earlier

        var title: LocalizedStringKey {
            switch self {
            case .pinned: "Pinned"
            case .today: "Today"
            case .yesterday: "Yesterday"
            case .earlier: "Earlier"
            }
        }

        init(_ chat: ChatSummary, calendar: Calendar) {
            if chat.pinnedAt != nil { self = .pinned }
            else if let date = chat.updatedAt.flatMap(serverDate) {
                if calendar.isDateInToday(date) { self = .today }
                else if calendar.isDateInYesterday(date) { self = .yesterday }
                else { self = .earlier }
            } else { self = .earlier }
        }
    }

    private struct ChatGroup {
        let kind: HistoryGroup
        let chats: [ChatSummary]
    }

    private var historyGroups: [ChatGroup] {
        let calendar = Calendar.autoupdatingCurrent
        let groups = Dictionary(grouping: items) { HistoryGroup($0, calendar: calendar) }
        return HistoryGroup.allCases.compactMap { kind in groups[kind].map { ChatGroup(kind: kind, chats: $0) } }
    }

    private func open(_ id: String?) {
        store.open(id)
        if quickAccess { dismiss() }
    }

    private func edit(_ body: ChatEdit) {
        Task {
            do {
                try await store.changeChat(body)
                await load(reset: true, query: query)
            } catch { display(error) }
        }
    }

    private func load(reset: Bool, query requested: Query, debounce: Bool = false) async {
        let request = UUID()
        generation = request
        loading = true
        error = nil
        defer { if generation == request { loading = false } }
        do {
            if debounce { try await Task.sleep(for: .milliseconds(260)) }
            let page = try await store.history(archived: requested.archive, search: requested.search, offset: reset ? 0 : nextOffset ?? 0)
            guard !Task.isCancelled, generation == request, requested == query else { return }
            if reset { items = page.items }
            else {
                let known = Set(items.map(\.id))
                items += page.items.filter { !known.contains($0.id) }
            }
            nextOffset = page.nextOffset
        } catch {
            if !Task.isCancelled && generation == request { display(error) }
        }
    }

    private func display(_ failure: Error) {
        if let service = failure as? ServiceError, case .unauthorized = service { store.failure(failure) }
        else { error = failure.localizedDescription }
    }
}
