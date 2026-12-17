import SwiftUI

struct PluginChoiceView: View {
    let choice: PluginChoice
    @ObservedObject var store: PluginStore
    @State private var selected: Set<String>

    init(choice: PluginChoice, store: PluginStore) {
        self.choice = choice
        self.store = store
        _selected = State(initialValue: Set(choice.found.filter(\.supported).map(\.id)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Install from \(choice.archive.lastPathComponent)")
                .font(.headline)
                .lineLimit(1)
                .truncationMode(.middle)
            Text("This zip isn't a plugin itself, but these plugins are inside it. Tick the ones to install.")
                .font(.caption)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(choice.found) { plugin in
                        row(plugin)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: .infinity)

            HStack {
                if store.choices.count > 1 {
                    Text("\(store.choices.count - 1) more zip\(store.choices.count > 2 ? "s" : "") after this")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
                Button("Cancel") { store.cancel(choice) }
                Button(selected.count > 1 ? "Install \(selected.count)" : "Install") {
                    store.install(selected, from: choice)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(selected.isEmpty)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func row(_ plugin: FoundPlugin) -> some View {
        Toggle(isOn: Binding(get: { selected.contains(plugin.id) },
                             set: { if $0 { selected.insert(plugin.id) } else { selected.remove(plugin.id) } })) {
            VStack(alignment: .leading, spacing: 2) {
                Text(plugin.name)
                Text(plugin.supported ? plugin.location
                                      : "\(plugin.kind) plugin: Abrakabook only runs File type plugins")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .help(plugin.location)
            }
        }
        .toggleStyle(.checkbox)
        .disabled(!plugin.supported)
    }
}
