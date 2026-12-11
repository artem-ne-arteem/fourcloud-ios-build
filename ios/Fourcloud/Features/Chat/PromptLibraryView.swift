import SwiftUI

struct PromptLibraryView: View {
    @Environment(WorkspaceStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var value: String
    @State private var argument = ""

    init(initial: String) {
        _value = State(initialValue: initial)
    }

    var body: some View {
        let template = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let variable = argument.trimmingCharacters(in: .whitespacesAndNewlines)
        let result = template.replacingOccurrences(of: "{{…}}", with: variable)
        let combined = store.draft.isEmpty ? result : store.draft + "\n\n" + result
        NavigationStack {
            List {
                Section {
                    TextField("Shortcut text", text: $value, axis: .vertical)
                        .lineLimit(3...8)
                        .onChange(of: value) { _, next in
                            if next.utf16.count > 4000 { value = boundedInput(next, limit: 4000) }
                        }
                    if template.contains("{{…}}") {
                        TextField("Variable value", text: $argument)
                            .onChange(of: argument) { _, next in
                                if next.utf16.count > 4000 { argument = boundedInput(next, limit: 4000) }
                            }
                    }
                    Button("Save shortcut") {
                        store.shortcuts.insert(template, at: 0)
                        store.persist()
                    }.disabled(template.isEmpty || store.shortcuts.contains(template))
                    Button("Insert into chat") {
                        store.draft = combined
                        store.persist()
                        dismiss()
                    }.disabled(result.isEmpty || result == store.draft || combined.utf16.count > 4000 ||
                               (template.contains("{{…}}") && variable.isEmpty))
                    if combined.utf16.count > 4000 { Text("Combined draft exceeds 4000 characters").foregroundStyle(.secondary) }
                } footer: {
                    Text("Saved on this device. Use {{…}} for a variable.")
                }
                Section("My shortcuts") {
                    ForEach(store.shortcuts, id: \.self) { item in
                        Button { value = item; argument = "" } label: { Text(verbatim: item).lineLimit(2) }
                    }.onDelete { offsets in
                        store.shortcuts.remove(atOffsets: offsets)
                        store.persist()
                    }
                }
            }
            .navigationTitle("My shortcuts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}
