import SafariServices
import SwiftUI
import UIKit

struct ChatWebsite: Identifiable, Hashable {
    let url: URL
    let host: String
    var id: String { url.absoluteString }

    init?(_ url: URL) {
        guard let scheme = url.scheme?.lowercased(), ["https", "http"].contains(scheme),
              let host = url.host, !host.isEmpty, url.user == nil, url.password == nil else { return nil }
        self.url = url
        self.host = host
    }

    private static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    static func sites(in message: String) -> [ChatWebsite] {
        var result: [ChatWebsite] = []
        var seen = Set<String>()
        for block in ReplyBlock.parse(message) {
            guard case .prose(let text) = block else { continue }
            let range = NSRange(text.startIndex..., in: text)
            for match in detector?.matches(in: text, range: range) ?? [] {
                guard let url = match.url, let site = ChatWebsite(url), seen.insert(site.id).inserted else { continue }
                result.append(site)
                if result.count == 3 { return result }
            }
        }
        return result
    }
}

struct ChatQuoteRow: View {
    @Environment(\.colorScheme) private var appearance
    let excerpt: String
    let author: String?
    var locate: (() -> Void)? = nil
    var clear: (() -> Void)? = nil

    var body: some View {
        let palette = SoftUI(appearance: appearance)
        HStack(spacing: 8) {
            if let locate {
                Button(action: locate) { reference(palette) }
                    .buttonStyle(WorkspacePressStyle()).accessibilityHint("Jump to original message")
            } else { reference(palette) }
            if let clear {
                Button(action: clear) {
                    Image(systemName: "xmark").font(.footnote.weight(.semibold))
                        .frame(minWidth: SoftUI.touch, minHeight: SoftUI.touch)
                }.buttonStyle(WorkspacePressStyle()).accessibilityLabel("Remove quote")
            }
        }
        .padding(.leading, 10)
        .background(palette.secondaryPaper, in: RoundedRectangle(cornerRadius: 12))
        .accessibilityIdentifier("chat-quote")
    }

    private func reference(_ palette: SoftUI) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "quote.opening").foregroundStyle(palette.lavender).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                if let author { Text(author).font(.caption.weight(.semibold)).foregroundStyle(palette.lavender) }
                else { Text("You").font(.caption.weight(.semibold)).foregroundStyle(palette.lavender) }
                Text(excerpt).font(.footnote).foregroundStyle(palette.ink).lineLimit(2)
            }
        }
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, minHeight: SoftUI.touch, alignment: .leading)
        .contentShape(Rectangle())
    }
}

struct ChatWebsiteRow: View {
    @Environment(\.colorScheme) private var appearance
    @Environment(\.openURL) private var openURL
    let site: ChatWebsite
    let preview: () -> Void

    var body: some View {
        let palette = SoftUI(appearance: appearance)
        Button(action: preview) {
            HStack(spacing: 10) {
                Image(systemName: "link").foregroundStyle(palette.blueStrong).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(site.host).font(.subheadline.weight(.semibold)).foregroundStyle(palette.ink).lineLimit(1)
                    Text("Preview website").font(.caption).foregroundStyle(palette.muted)
                }
                Spacer()
                Image(systemName: "arrow.up.right").font(.caption).foregroundStyle(palette.blueStrong).accessibilityHidden(true)
            }
            .padding(.horizontal, 12).padding(.vertical, 7)
            .frame(minHeight: SoftUI.touch)
            .background(palette.secondaryPaper, in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(WorkspacePressStyle())
        .accessibilityIdentifier("website-preview-" + site.host)
        .contextMenu {
            Button("Copy link", systemImage: "doc.on.doc") { UIPasteboard.general.url = site.url }
            Button("Open in Safari", systemImage: "safari") { openURL(site.url) }
            ShareLink(item: site.url)
        }
    }
}

struct ChatSafariPreview: UIViewControllerRepresentable {
    let site: ChatWebsite
    var dismiss: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(dismiss: dismiss) }

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let controller = SFSafariViewController(url: site.url)
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}

    final class Coordinator: NSObject, SFSafariViewControllerDelegate {
        let dismiss: () -> Void
        init(dismiss: @escaping () -> Void) { self.dismiss = dismiss }
        func safariViewControllerDidFinish(_ controller: SFSafariViewController) { dismiss() }
    }
}

struct ConversationFind: View {
    let messages: [Message]
    let select: (String) -> Void
    @State private var search = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = query.isEmpty ? [] : messages.reversed().filter { $0.text.localizedCaseInsensitiveContains(query) }
        NavigationStack {
            List {
                if query.isEmpty { Text("Search the messages loaded in this chat.").foregroundStyle(.secondary) }
                else if matches.isEmpty { ContentUnavailableView.search(text: search) }
                ForEach(matches) { message in
                    Button {
                        dismiss()
                        select(message.id)
                    } label: {
                        Text(message.text).lineLimit(3).foregroundStyle(.primary)
                    }.accessibilityIdentifier("chat-find-" + message.id)
                }
            }
            .searchable(text: $search, prompt: "Search messages")
            .scrollContentBackground(.hidden).background(Paper())
            .navigationTitle("Find in chat")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } } }
        }
    }
}
