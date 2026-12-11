import SwiftUI

struct TodayReport: Decodable {
    struct Entry: Decodable, Identifiable {
        let id: String
        let chat: String
        let title: String
        let startedAt: String
        let status: String
        let spentFc: Int
        let pendingFc: Bool
        let model: String?
        var needsAttention: Bool { pendingFc || status == "failed" }
        var label: LocalizedStringKey {
            switch status {
            case "completed": return "Completed"
            case "failed": return "Failed"
            case "running": return "Running"
            default: return "Cancelled"
            }
        }
    }
    let entries: [Entry]
    let pinned: [ChatSummary]
    let daily: DailyReservations
    let spentFc: Int
    let pendingFc: Int
    let total: Int
}

struct TodayScreen: View {
    @Environment(WorkspaceStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var report: TodayReport?
    @State private var failed = false
    @State private var loading = false
    @State private var attention = false

    private func refresh() async {
        guard !loading else { return }
        loading = true
        failed = false
        defer { loading = false }
        do {
            let next = try await store.today()
            try Task.checkCancellation()
            report = next
            if !next.entries.contains(where: { $0.needsAttention }) { attention = false }
        } catch { if !Task.isCancelled { failed = true } }
    }

    private func open(_ id: String?) {
        guard !store.running, store.photoData == nil, store.photoToken == nil else { return }
        dismiss()
        store.open(id)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    Text(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide))).foregroundStyle(.secondary)
                    if loading && report == nil { ProgressView() }
                    if failed {
                        Text("Could not refresh today.")
                        Button("Try again") { Task { await refresh() } }
                    }
                    if let report {
                        summary(report)
                        if !report.pinned.isEmpty {
                            Text("Pinned").font(.headline)
                            ForEach(report.pinned) { chat in
                                Button { open(chat.id) } label: {
                                    Label { Text(chat.title).lineLimit(2) } icon: { Image(systemName: "pin") }
                                        .frame(maxWidth: .infinity, alignment: .leading).frame(minHeight: 44)
                                }
                            }
                        }
                        if report.entries.isEmpty {
                            Text("No runs today yet.").foregroundStyle(.secondary)
                        } else {
                            Text("Recent runs").font(.headline)
                            if report.entries.contains(where: { $0.needsAttention }) {
                                Toggle("Errors and pending charges", isOn: $attention)
                            }
                            ForEach(report.entries.filter { !attention || $0.needsAttention }) { entry in
                                row(entry)
                            }
                        }
                    }
                    Button("New chat") { open(nil) }.buttonStyle(.borderedProminent)
                        .disabled(store.running || store.photoData != nil || store.photoToken != nil)
                }.padding()
            }
            .background(Paper())
            .navigationTitle("Today")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .task { await refresh() }
            .refreshable { await refresh() }
            .onChange(of: phase) { _, value in if value == .active { Task { await refresh() } } }
        }
    }

    private func summary(_ report: TodayReport) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Runs today · \(report.total)").font(.subheadline)
            Text("\(report.spentFc) FC charged").font(.title2.bold()).monospacedDigit()
            if report.pendingFc > 0 { Text("\(report.pendingFc) FC reserved") }
            Divider()
            Text("24h reservations including released FC · \(report.daily.used) / \(report.daily.limit)")
                .font(.caption).foregroundStyle(.secondary)
            ProgressView(value: Double(min(report.daily.used, report.daily.limit)), total: Double(max(1, report.daily.limit)))
        }.padding(16).plankton(18)
    }

    private func row(_ entry: TodayReport.Entry) -> some View {
        Button { open(entry.chat) } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: entry.needsAttention ? "exclamationmark.circle" : entry.status == "completed" ? "checkmark.circle" : "circle")
                VStack(alignment: .leading, spacing: 5) {
                    Text(entry.title).font(.headline).lineLimit(2)
                    if let model = entry.model { Text(model).font(.caption).foregroundStyle(.secondary) }
                    HStack {
                        if let date = serverDate(entry.startedAt) { Text(date, style: .time) }
                        Text(entry.label)
                        Text(verbatim: "\(entry.spentFc) FC")
                    }.font(.caption).monospacedDigit()
                    if entry.pendingFc { Text("Awaiting cost confirmation").font(.caption) }
                }
                Spacer()
                Image(systemName: "chevron.right")
            }.padding(.vertical, 8).contentShape(Rectangle())
        }.buttonStyle(.plain)
        .disabled(store.running || store.photoData != nil || store.photoToken != nil)
    }
}
