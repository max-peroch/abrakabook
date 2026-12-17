import SwiftUI
import AppKit

struct DropView: View {
    @ObservedObject var store: DropStore
    @ObservedObject var plugins: PluginStore
    @ObservedObject private var image = VMImage.shared
    @ObservedObject private var release = CalibreRelease.shared
    var onClose: () -> Void
    var onSettings: () -> Void

    @State private var isTargeted = false

    var body: some View {
        VStack(spacing: 12) {
            dropZone
            vmStatus
            status
            recentList
            footer
        }
        .padding(14)
        .frame(width: 300, height: 360)
        .onExitCommand(perform: onClose)
    }

    @ViewBuilder
    private var vmStatus: some View {
        if !image.ready {
            VStack(alignment: .leading, spacing: 4) {
                if image.building {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("Setting up the virtual machine for calibre plugins. First launch only: 10 to 30 minutes.")
                            .font(.caption).foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let line = image.status {
                        Text(line).font(.caption2).foregroundColor(.secondary).lineLimit(1).truncationMode(.head)
                    }
                } else {
                    if let error = image.error { ErrorText(text: error) }
                    HStack(spacing: 6) {
                        Text("The virtual machine isn't set up").font(.caption).foregroundColor(.secondary)
                        Button("Try again") { image.build() }.buttonStyle(.borderless).font(.caption)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else if let line = release.status {
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text(line).font(.caption).foregroundColor(.secondary).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private var status: some View {
        if store.busyCount > 0 {
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text(store.busyCount > 1 ? "Running plugins… (\(store.busyCount - 1) waiting)" : "Running plugins…").font(.caption).foregroundColor(.secondary)
            }
        } else if let error = store.lastError {
            ErrorText(text: error, onDismiss: { store.lastError = nil })
        } else if let notice = store.lastNotice {
            Text(notice)
                .font(.caption)
                .foregroundColor(.orange)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var dropZone: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14)
                .fill(isTargeted ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.03))
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [7, 5]))
                .foregroundColor(isTargeted ? .accentColor : Color.secondary.opacity(0.5))
            VStack(spacing: 8) {
                Image(systemName: isTargeted ? "arrow.down.circle.fill" : "arrow.down.doc")
                    .font(.system(size: 30, weight: .regular))
                Text(isTargeted ? "Release to drop" : "Drop files here to apply transformation")
                    .font(.headline)
                    .multilineTextAlignment(.center)
                if let types = plugins.enabledPlugins.first?.accepts, !types.isEmpty {
                    Text(types.map { "." + $0 }.joined(separator: ", "))
                        .font(.caption2)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(.horizontal, 12)
            .foregroundColor(isTargeted ? .accentColor : .secondary)
        }
        .frame(height: 140)
        .scaleEffect(isTargeted ? 1.02 : 1.0)
        .animation(.easeOut(duration: 0.15), value: isTargeted)
        .onDrop(of: [.fileURL], isTargeted: $isTargeted) { providers in
            let fileProviders = providers.filter { $0.canLoadObject(ofClass: URL.self) }
            for provider in fileProviders {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url = url else { return }
                    Task { @MainActor in store.handle([url]) }
                }
            }
            return !fileProviders.isEmpty
        }
    }

    private var recentList: some View {
        Group {
            if store.files.isEmpty {
                Spacer()
                Text("Nothing dropped yet")
                    .font(.callout)
                    .foregroundColor(.secondary)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(store.files) { file in
                            FileRow(file: file) { store.reveal(file) }
                        }
                    }
                }
            }
        }
        .frame(maxHeight: .infinity)
    }

    private var footer: some View {
        HStack {
            Button(action: onSettings) { Image(systemName: "gearshape") }
                .help("Settings")
                .accessibilityLabel("Settings")
            if !store.files.isEmpty {
                Button("Clear") { store.clearList() }
            }
            Spacer()
        }
        .buttonStyle(.borderless)
        .font(.callout)
    }
}

private struct FileRow: View {
    let file: DroppedFile
    let onReveal: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: onReveal) {
            HStack(spacing: 8) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: file.url.path))
                    .resizable()
                    .frame(width: 20, height: 20)
                Text(file.url.lastPathComponent)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                if hovering {
                    Image(systemName: "magnifyingglass")
                        .foregroundColor(.secondary)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 6)
                .fill(hovering ? Color.primary.opacity(0.07) : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Show in Finder")
        .accessibilityLabel("Show \(file.url.lastPathComponent) in Finder")
    }
}
