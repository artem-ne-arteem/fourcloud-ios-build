import SwiftUI

struct ChatExpenses: View {
    let runs: [Run]

    var body: some View {
        DisclosureGroup("Chat costs · latest 25 runs") {
            ForEach(runs) { run in
                if let lines = run.receipt, !lines.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Divider()
                        if let date = run.startedAt.flatMap(serverDate) {
                            Text(date.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                        }
                        Text("\(run.spentFc ?? 0) FC charged").font(.headline)
                        ForEach(lines) { item in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(verbatim: "\(item.position + 1).\(item.attempt) · \(item.model)").font(.subheadline)
                                Text("\(item.reservedFc) FC reserved")
                                if let cost = item.chargedFc, let released = item.releasedFc {
                                    Text("\(cost) FC charged · \(released) FC released")
                                } else {
                                    Text("Awaiting cost confirmation")
                                }
                            }.font(.caption).monospacedDigit()
                        }
                        Button("Copy run ID") { UIPasteboard.general.string = run.id }.font(.caption.bold())
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }.padding(14).plankton(18)
    }
}
