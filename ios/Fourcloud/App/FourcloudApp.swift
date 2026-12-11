import SwiftUI

@main
@MainActor
struct FourcloudApp: App {
    @State private var store = FourcloudApp.makeStore()
    @AppStorage("theme") private var theme = "dark"
    @AppStorage("accent") private var accent = "plankton"
    @AppStorage("language") private var language = "system"
    @AppStorage("deviceLock") private var deviceLock = false
    @Environment(\.scenePhase) private var scene
    @Environment(\.colorScheme) private var systemAppearance

    @State private var locked = true
    @State private var unlocking = false

    @MainActor private static func makeStore() -> WorkspaceStore {
        #if DEBUG
        if let fixture = UITestWorkspace.client() { return WorkspaceStore(api: fixture) }
        #endif
        return WorkspaceStore()
    }

    private var tint: Color {
        let appearance = theme == "dark" ? ColorScheme.dark : theme == "light" ? .light : systemAppearance
        let palette = SoftUI(appearance: appearance)
        switch accent {
        case "blue": return appearance == .dark ? Color(red: 0.57, green: 0.69, blue: 1) : .blue
        case "lavender": return palette.lavender
        case "teal": return palette.success
        default: return palette.blueStrong
        }
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if store.signedIn {
                    if deviceLock && locked { lockScreen }
                    else { NativeTabs() }
                } else { WelcomeScreen() }
            }
            .environment(store)
            .environment(\.locale, language == "system" ? .autoupdatingCurrent : Locale(identifier: language))
            .preferredColorScheme(theme == "light" ? .light : theme == "dark" ? .dark : nil)
            .tint(tint)
            .accentColor(tint)
            .font(.custom("Inter-Regular", size: 16, relativeTo: .body))
            .task(id: store.signedIn) { if !deviceLock || !locked { await store.bootstrap() } }
            .onOpenURL { store.deepLink($0) }
            .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
                if let url = activity.webpageURL { store.deepLink(url) }
            }
            .onChange(of: scene) { _, value in
                if value == .background {
                    store.persist()
                    if deviceLock { locked = true }
                }
            }
            .onChange(of: deviceLock) { _, value in if value { locked = false } }
        }
    }

    private var lockScreen: some View {
        VStack(spacing: 20) {
            Image(systemName: "lock.shield").font(.largeTitle).accessibilityHidden(true)
            Text("Fourcloud is locked").font(.title2.bold())
            Button("Unlock Fourcloud") {
                Task {
                    unlocking = true
                    if await AppLock.unlock() {
                        locked = false
                        await store.bootstrap()
                    }
                    unlocking = false
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(unlocking)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Paper())
    }
}

struct WelcomeScreen: View {
    @Environment(WorkspaceStore.self) private var store
    @Environment(\.colorScheme) private var appearance
    @Environment(\.dynamicTypeSize) private var typeSize

    private let stages: [(LocalizedStringKey, String)] = [
        ("Prompt", "text.bubble"), ("Text", "doc.text"), ("Image", "photo"), ("Result", "checkmark.circle")
    ]
    var body: some View {
        let palette = SoftUI(appearance: appearance)
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(spacing: 10) {
                    Image("BrandMark").resizable().scaledToFit().frame(width: 74, height: 74).padding(12).plankton(30)
                    Text(verbatim: "fourcloud").font(.custom("Onest-Regular", size: 42, relativeTo: .largeTitle).bold())
                    Text(verbatim: "ONE CLOUD. MANY MINDS.").font(.caption.bold()).tracking(1.6).foregroundStyle(palette.muted)
                }.frame(maxWidth: .infinity).padding(.vertical, 22)
                    .accessibilityLabel("Fourcloud")
                VStack(alignment: .leading, spacing: 8) {
                    Text("Sign in to Fourcloud").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                    Text("Sign in to create and run chains.").foregroundStyle(palette.signInMuted)
                }
                if let issue = store.issue {
                    Text(LocalizedStringKey(issue)).font(.footnote).foregroundStyle(palette.error)
                }
                Button {
                    Task { await store.signIn() }
                } label: {
                    HStack(spacing: 10) {
                        if store.signingIn { ProgressView().tint(palette.signInActionInk) }
                        Text("Sign in").font(.body.weight(.semibold))
                        if !store.signingIn { Image(systemName: "arrow.right").accessibilityHidden(true) }
                    }
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .foregroundStyle(palette.signInActionInk)
                    .background(palette.blueStrong, in: Capsule())
                    .opacity(store.signingIn ? 0.72 : 1)
                }
                .buttonStyle(WorkspacePressStyle())
                .accessibilityLabel("Sign in to Fourcloud")
                .disabled(store.signingIn)
                chainIntroduction(palette)
            }
            .foregroundStyle(palette.signInInk)
            .frame(maxWidth: 480, alignment: .leading)
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .background(Paper())
    }

    private func chainIntroduction(_ palette: SoftUI) -> some View {
        let sequence = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 7))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 3))
        return VStack(alignment: .leading, spacing: 14) {
            Text("AI chain builder").font(.caption.weight(.semibold)).textCase(.uppercase)
                .tracking(0.9).foregroundStyle(palette.blueStrong)
            VStack(alignment: .leading, spacing: 0) {
                Text("Different models.")
                Text("One chain.").foregroundStyle(palette.blueStrong)
            }.font(.title.bold()).accessibilityAddTraits(.isHeader)
            Text("Connect AI models to turn a single prompt into a finished result.")
                .font(.subheadline).foregroundStyle(palette.signInMuted)
            VStack(alignment: .leading, spacing: 10) {
                Label("Example chain", systemImage: "point.3.connected.trianglepath.dotted")
                    .font(.footnote.weight(.semibold))
                sequence {
                    ForEach(stages.indices, id: \.self) { index in
                        if index > 0 {
                            Image(systemName: typeSize.isAccessibilitySize ? "arrow.down" : "arrow.right")
                                .font(.caption2.weight(.semibold)).foregroundStyle(palette.blueStrong)
                                .accessibilityHidden(true)
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            Image(systemName: stages[index].1)
                                .foregroundStyle(index == stages.count - 1 ? palette.success : palette.blueStrong)
                                .accessibilityHidden(true)
                            Text(stages[index].0).font(.caption2.weight(.semibold))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.horizontal, 6).padding(.vertical, 9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(palette.signInCard, in: RoundedRectangle(cornerRadius: 8))
                        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(palette.signInRule).allowsHitTesting(false) }
                    }
                }
            }
        }
        .padding(17)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .topTrailing) {
            Image("SignInContours").resizable().scaledToFit().frame(width: 115).accessibilityHidden(true)
        }
        .plankton(24)
        .clipShape(RoundedRectangle(cornerRadius: SoftUI.featureRadius))
        .overlay {
            RoundedRectangle(cornerRadius: SoftUI.featureRadius)
                .strokeBorder(palette.signInRule).allowsHitTesting(false)
        }
    }
}

