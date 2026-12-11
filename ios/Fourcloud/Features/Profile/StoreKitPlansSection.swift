import StoreKit
import SwiftUI

struct StoreKitPlansSection: View {
    @Environment(WorkspaceStore.self) private var store
    @State private var configuration: StoreKitConfiguration?
    @State private var products: [Product] = []
    @State private var fetching = true
    @State private var busy = false
    @State private var notice: String?
    @State private var selected = ""
    @Environment(\.colorScheme) private var appearance
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("lessMotion") private var lessMotion = false
    let account: Account

    private var hasActivePass: Bool {
        account.paidThrough.flatMap(serverDate).map { $0 > Date() } ?? false
    }

    var body: some View {
        Section {
            Picker("Plans", selection: $selected) {
                Text("FREE").tag("")
                ForEach(account.plans) { plan in Text(plan.name).tag(plan.id) }
            }
            .pickerStyle(.segmented)
            if selected.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("FREE").font(.headline)
                    Text("Start with the FC available in your wallet.").font(.subheadline).foregroundStyle(.secondary)
                }.padding(.vertical, 6)
            }
            ForEach(account.plans.filter { $0.id == selected }) { plan in
                let palette = SoftUI(appearance: appearance)
                VStack(alignment: .leading, spacing: 8) {
                    Text(plan.name).font(.title3.weight(.semibold)).foregroundStyle(plan.id == "ultra" ? palette.lavender : palette.blueStrong)
                    LabeledContent("Credits per period", value: "\(plan.grant.formatted()) FC")
                    LabeledContent("Carryover limit", value: "\(plan.cap.formatted()) FC")
                    if let product = product(for: plan), configuration?.available == true {
                        Button {
                            Task { await buy(product) }
                        } label: {
                            Text("Buy for \(product.displayPrice)").font(.subheadline.weight(.semibold))
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(busy || hasActivePass)
                    }
                }
                .padding(.vertical, 8)
                .listRowBackground(plan.id == "ultra" ? palette.panel : palette.secondaryPaper)
            }
            if fetching { ProgressView().accessibilityLabel("Loading App Store prices") }
            else if configuration?.available != true || products.isEmpty {
                Text("App Store purchases are currently unavailable.").font(.footnote).foregroundStyle(.secondary)
                Button("Reload App Store prices") { Task { await load() } }.disabled(busy)
            }
            if configuration?.accountToken != nil {
                Button("Restore purchases") { Task { await restore() } }.disabled(busy)
            }
            if busy { ProgressView().accessibilityLabel("Checking App Store purchase") }
            if let notice { Text(notice).font(.footnote).textSelection(.enabled) }
        } header: {
            Text("Plans")
        } footer: {
            if let days = configuration?.periodDays {
                Text("Access lasts \(days) days. It does not renew automatically.")
            }
            if hasActivePass { Text("You can buy another pass after the active period ends.") }
        }
        .animation(reduceMotion || lessMotion ? nil : SoftUI.motion, value: selected)
        .task(id: account.user.id) { selected = account.activePlan ?? ""; await load() }
    }

    private func product(for plan: Account.Plan) -> Product? {
        products.first { $0.id == "app.fourcloud.mobile." + plan.id + ".30days" }
    }

    private func load() async {
        fetching = true
        defer { fetching = false }
        do {
            let config = try await store.storeKitConfiguration()
            configuration = config
            products = config.available ? try await Product.products(for: config.productIds).filter { $0.type == .nonRenewable } : []
            notice = nil
        } catch { if !Task.isCancelled { notice = error.localizedDescription } }
    }

    private func buy(_ product: Product) async {
        guard !busy, !hasActivePass, let token = configuration?.accountToken else { return }
        busy = true
        notice = nil
        defer { busy = false }
        do {
            switch try await product.purchase(options: [.appAccountToken(token)]) {
            case .success(let result):
                try await store.completeAppStorePurchase(result)
                notice = String(localized: "Purchase confirmed.")
            case .pending:
                notice = String(localized: "The App Store is waiting for purchase approval.")
            case .userCancelled: break
            @unknown default:
                notice = String(localized: "The App Store returned an unknown purchase result.")
            }
        } catch { notice = error.localizedDescription }
    }

    private func restore() async {
        guard !busy, let config = configuration, let token = config.accountToken else { return }
        busy = true
        notice = nil
        defer { busy = false }
        do {
            try await AppStore.sync()
            var restored = false
            for await result in StoreKit.Transaction.all {
                guard !Task.isCancelled else { return }
                guard case .verified(let transaction) = result, transaction.appAccountToken == token,
                      config.productIds.contains(transaction.productID) else { continue }
                try await store.completeAppStorePurchase(result)
                restored = true
            }
            notice = restored ? String(localized: "Purchases checked.") : String(localized: "No purchases for this Fourcloud account.")
        } catch { notice = error.localizedDescription }
    }
}
