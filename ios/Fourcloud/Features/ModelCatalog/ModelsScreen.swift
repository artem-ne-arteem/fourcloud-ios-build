import SwiftUI

struct ModelsScreen: View {
    private enum Filter: String, CaseIterable {
        case all, favorites, recent
        var title: LocalizedStringKey {
            switch self {
            case .all: return "All models"
            case .favorites: return "Favorites"
            case .recent: return "Recently used"
            }
        }
    }

    @Environment(WorkspaceStore.self) private var store
    @Environment(\.locale) private var locale
    @Environment(\.colorScheme) private var appearance
    @State private var search = ""
    @State private var filter = Filter.all
    @State private var provider = ""
    @State private var sortByName = false
    @State private var sortByPrice = false
    @State private var comparison: [String] = []
    @State private var showComparison = false

    private var palette: SoftUI { SoftUI(appearance: appearance) }

    private var results: [ModelChoice] {
        let models = store.catalog.filter { model in
            (filter != .favorites || store.favoriteModels.contains(model.id)) &&
            (filter != .recent || store.recentModels.contains(model.id)) &&
            (provider.isEmpty || provider == model.providerName) &&
            (search.isEmpty || model.name.localizedCaseInsensitiveContains(search) || model.id.localizedCaseInsensitiveContains(search))
        }
        if sortByPrice {
            return models.sorted {
                let first = $0.pricing.flatMap { Decimal(string: $0.completion, locale: Locale(identifier: "en_US_POSIX")) }
                let second = $1.pricing.flatMap { Decimal(string: $0.completion, locale: Locale(identifier: "en_US_POSIX")) }
                guard let first else { return false }
                return second.map { first < $0 } ?? true
            }
        }
        if sortByName { return models.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending } }
        if filter == .recent {
            let positions = Dictionary(uniqueKeysWithValues: store.recentModels.enumerated().map { ($1, $0) })
            return models.sorted { (positions[$0.id] ?? .max) < (positions[$1.id] ?? .max) }
        }
        return models
    }

    var body: some View {
        List {
            NavigationLink {
                ImageStudio()
            } label: {
                Label {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Images").font(.headline)
                        Text("Create and view images").font(.subheadline).foregroundStyle(palette.muted)
                    }
                } icon: { Image(systemName: "photo.on.rectangle").font(.title2).foregroundStyle(palette.lavender) }
                .padding(.vertical, 5)
            }
            .listRowBackground(PlanktonRow(selected: false))
            Section {
                Picker("Show models", selection: $filter) {
                    ForEach(Filter.allCases, id: \.self) { Text($0.title).tag($0) }
                }.pickerStyle(.segmented)
                if !comparison.isEmpty {
                    Button("Compare \(comparison.count) models", systemImage: "rectangle.split.2x1") { showComparison = true }
                        .disabled(comparison.count < 2)
                }
            }
            if store.catalog.isEmpty {
                ContentUnavailableView("Models unavailable", systemImage: "cpu")
                Button("Reload models") { Task { await store.refresh() } }
            } else if results.isEmpty {
                ContentUnavailableView {
                    Label(filter == .favorites && search.isEmpty ? LocalizedStringKey("No favorite models") : LocalizedStringKey("No matching models"), systemImage: "magnifyingglass")
                } actions: {
                    Button("Show all models") { search = ""; filter = .all; provider = "" }
                }
            }
            ForEach(results) { item in
                NavigationLink {
                    details(item)
                } label: {
                    HStack(alignment: .top, spacing: 12) {
                        ModelBadge(modelID: item.id, size: 32)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(item.name).font(.headline).foregroundStyle(palette.ink)
                            Text(item.providerName).font(.caption).foregroundStyle(palette.muted)
                            if let description = description(item) {
                                Text(description).font(.footnote).foregroundStyle(palette.muted).lineLimit(2)
                            }
                            if let pricing = item.pricing { price("Output per million tokens", pricing.completion).font(.caption) }
                        }
                        Spacer(minLength: 0)
                        VStack {
                            if item.id == store.model {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(palette.blueStrong).accessibilityLabel("Selected")
                            }
                            if store.favoriteModels.contains(item.id) {
                                Image(systemName: "star.fill").foregroundStyle(palette.lavender).accessibilityLabel("Favorites")
                            }
                        }
                    }.padding(.vertical, 3)
                }
                .listRowBackground(PlanktonRow(selected: item.id == store.model))
                .listRowSeparator(.hidden)
                .contextMenu { favoriteButton(item); compareButton(item) }
            }
        }
        .background(Paper()).scrollContentBackground(.hidden)
        .navigationTitle("Models").searchable(text: $search, prompt: "Search models")
        .toolbar {
            Menu {
                Picker("Provider", selection: $provider) {
                    Text("All providers").tag("")
                    ForEach(Set(store.catalog.map(\.providerName)).sorted(), id: \.self) { Text($0).tag($0) }
                }
                Toggle("Sort by name", isOn: $sortByName)
                Toggle("Lowest output price first", isOn: $sortByPrice)
            } label: { Label("Model filters", systemImage: "line.3.horizontal.decrease") }
        }
        .sheet(isPresented: $showComparison) {
            NavigationStack {
                List {
                    ForEach(comparison.compactMap { id in store.catalog.first { $0.id == id } }) { item in
                        Section {
                            if let description = description(item) { Text(description) }
                            LabeledContent("Provider", value: item.providerName)
                            if let pricing = item.pricing {
                                price("Input per million tokens", pricing.prompt)
                                price("Output per million tokens", pricing.completion)
                            }
                        } header: { Text(item.name) }.listRowBackground(PlanktonRow(selected: false))
                    }
                }
                .scrollContentBackground(.hidden).background(Paper())
                .navigationTitle("Compare models")
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { showComparison = false } } }
            }
        }
        .refreshable { await store.refresh() }
    }

    private func description(_ model: ModelChoice) -> String? {
        locale.language.languageCode?.identifier == "ru" ? model.description?.ru : model.description?.en
    }

    private func details(_ item: ModelChoice) -> some View {
        List {
            Section {
                HStack {
                    ModelBadge(modelID: item.id, size: 36)
                    Text(item.name).font(.headline)
                }
                if let description = description(item) { Text(description) }
                LabeledContent("Provider", value: item.providerName)
                LabeledContent("Model ID", value: item.id).textSelection(.enabled)
                Label("Text chat", systemImage: "text.bubble")
            }
            if let pricing = item.pricing {
                Section("Cost per million tokens") {
                    price("Input", pricing.prompt)
                    price("Output", pricing.completion)
                }
            }
            Section {
                Button("Use in chat", systemImage: "bubble.left") {
                    store.model = item.id
                    store.chatRouting = "off"
                    store.tab = .chat
                }
                Button("New chat with this model", systemImage: "square.and.pencil") {
                    store.open(nil)
                    store.model = item.id
                    store.chatRouting = "off"
                }
                favoriteButton(item)
                compareButton(item)
            }
        }.scrollContentBackground(.hidden).background(Paper()).navigationTitle(item.name).navigationBarTitleDisplayMode(.inline)
    }

    private func compareButton(_ item: ModelChoice) -> some View {
        let included = comparison.contains(item.id)
        return Button {
            if included { comparison.removeAll { $0 == item.id } }
            else if comparison.count < 3 { comparison.append(item.id) }
        } label: {
            Label(included ? LocalizedStringKey("Remove from comparison") : LocalizedStringKey("Add to comparison"),
                  systemImage: included ? "minus.circle" : "plus.circle")
        }.disabled(!included && comparison.count >= 3)
    }

    private func price(_ label: LocalizedStringKey, _ raw: String) -> some View {
        let usd = Decimal(string: raw, locale: Locale(identifier: "en_US_POSIX")).map { $0 * 1_000_000 }
        return LabeledContent {
            if let usd { Text(usd, format: .currency(code: "USD").precision(.fractionLength(2...6))) }
        } label: { Text(label) }
    }

    private func favoriteButton(_ item: ModelChoice) -> some View {
        Button {
            if store.favoriteModels.contains(item.id) { store.favoriteModels.remove(item.id) }
            else { store.favoriteModels.insert(item.id) }
            store.persist()
        } label: {
            if store.favoriteModels.contains(item.id) { Label("Remove favorite", systemImage: "star.slash") }
            else { Label("Add favorite", systemImage: "star") }
        }
    }
}