struct NativeTabs: View {
    @Environment(WorkspaceStore.self) private var store
    @Environment(\.colorScheme) private var appearance
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("lessMotion") private var lessMotion = false
    @AppStorage("workspaceHaptics") private var haptics = true
    @AppStorage("showCompletionNotice") private var showCompletion = true
    @State private var completedNoticeVisible = false
    var body: some View {
        @Bindable var store = store
        let palette = SoftUI(appearance: appearance)
        TabView(selection: $store.tab) {
            workspaceTab(.chat, "Chat", "bubble.left.and.bubble.right") { ChatScreen() }
            workspaceTab(.chains, "Chains", "point.3.connected.trianglepath.dotted") { ChainsScreen() }
            workspaceTab(.models, "Models", "cpu") { ModelsScreen() }
            workspaceTab(.history, "History", "clock") { HistoryScreen() }
            workspaceTab(.profile, "Profile", "person.crop.circle") { ProfileScreen() }
        }
        .sensoryFeedback(.selection, trigger: store.tab) { _, _ in haptics }
        .sensoryFeedback(.warning, trigger: store.issue) { _, issue in haptics && issue != nil }
        .sensoryFeedback(.success, trigger: store.completedChainNotice) { _, _ in haptics }
        .task(id: store.completedChainNotice) {
            guard store.completedChainNotice > 0 else { return }
            completedNoticeVisible = showCompletion
            do { try await Task.sleep(for: .seconds(3)) }
            catch { return }
            completedNoticeVisible = false
        }
        .task { await store.watchStoreKitPurchases() }
        .task { await store.retryPendingStoreKitPurchases() }
        .onChange(of: store.draft) { store.persist() }
        .onChange(of: store.tab) { store.persist() }
        .onChange(of: store.chain) { store.persist() }
        .onChange(of: store.savedChains) { store.persist() }
        .alert("Share requests with AI providers?", isPresented: $store.consentPrompt) {
            Button("Allow") { store.setConsent(true) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Fourcloud sends requests and selected context to its AI gateway and the providers processing them. You can change this in Context and privacy.")
        }
        .overlay(alignment: .top) {
            if let issue = store.issue {
                HStack(alignment: .top) {
                    Image(systemName: "exclamationmark.triangle")
                    Text(LocalizedStringKey(issue)).textSelection(.enabled)
                    Spacer(minLength: 4)
                    Button { store.issue = nil } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).accessibilityLabel("Dismiss")
                }
                .font(.footnote)
                .padding(14).background(palette.surface, in: RoundedRectangle(cornerRadius: 16))
                .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(palette.border).allowsHitTesting(false) }
                .padding(.horizontal).padding(.top, 4)
            } else if completedNoticeVisible {
                Label("Chain finished", systemImage: "checkmark.circle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(SoftUI(appearance: appearance).success)
                    .padding(12)
                    .background(palette.surface, in: RoundedRectangle(cornerRadius: 16))
                    .padding(.top, 4)
                    .transition(.opacity)
                    .accessibilityAddTraits(.updatesFrequently)
            }
        }
        .animation(reduceMotion || lessMotion ? nil : SoftUI.motion, value: completedNoticeVisible)
    }

    private func workspaceTab<Content: View>(_ tab: WorkspaceStore.Tab, _ title: LocalizedStringKey,
                                            _ symbol: String, @ViewBuilder content: () -> Content) -> some View {
        return NavigationStack {
            content()
                .toolbarBackground(.hidden, for: .navigationBar)
        }
        .toolbarBackground(.automatic, for: .tabBar)
        .tabItem { Label(title, systemImage: symbol) }
        .tag(tab)
    }
}
