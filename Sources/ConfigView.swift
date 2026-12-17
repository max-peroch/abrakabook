import SwiftUI

struct ConfigView: View {
    @ObservedObject var plugins: PluginStore
    private enum Tab: String, CaseIterable { case plugins = "Plugins", calibre = "calibre & VM" }
    @State private var tab = Tab.plugins

    var body: some View {
        if let choice = plugins.choices.first {
            PluginChoiceView(choice: choice, store: plugins)
                .id(choice.id)
        } else {
            list
        }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("", selection: $tab) {
                ForEach(Tab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            switch tab {
            case .plugins: pluginsTab
            case .calibre: calibreTab
            }
        }
        .padding(14)
        .frame(minWidth: 420, maxWidth: .infinity, minHeight: 380, maxHeight: .infinity)
        .onAppear { plugins.message = nil; plugins.reload() }
    }

    private var pluginsTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Enabled plugins run in order on every dropped file; each one's output is the next one's input.")
                .font(.caption)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text("Install Plugin… only takes a calibre plugin as a .zip archive, and only File type plugins (the kind calibre runs when you import a book). Other kinds, such as interface or metadata plugins, can't run here.")
                .font(.caption)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            let warnings = plugins.chainWarnings
            let lines = PluginTypes.lines(for: plugins.plugins)
            if plugins.plugins.isEmpty {
                emptyState
            } else {
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(Array(plugins.plugins.enumerated()), id: \.element.id) { index, plugin in
                            PluginRow(plugin: plugin,
                                      isFirst: index == 0,
                                      isLast: index == plugins.plugins.count - 1,
                                      store: plugins,
                                      typesLine: lines[plugin.id],
                                      warning: warnings[plugin.id])
                        }
                    }
                }
                .frame(maxHeight: .infinity)
            }

            if let message = plugins.message {
                ErrorText(text: message)
            }

            VStack(spacing: 8) {
                Button("Install Plugin…") { plugins.presentInstallPanel() }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .disabled(plugins.installing)
                if plugins.installing {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("Reading it in the VM (the first time it waits for the VM)…")
                            .font(.caption).foregroundColor(.secondary).lineLimit(2)
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var calibreTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView {
                VMImageRow(image: VMImage.shared)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: .infinity)
        }
        .onAppear { CalibreRelease.shared.loadVersions() }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Spacer()
            Text("No plugins installed").font(.callout).foregroundColor(.secondary)
            Text("Only calibre plugins of the File type, as a .zip archive, can be installed. They run in calibre in a virtual machine, on a copy of each file you drop.")
                .font(.caption)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct PluginRow: View {
    let plugin: Plugin
    let isFirst: Bool
    let isLast: Bool
    @ObservedObject var store: PluginStore
    var typesLine: String?
    var warning: String?
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            row
            if let typesLine = typesLine {
                Text(typesLine).font(.caption2).foregroundColor(warning == nil ? .secondary : .red).padding(.leading, 26)
            }
            if let warning = warning {
                Text(warning).font(.caption2).foregroundColor(.red).padding(.leading, 26)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 6)
            .fill(hovering ? Color.primary.opacity(0.07) : Color.clear))
        .onHover { hovering = $0 }
    }

    private var row: some View {
        HStack(spacing: 6) {
            Toggle(plugin.name, isOn: Binding(get: { plugin.enabled },
                                              set: { store.setEnabled(plugin, $0) }))
                .toggleStyle(.checkbox)
                .labelsHidden()
            Text(plugin.name)
                .lineLimit(1)
                .truncationMode(.middle)
                .foregroundColor(warning != nil ? .red : plugin.enabled ? .primary : .secondary)
            Spacer()
            Button { store.move(plugin, by: -1) } label: { Image(systemName: "chevron.up") }
                .disabled(isFirst)
                .help("Run earlier")
                .accessibilityLabel("Run \(plugin.name) earlier")
            Button { store.move(plugin, by: 1) } label: { Image(systemName: "chevron.down") }
                .disabled(isLast)
                .help("Run later")
                .accessibilityLabel("Run \(plugin.name) later")
            Button { store.remove(plugin) } label: { Image(systemName: "trash") }
                .help("Move to Trash")
                .accessibilityLabel("Move \(plugin.name) to the Trash")
        }
        .buttonStyle(.borderless)
    }
}

private struct VMImageRow: View {
    @ObservedObject var image: VMImage
    @ObservedObject private var release = CalibreRelease.shared
    @State private var memory = CalibreVM.memoryMB
    @State private var version = CalibreRelease.configured
    @State private var hint: String?
    private static let memoryHint = "RAM for the virtual machine: a ceiling, not a reservation. Raise it for large books. Changing it restarts the VM."
    private static let versionHint = "The calibre release the VM installs every time it starts. Changing it restarts the VM, which downloads the new release."

    private var choices: [String] {
        release.versions + (version.isEmpty || release.versions.contains(version) ? [] : [version])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: image.ready ? "checkmark.shield" : "shield")
                    .foregroundColor(image.ready ? .green : .secondary)
                Text(image.ready ? "calibre plugins run in a virtual machine"
                                 : image.building ? "Setting up the virtual machine (first launch only)…"
                                 : "The virtual machine isn't set up")
                    .font(.caption)
                    .lineLimit(2)
                Spacer()
                if image.building {
                    ProgressView().controlSize(.small)
                } else if !image.ready {
                    Button(image.error == nil ? "Set up" : "Try again") { image.build() }
                        .help("Downloads a small Debian system for the virtual machine (about 400 MB of disk, 10 to 30 minutes). calibre itself is installed in it each time it starts.")
                }
            }
            if image.ready {
                HStack(spacing: 6) {
                    Text("Memory").font(.caption).foregroundColor(.secondary)
                    Picker("", selection: Binding(get: { memory }, set: { memory = $0; CalibreVM.setMemory($0) })) {
                        ForEach(CalibreVM.memoryChoices, id: \.self) { mb in
                            Text(mb < 1024 ? "\(mb) MB" : "\(mb / 1024) GB").tag(mb)
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                    Spacer()
                }
                .contentShape(Rectangle())
                .onHover { inside in if inside { hint = Self.memoryHint } else if hint == Self.memoryHint { hint = nil } }
            }
            if image.ready {
                HStack(spacing: 6) {
                    Text("calibre").font(.caption).foregroundColor(.secondary)
                    Picker("", selection: Binding(get: { version }, set: { version = $0; release.save($0) })) {
                        Text("Latest").tag("")
                        ForEach(choices, id: \.self) { Text($0).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                    Spacer()
                }
                .contentShape(Rectangle())
                .onHover { inside in if inside { hint = Self.versionHint } else if hint == Self.versionHint { hint = nil } }
                if let status = release.status {
                    HStack(spacing: 4) { ProgressView().controlSize(.mini); Text(status).font(.caption2).foregroundColor(.secondary) }
                } else if let active = release.active, release.details == nil {
                    Text("calibre \(active) is installed in the virtual machine").font(.caption2).foregroundColor(.secondary)
                }
                if let details = release.details { Text(details).font(.caption2).foregroundColor(.secondary) }
                if let error = release.error { ErrorText(text: error, onDismiss: nil) }
            }
            if image.ready {
                Divider()
                Text(hint ?? " ")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 30, alignment: .topLeading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if image.building, let status = image.status {
                Text(status).font(.caption2).foregroundColor(.secondary).lineLimit(1).truncationMode(.head)
            }
            if let error = image.error {
                ErrorText(text: error, onDismiss: nil)
            }
        }
    }
}
