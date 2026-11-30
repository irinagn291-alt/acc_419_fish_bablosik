import SwiftUI

/// Each window owns its route. Concurrent windows share the sample's registration request.
struct LaunchContent<NativeContent: View>: View {
    @ViewBuilder let nativeContent: () -> NativeContent
    @State private var mode = DisplayMode.loading
    @State private var page: URL?
    @State private var pendingLink: NativeLink?

    var body: some View {
        Group {
            switch mode {
            case .loading:
                ProgressView()
            case .webContent:
                if let page {
                    ZStack {
                        Color.black.ignoresSafeArea()
                        WebContentView(url: page.absoluteString, handleAppLink: openAppLink)
                    }
                    .preferredColorScheme(.dark)
                }
            case .nativeInterface:
                nativeContent().environment(\.pendingNativeLink, $pendingLink)
            }
        }
        .onAppear {
            guard mode == .loading else { return }
            APIConfig.apply()
            AppRouter.shared.determineInitialRoute { route, address in
                guard mode == .loading else { return }
                page = address.flatMap(Self.pageURL)
                mode = route == .webContent && page != nil ? .webContent : .nativeInterface
            }
        }
        .onOpenURL { url in
            if url.isFileURL {
                openNative(url)
            } else {
                _ = openAppLink(url)
            }
        }
    }

    private static func pageURL(_ address: String) -> URL? {
        let raw = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }
        let candidate = URL(string: raw)
        let url = candidate?.scheme == nil ? URL(string: "https://" + raw) : candidate
        guard let url, let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = url.host, !host.isEmpty else { return nil }
        return url
    }

    private func openAppLink(_ url: URL) -> Bool {
        let types = Bundle.main.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]] ?? []
        let schemes = types.flatMap { $0["CFBundleURLSchemes"] as? [String] ?? [] }
        guard let scheme = url.scheme, schemes.contains(where: { $0.caseInsensitiveCompare(scheme) == .orderedSame }) else {
            return false
        }
        openNative(url)
        return true
    }

    private func openNative(_ url: URL) {
        pendingLink = NativeLink(url: url)
        mode = .nativeInterface
    }
}

// Deliver a widget link or imported document when its native destination has mounted.
private struct NativeLink: Identifiable {
    let id = UUID()
    let url: URL
}

private struct NativeLinkKey: EnvironmentKey {
    static let defaultValue: Binding<NativeLink?> = .constant(nil)
}

private extension EnvironmentValues {
    var pendingNativeLink: Binding<NativeLink?> {
        get { self[NativeLinkKey.self] }
        set { self[NativeLinkKey.self] = newValue }
    }
}

private struct NativeLinkHandler: ViewModifier {
    @Environment(\.pendingNativeLink) private var pending
    let handle: (URL) -> Void

    func body(content: Content) -> some View {
        content.onChange(of: pending.wrappedValue?.id, initial: true) {
            guard let link = pending.wrappedValue else { return }
            pending.wrappedValue = nil
            handle(link.url)
        }
    }
}

extension View {
    func onNativeURL(perform action: @escaping (URL) -> Void) -> some View {
        modifier(NativeLinkHandler(handle: action))
    }
}
