import SwiftUI
import WebKit

struct HTMLArtifactCard: View {
    private enum Action: String, Identifiable {
        case code, preview
        var id: String { rawValue }
    }

    @Environment(\.colorScheme) private var appearance
    @State private var action: Action?
    @State private var thumbnailFailed = false
    let document: HTMLDocument

    var body: some View {
        let palette = SoftUI(appearance: appearance)
        VStack(spacing: 0) {
        HStack(spacing: SoftUI.spacing) {
            Image(systemName: "doc.richtext").foregroundStyle(palette.blueStrong).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(document.name).font(.headline).lineLimit(1)
                Text(LocalizedStringKey(document.canPreview ? "HTML file" : "Incomplete HTML file"))
                    .font(.caption).foregroundStyle(palette.muted)
            }
            Spacer()
            Menu {
                actions
            } label: {
                Label("HTML file actions", systemImage: "ellipsis.circle")
                    .labelStyle(.iconOnly)
                    .frame(minWidth: SoftUI.touch, minHeight: SoftUI.touch)
            }
        }
        .padding(.leading, SoftUI.spacing)
        .padding(.vertical, 6)
        if document.canPreview && !thumbnailFailed {
            Group {
                if action == nil {
                    OfflineHTMLPreview(source: document.source, failed: $thumbnailFailed, thumbnail: true)
                        .id(document.source)
                } else {
                    Color.clear
                }
            }
            .frame(height: 155)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .plankton(16)
        .overlay {
            RoundedRectangle(cornerRadius: 16).strokeBorder(palette.border).allowsHitTesting(false)
        }
        .contentShape(Rectangle())
        .onTapGesture { action = document.canPreview ? .preview : .code }
        .contextMenu { actions }
        .sheet(item: $action) { selection in
            HTMLViewer(document: document, preview: selection == .preview)
        }
    }

    private var actions: some View {
        Group {
            Button("View code", systemImage: "chevron.left.forwardslash.chevron.right") { action = .code }
            Button("Open in browser", systemImage: "safari") { action = .preview }
        }
    }
}

private struct HTMLViewer: View {
    @Environment(\.dismiss) private var dismiss
    @State private var failed = false
    @State private var viewingCode = false
    let document: HTMLDocument
    let preview: Bool

    var body: some View {
        NavigationStack {
            Group {
                if preview && !viewingCode {
                    if !document.canPreview {
                        ContentUnavailableView {
                            Label("Incomplete HTML file", systemImage: "doc.badge.ellipsis")
                        } description: {
                            Text("The model stopped before finishing this file. Ask for a shorter standalone page to preview it.")
                        } actions: {
                            Button("View code") { viewingCode = true }
                        }
                    } else if failed {
                        ContentUnavailableView("Could not open the preview", systemImage: "safari")
                    } else {
                        OfflineHTMLPreview(source: document.source, failed: $failed)
                    }
                } else {
                    ScrollView([.vertical, .horizontal]) {
                        Text(verbatim: document.source)
                            .font(.system(.footnote, design: .monospaced))
                            .textSelection(.enabled).padding()
                    }
                }
            }
            .background(Paper())
            .navigationTitle(document.name).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !preview || viewingCode {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            UIPasteboard.general.string = document.source
                        } label: { Label("Copy code", systemImage: "doc.on.doc") }
                    }
                }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}

private struct OfflineHTMLPreview: UIViewRepresentable {
    let source: String
    @Binding var failed: Bool
    var thumbnail = false

    func makeCoordinator() -> NavigationGuard { NavigationGuard() }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = !thumbnail
        configuration.mediaTypesRequiringUserActionForPlayback = .all
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        let networkPrimitives = """
        for (const name of ['RTCPeerConnection', 'webkitRTCPeerConnection', 'WebTransport']) {
          if (name in window) Object.defineProperty(window, name, {value: undefined, configurable: false});
        }
        """
        configuration.userContentController.addUserScript(WKUserScript(
            source: networkPrimitives, injectionTime: .atDocumentStart, forMainFrameOnly: false
        ))
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.accessibilityElementsHidden = thumbnail
        view.isUserInteractionEnabled = !thumbnail
        view.navigationDelegate = context.coordinator
        view.allowsLinkPreview = false

        let rules = """
        [
          {"trigger":{"url-filter":"^http","url-filter-is-case-sensitive":false},"action":{"type":"block"}},
          {"trigger":{"url-filter":"^ws","url-filter-is-case-sensitive":false},"action":{"type":"block"}},
          {"trigger":{"url-filter":"^ftp:","url-filter-is-case-sensitive":false},"action":{"type":"block"}},
          {"trigger":{"url-filter":"^file:","url-filter-is-case-sensitive":false},"action":{"type":"block"}}
        ]
        """
        WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "fourcloud-offline-html", encodedContentRuleList: rules) { list, _ in
            Task { @MainActor in
                guard let list else { failed = true; return }
                view.configuration.userContentController.add(list)
                let scriptPolicy = thumbnail ? "'none'" : "'unsafe-inline'"
                let policy = "default-src 'none'; script-src \(scriptPolicy); style-src 'unsafe-inline'; img-src data: blob:; font-src data:; media-src data: blob:; form-action 'none'; base-uri 'none'; frame-src 'none'; worker-src 'none'; connect-src 'none'"
                view.loadHTMLString("<!doctype html><meta charset=\"utf-8\"><meta http-equiv=\"Content-Security-Policy\" content=\"\(policy)\"><meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">" + source, baseURL: nil)
            }
        }
        return view
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class NavigationGuard: NSObject, WKNavigationDelegate {
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard action.targetFrame?.isMainFrame == true, let url = action.request.url?.absoluteString,
                  url == "about:blank" || url.hasPrefix("about:blank#") else { return .cancel }
            return .allow
        }
    }
}
