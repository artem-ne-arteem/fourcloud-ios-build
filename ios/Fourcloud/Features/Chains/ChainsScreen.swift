import SwiftUI

struct ChainsScreen: View {
    @Environment(WorkspaceStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var appearance
    @AppStorage("lessMotion") private var lessMotion = false
    @AppStorage("stopAboveFc") private var stopAbove = 0
    @AppStorage("confirmChainRun") private var confirmRun = true
    @State private var runConfirmation = false
    @State private var editingSaved: UUID?
    @State private var search = ""
    @State private var sortByName = false
    @State private var estimate: ChainEstimate?
    @State private var estimating = false
    private var motion: Animation? { reduceMotion || lessMotion ? nil : SoftUI.motion }

    var body: some View {
        @Bindable var store = store
        List {
            Section {
                teamOverview
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            if !store.savedChains.isEmpty {
                Section("Saved on this iPhone") {
                    Toggle("Sort by name", isOn: $sortByName)
                    ForEach(savedIndexes, id: \.self) { index in
                        let item = store.savedChains[index]
                        Button { store.chain = item.draft; editingSaved = item.id } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.draft.name).font(.headline)
                                if let description = item.draft.description, !description.isEmpty { Text(description).lineLimit(2) }
                                HStack(spacing: 7) {
                                    ForEach(item.draft.stages) { stage in ModelBadge(modelID: stage.model, size: 20) }
                                    Text("\(item.draft.stages.count) stages").font(.caption)
                                }.foregroundStyle(.secondary)
                            }
                        }
                        .contextMenu {
                            Button("Delete saved chain", role: .destructive) { store.savedChains.removeAll { $0.id == item.id } }
                        }
                    }
                }.disabled(store.running)
            }
            Section {
                TextField("Chain name", text: $store.chain.name)
                    .onChange(of: store.chain.name) { _, value in
                        if value.utf16.count > 70 { store.chain.name = boundedInput(value, limit: 70) }
                    }
                TextField("Chain description", text: Binding(get: { store.chain.description ?? "" },
                           set: { store.chain.description = boundedInput($0, limit: 280) }), axis: .vertical)
                DisclosureGroup("Run options") {
                    Toggle("Automatic handoffs", isOn: $store.chain.automatic)
                    Text(LocalizedStringKey(store.chain.automatic ? "Models choose the next teammate." : "Stages run in the order shown."))
                        .font(.footnote).foregroundStyle(.secondary)
                    Stepper(value: $store.chain.budget, in: 1...180) {
                        LabeledContent("Run limit", value: "\(store.chain.budget) FC")
                    }
                }
                if let editingSaved {
                    Button("Save changes", systemImage: "checkmark") {
                        guard let index = store.savedChains.firstIndex(where: { $0.id == editingSaved }) else { return }
                        var draft = store.chain
                        draft.prompt = ""
                        store.savedChains[index] = LocalChain(id: editingSaved, draft: draft)
                    }.disabled(store.chain.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || store.chain.stages.isEmpty)
                }
                Button("Save a copy", systemImage: "square.on.square") {
                    var draft = store.chain
                    draft.prompt = ""
                    draft.name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    store.savedChains.append(LocalChain(id: UUID(), draft: draft))
                }
                .disabled(store.chain.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                          store.chain.stages.isEmpty || store.savedChains.count >= 30)
                Button("New chain", systemImage: "plus") { store.chain = ChainDraft(); editingSaved = nil }
            } header: { Text("Chain settings") } footer: {
                Text("Automatic handoffs let a model choose the next step from your team. A chain can use up to three steps.")
            }
            .listRowBackground(SoftUI(appearance: appearance).surface)
            .disabled(store.running)
            if !store.chain.stages.isEmpty {
                Section("Team") {
                    ForEach($store.chain.stages) { $stage in
                        NavigationLink {
                            StageEditor(stage: $stage, models: store.catalog)
                        } label: {
                            Label {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(roleTitle(stage.settings.role)).font(.headline)
                                    HStack(spacing: 5) {
                                        ModelBadge(modelID: stage.model, size: 20)
                                        Text(modelTitle(stage.model))
                                    }.font(.subheadline).foregroundStyle(.secondary)
                                    if !stage.settings.instruction.isEmpty {
                                        Text(stage.settings.instruction).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                                    }
                                }
                            } icon: {
                                let index = store.chain.stages.firstIndex { $0.id == stage.id } ?? 0
                                Text("\(index + 1)").font(.caption.monospacedDigit().weight(.semibold))
                                    .frame(width: 29, height: 29)
                                    .background(SoftUI(appearance: appearance).panel, in: Circle())
                                    .accessibilityHidden(true)
                            }
                        }
                        .contextMenu {
                            Button("Duplicate stage", systemImage: "plus.square.on.square") {
                                if let index = store.chain.stages.firstIndex(where: { $0.id == stage.id }) {
                                    var copy = stage
                                    copy.id = UUID()
                                    store.chain.stages.insert(copy, at: index + 1)
                                }
                            }.disabled(store.chain.stages.count >= 3)
                        }
                        .moveDisabled(store.running)
                    }
                    .onMove { store.chain.stages.move(fromOffsets: $0, toOffset: $1) }
                    .onDelete { store.chain.stages.remove(atOffsets: $0) }
                    Button("Add stage", systemImage: "plus.circle") { addStage() }
                        .disabled(store.chain.stages.count >= 3 || store.catalog.isEmpty)
                }
                .listRowBackground(SoftUI(appearance: appearance).surface)
                .disabled(store.running)
            }
            Section("Run") {
                BudgetThreshold()
                TextField("What should the team do?", text: $store.chain.prompt, axis: .vertical)
                    .lineLimit(3...7)
                    .onChange(of: store.chain.prompt) { _, value in
                        if value.utf16.count > 4000 { store.chain.prompt = boundedInput(value, limit: 4000) }
                    }
                    .disabled(store.running)
                if store.running {
                    Button("Stop response", systemImage: "stop.circle", role: .destructive) { store.stop() }
                } else {
                    Button("Estimate FC", systemImage: "equal.circle") { Task { await estimateCurrentChain() } }
                        .disabled(!canRun || estimating)
                    if estimating { ProgressView() }
                    if let estimate {
                        LabeledContent("Reservation ceiling", value: "\(estimate.ceilingFc) FC")
                        if estimate.firstStepOverLimit { Text("First stage exceeds the server limit.").foregroundStyle(.red) }
                        else if estimate.ceilingFc > store.chain.budget {
                            Text("The estimate is above your limit. Fourcloud may shorten outputs to stay within budget.")
                                .font(.footnote).foregroundStyle(SoftUI(appearance: appearance).warning)
                        }
                    }
                    if store.credits == 0 { Label("No FC available for this run", systemImage: "creditcard").foregroundStyle(.secondary) }
                    Button("Run chain", systemImage: "play.fill") {
                        if stopAbove > 0 {
                            Task {
                                await estimateCurrentChain()
                                if estimate?.supportsStopBudget == true { runConfirmation = true }
                                else if estimate != nil { store.issue = String(localized: "Update server for budget protection") }
                            }
                        } else if confirmRun { runConfirmation = true } else { store.startChain() }
                    }.disabled(estimating || !canRun || estimate?.firstStepOverLimit == true)
                }
            }
            .listRowBackground(SoftUI(appearance: appearance).surface)
            if store.running && store.activeChain || !store.running && store.selectedRun != nil {
                Section("Run timeline") {
                    ForEach(0..<stageCount, id: \.self) { position in
                        stageRow(position, isLast: position + 1 == stageCount)
                    }
                    if store.running {
                        let charged = store.timeline.compactMap { $0.usage?.chargedFc }.reduce(0, +)
                        LabeledContent("Confirmed charges", value: "\(charged) FC")
                    } else if let run = store.selectedRun {
                        LabeledContent("Charged", value: "\(run.spentFc ?? 0) FC")
                        if let reserved = run.reservedFc, reserved > 0 {
                            LabeledContent("Awaiting provider cost", value: "\(reserved) FC")
                            Button("Check final cost") { Task { await store.reconcile(run.id) } }
                        }
                        if let position = run.retryPosition {
                            let options = store.catalog.filter { !(run.retryExcludedModels ?? []).contains($0.id) }
                            let failedModel = run.steps.first { $0.position == position }?.model
                            if let paused = run.steps.first(where: { $0.position == position }), let fc = paused.approval {
                                Button("Approve up to \(fc) FC") { store.retry(run, model: paused.model, approvedFc: fc) }
                                    .buttonStyle(.borderedProminent)
                            }
                            Menu {
                                ForEach(options) { model in
                                    Button(model.name) { store.retry(run, model: model.id) }
                                }
                            } label: { Label("Continue from stage \(position + 1)", systemImage: "arrow.clockwise") }
                            .disabled(options.isEmpty)
                            if let failedModel { Text(modelTitle(failedModel)).font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                }
            }
            if store.thread?.runs.count ?? 0 > 1 {
                Section("Runs in this chat") {
                    ForEach(store.thread?.runs ?? []) { run in
                        Button {
                            store.visibleRun = run.id
                            store.persist()
                        } label: {
                            LabeledContent(statusTitle(run.status), value: "\(run.spentFc ?? 0) FC")
                        }.disabled(store.running)
                    }
                }
            }
        }
        .background(Paper())
        .scrollContentBackground(.hidden)
        .navigationTitle("Chains")
        .toolbar { ToolbarItem(placement: .topBarTrailing) { EditButton().disabled(store.running) } }
        .animation(motion, value: store.chain.stages.map(\.id))
        .animation(motion, value: store.timeline.map(\.status))
        .searchable(text: $search, prompt: "Search saved chains")
        .onChange(of: store.chain) { estimate = nil }
        .sheet(isPresented: $runConfirmation) { runSheet }
        .refreshable { await store.refresh() }
    }

    private var canRun: Bool {
        store.credits != 0 && !store.chain.stages.isEmpty &&
        store.chain.stages.allSatisfy { stage in store.catalog.contains { $0.id == stage.model } } &&
        (!store.chain.automatic || Set(store.chain.stages.map(\.model)).count == store.chain.stages.count) &&
        !store.chain.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var runSheet: some View {
        NavigationStack {
            List {
                Section("Team") {
                    ForEach(store.chain.stages) { stage in
                        Label {
                            VStack(alignment: .leading) {
                                Text(roleTitle(stage.settings.role)).font(.headline)
                                Text(modelTitle(stage.model)).font(.subheadline).foregroundStyle(.secondary)
                            }
                        } icon: { ModelBadge(modelID: stage.model) }
                    }
                }
                Section("Budget") {
                    if stopAbove > 0 { LabeledContent("Ask above", value: "\(stopAbove) FC") }
                    LabeledContent("Run limit", value: "\(store.chain.budget) FC")
                    LabeledContent("Available", value: store.credits.map { "\($0) FC" } ?? "—")
                    if let estimate { LabeledContent("Reservation ceiling", value: "\(estimate.ceilingFc) FC") }
                    else { Button("Estimate FC") { Task { await estimateCurrentChain() } }.disabled(estimating) }
                }
                Button("Run chain", systemImage: "play.fill") { runConfirmation = false; store.startChain(stopAboveFc: stopAbove > 0 ? stopAbove : nil) }
                    .disabled(!canRun || estimate?.firstStepOverLimit == true)
            }
            .background(Paper()).scrollContentBackground(.hidden)
            .navigationTitle(store.chain.name.isEmpty ? String(localized: "Run this chain?") : store.chain.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { runConfirmation = false } } }
        }
    }

    private var teamOverview: some View {
        let palette = SoftUI(appearance: appearance)
        return VStack(alignment: .leading, spacing: 12) {
            Text("Build your AI team").font(.title2.weight(.semibold)).foregroundStyle(palette.ink)
            if store.chain.stages.isEmpty {
                Text("Assign a role and model to each step.").font(.subheadline).foregroundStyle(palette.muted)
                Button("Add stage", systemImage: "plus.circle") { addStage() }.disabled(store.catalog.isEmpty || store.running)
            } else {
                HStack(spacing: 8) {
                    ForEach(Array(store.chain.stages.enumerated()), id: \.element.id) { index, stage in
                        if index > 0 { Image(systemName: "arrow.right").font(.caption).foregroundStyle(palette.lavender) }
                        ModelBadge(modelID: stage.model, size: 30).accessibilityLabel(modelTitle(stage.model))
                    }
                }
                Text(LocalizedStringKey(store.chain.automatic ? "Automatic handoffs" : "Sequential")).font(.caption).foregroundStyle(palette.muted)
                if let run = store.selectedRun { LabeledContent("Latest run") { Text(statusTitle(run.status)) }.font(.caption) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .plankton(24)
    }

    private var savedIndexes: [Int] {
        let matches = store.savedChains.indices.filter {
            search.isEmpty || store.savedChains[$0].draft.name.localizedCaseInsensitiveContains(search)
        }
        if !sortByName { return matches }
        return matches.sorted { store.savedChains[$0].draft.name.localizedStandardCompare(store.savedChains[$1].draft.name) == .orderedAscending }
    }

    private func estimateCurrentChain() async {
        let draft = store.chain
        estimating = true
        defer { estimating = false }
        do {
            let result = try await store.estimate(draft)
            if draft == store.chain { estimate = result }
        } catch { if draft == store.chain { store.failure(error) } }
    }

    private var stageCount: Int {
        let plannedCount = store.running ? store.activePlan.count : store.selectedRun?.plannedModels?.count ?? 0
        return max(plannedCount, (store.timeline.map(\.position).max() ?? -1) + 1)
    }

    private func addStage() {
        let role = ["draft", "review", "refine"][store.chain.stages.count]
        let current = Set(store.chain.stages.map(\.model))
        guard let model = store.catalog.first(where: { !current.contains($0.id) }) ?? store.catalog.first else { return }
        store.chain.stages.append(DraftStage(model: model.id, settings: StageSettings(role: role)))
    }

    private func modelTitle(_ id: String) -> String {
        store.catalog.first { $0.id == id }?.name ?? id
    }

    private func stageRow(_ position: Int, isLast: Bool) -> some View {
        let palette = SoftUI(appearance: appearance)
        let step = store.timeline.first { $0.position == position }
        let planned = store.running ? store.activePlan.map(\.model) : store.selectedRun?.plannedModels ?? []
        let model = step?.model ?? (planned.indices.contains(position) ? planned[position] : "")
        let roleIndex = planned.indices.contains(position) && planned[position] == model ? position : planned.firstIndex(of: model) ?? position
        let status = step?.approval != nil ? "waiting" : step?.status ?? (store.running ? "waiting" : "notRun")
        let accent = status == "failed" ? palette.error : status == "completed" ? palette.success :
            status == "running" ? palette.blueStrong : palette.muted
        return HStack(alignment: .top, spacing: 14) {
            VStack(spacing: 4) {
                Image(systemName: status == "completed" ? "checkmark" : status == "failed" ? "xmark" : status == "running" ? "arrow.down" : "circle")
                    .font(.caption.bold()).frame(width: 32, height: 32)
                    .foregroundStyle(accent)
                    .background(accent.opacity(0.14), in: Circle())
                if !isLast { Capsule().fill(status == "completed" || status == "running" ? accent : palette.border)
                    .frame(width: status == "running" ? 3 : 1, height: 24) }
            }.accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                if store.running, store.activePlan.indices.contains(roleIndex) {
                    Text(roleTitle(store.activePlan[roleIndex].settings.role)).font(.headline)
                } else if let settings = store.selectedRun?.stageSettings, settings.indices.contains(roleIndex) {
                    Text(roleTitle(settings[roleIndex].role)).font(.headline)
                } else { Text("Stage \(position + 1)").font(.headline) }
                HStack {
                    if status == "running" { ProgressView().controlSize(.small) }
                    Text(statusTitle(status))
                    if let fc = step?.usage?.chargedFc { Text("· \(fc) FC") }
                }.font(.caption).foregroundStyle(.secondary)
                if !model.isEmpty {
                    HStack(spacing: 5) {
                        ModelBadge(modelID: model, size: 20)
                        Text(modelTitle(model))
                    }.font(.subheadline)
                }
                if let start = step?.startedAt.flatMap(serverDate), let end = step?.finishedAt.flatMap(serverDate) {
                    Text(Duration.seconds(end.timeIntervalSince(start)).formatted(.units(allowed: [.seconds], width: .abbreviated)))
                        .font(.caption).foregroundStyle(.secondary)
                }
                if let fc = step?.approval { Text("Approval needed for \(fc) FC").foregroundStyle(palette.warning) }
                else if let error = step?.error { Text(error).font(.footnote).foregroundStyle(palette.error) }
                if let output = step?.output, !output.isEmpty {
                    DisclosureGroup("Result") {
                        MarkdownReply(text: output)
                    }
                }
                if let handoff = step?.handoff {
                    DisclosureGroup("Handoff") {
                        Text(modelTitle(handoff.model)).font(.subheadline.bold()).frame(maxWidth: .infinity, alignment: .leading)
                        Text(handoff.task).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }.padding(.vertical, 6)
    }
}

private struct StageEditor: View {
    @Binding var stage: DraftStage
    let models: [ModelChoice]
    var body: some View {
        Form {
            Section("Stage") {
                Picker("Role", selection: $stage.settings.role) {
                    ForEach(["draft", "analysis", "review", "refine", "final", "custom"], id: \.self) {
                        Text(roleTitle($0)).tag($0)
                    }
                }
                Picker("Model", selection: $stage.model) {
                    ForEach(models) { item in
                        Label { Text(item.name) } icon: { ModelBadge(modelID: item.id, size: 20) }.tag(item.id)
                    }
                    if !models.contains(where: { $0.id == stage.model }) { Text(stage.model).tag(stage.model) }
                }
            }
            Section("Instructions") {
                TextField("Describe what this stage should do", text: $stage.settings.instruction, axis: .vertical)
                    .lineLimit(3...7)
                    .onChange(of: stage.settings.instruction) { _, value in
                        if value.utf16.count > 600 { stage.settings.instruction = boundedInput(value, limit: 600) }
                    }
            }
            Section("Context") {
                Picker("Send to this stage", selection: $stage.settings.context) {
                    Text("Original request").tag("request")
                    Text("Request and preceding result").tag("previous")
                    Text("Request and all earlier results").tag("all")
                }
            }
        }.scrollContentBackground(.hidden).background(Paper()).navigationTitle(roleTitle(stage.settings.role))
    }
}

private func roleTitle(_ role: String) -> LocalizedStringKey {
    switch role {
    case "analysis": return "Analyst"
    case "review": return "Reviewer"
    case "refine": return "Refiner"
    case "final": return "Final reviewer"
    case "custom": return "Custom role"
    default: return "Author"
    }
}

private func stageIcon(_ role: String) -> String {
    switch role {
    case "analysis": return "chart.bar.xaxis"
    case "review", "final": return "checkmark.bubble"
    case "refine": return "slider.horizontal.3"
    case "custom": return "person.crop.circle"
    default: return "pencil.line"
    }
}

private func statusTitle(_ status: String) -> LocalizedStringKey {
    switch status {
    case "completed": return "Completed"
    case "running": return "Running"
    case "failed": return "Failed"
    case "cancelled": return "Cancelled"
    case "notRun": return "Not run"
    default: return "Waiting"
    }
}
