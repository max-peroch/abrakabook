import SwiftUI

struct ErrorText: View {
    let text: String
    var maxHeight: CGFloat = 90
    var onDismiss: (() -> Void)? = nil
    @State private var height: CGFloat = 0

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            scrollingText
            if let onDismiss = onDismiss {
                Button(action: onDismiss) {
                    Image(systemName: "xmark.circle.fill").foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
                .help("Dismiss")
                .accessibilityLabel("Dismiss")
            }
        }
    }

    private var scrollingText: some View {
        ScrollView(.vertical, showsIndicators: true) {
            Text(text)
                .font(.caption)
                .foregroundColor(.red)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(GeometryReader { proxy in
                    Color.clear.preference(key: HeightKey.self, value: proxy.size.height)
                })
        }
        .onPreferenceChange(HeightKey.self) { height = $0 }
        .frame(height: min(max(height, 14), maxHeight))
    }

    private struct HeightKey: PreferenceKey {
        static var defaultValue: CGFloat = 0
        static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
    }
}
