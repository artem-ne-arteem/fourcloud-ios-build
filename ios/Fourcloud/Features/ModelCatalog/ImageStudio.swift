import SwiftUI

struct ImageModelChoice: Decodable, Identifiable {
    let id: String
    let name: String
    let fc: Int
}

struct ImageStudioJob: Decodable, Identifiable {
    let id: UUID
    let status: String
    let model: String
    let prompt: String
    let url: URL?
    let error: String?
    let chargedFc: Int?
    let reservedFc: Int
}

struct ImageStudioSnapshot: Decodable {
    let models: [ImageModelChoice]
    var jobs: [ImageStudioJob]
    var fc: Int
    let unavailable: Bool
}

struct ImageStudioResult: Decodable {
    let job: ImageStudioJob
    let fc: Int
}

struct ImageStudioRequest: Encodable {
    let id: UUID
    let model: String
    let prompt: String
    let ratio: String
    let maxFc: Int
}

struct ImageStudio: View {
    @Environment(WorkspaceStore.self) private var store
    @State private var snapshot: ImageStudioSnapshot?
    @State private var selected = ""
    @State private var prompt = ""
    @State private var ratio = "1:1"
    @State private var busy = false
    @State private var issue: String?
    @State private var pendingRequest: UUID?

    private var model: ImageModelChoice? { snapshot?.models.first { $0.id == selected } ?? snapshot?.models.first }
    private var running: UUID? { snapshot?.jobs.first { $0.status == "running" }?.id }
    private var mayCreate: Bool {
        guard let model, !busy, pendingRequest == nil, running == nil, (snapshot?.fc ?? 0) >= model.fc else { return false }
        return !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        List {
            Section {
                if let snapshot {
                    LabeledContent("Available", value: "\(snapshot.fc) FC")
                    if snapshot.unavailable { Text("Image catalog unavailable").foregroundStyle(.secondary) }
                } else if issue == nil { ProgressView() }
                if let model {
                    Picker("Model", selection: Binding(get: { model.id }, set: { selected = $0 })) {
                        ForEach(snapshot?.models ?? []) { entry in
                            Text(entry.name + " · " + String(entry.fc) + " FC").tag(entry.id)
                        }
                    }
                    Picker("Aspect ratio", selection: $ratio) {
                        ForEach(["1:1", "16:9", "9:16"], id: \.self) { Text($0) }
                    }
                    TextField("Describe the image", text: $prompt, axis: .vertical)
                        .lineLimit(4...7)
                        .onChange(of: prompt) { _, value in
                            if value.utf16.count > 1000 { prompt = boundedInput(value, limit: 1000) }
                        }
                    Button {
                        Task { await create() }
                    } label: {
                        Label("Generate · \(model.fc) FC", systemImage: "photo.badge.plus")
                    }.disabled(!mayCreate)
                    if (snapshot?.fc ?? 0) < model.fc { Text("Not enough FC for this model.").foregroundStyle(.secondary) }
                }
                if busy { ProgressView() }
                if let issue { Text(issue).foregroundStyle(.secondary).textSelection(.enabled) }
                Button("Refresh images") { Task { pendingRequest = nil; await load() } }.disabled(busy)
            } header: {
                Label("Create an image", systemImage: "photo.on.rectangle.angled")
            } footer: {
                Text("The displayed FC amount is reserved before sending the prompt to Polza.")
            }.listRowBackground(PlanktonRow(selected: false))
            Section {
                if snapshot?.jobs.isEmpty == true {
                    Label("Your images will appear here.", systemImage: "photo.on.rectangle")
                        .foregroundStyle(.secondary)
                }
                ForEach(snapshot?.jobs ?? []) { job in jobRow(job) }
            } header: {
                Text("Results")
            } footer: {
                Text("Polza keeps image files up to 7 days.")
            }.listRowBackground(PlanktonRow(selected: false))
        }
        .background(Paper()).scrollContentBackground(.hidden)
        .navigationTitle("Images")
        .task { await load() }
        .task(id: running ?? pendingRequest) {
            guard let id = running ?? pendingRequest else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(5)) } catch { return }
                await check(id)
            }
        }
        .refreshable { await load() }
    }

    private func jobRow(_ job: ImageStudioJob) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let url = job.url {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 16))
                    } else if phase.error != nil {
                        Label("Image file unavailable", systemImage: "photo")
                    } else { ProgressView() }
                }
                Link("Open image", destination: url)
                ShareLink(item: url)
            }
            Text(snapshot?.models.first { $0.id == job.model }?.name ?? job.model).font(.headline)
            Text(job.prompt).font(.subheadline)
            if job.status == "running" { ProgressView("Generating image") }
            else if let amount = job.chargedFc { Text("\(amount) FC") }
            else if job.reservedFc > 0 {
                Text("\(job.reservedFc) FC reserved")
                Button("Check final cost") { Task { await check(job.id) } }
            }
            if let error = job.error { Text(error).font(.footnote).foregroundStyle(.secondary) }
        }.padding(.vertical, 6)
    }

    private func load() async {
        do {
            let result = try await store.imageStudio()
            guard !Task.isCancelled else { return }
            snapshot = result
            issue = nil
        } catch { if !Task.isCancelled { issue = error.localizedDescription } }
    }

    private func check(_ id: UUID) async {
        if let result = try? await store.imageStatus(id), !Task.isCancelled {
            apply(result)
            if pendingRequest == id { pendingRequest = nil }
        }
    }

    private func apply(_ result: ImageStudioResult) {
        snapshot?.jobs.removeAll { $0.id == result.job.id }
        snapshot?.jobs.insert(result.job, at: 0)
        snapshot?.fc = result.fc
    }

    private func create() async {
        guard mayCreate, let model else { return }
        busy = true
        issue = nil
        defer { busy = false }
        let id = UUID()
        do {
            if let result = try await store.createImage(.init(id: id, model: model.id, prompt: prompt, ratio: ratio, maxFc: model.fc)) {
                apply(result)
                await store.refreshAccount()
            }
        } catch {
            if error is URLError { pendingRequest = id }
            issue = error.localizedDescription
        }
    }
}
