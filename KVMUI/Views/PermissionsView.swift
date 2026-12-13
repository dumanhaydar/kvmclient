import SwiftUI

/// First-launch screen: asks for the permissions the app needs up front, so the system prompts
/// don't land in the middle of the first search or connection.
struct PermissionsView: View {
    let onDone: () -> Void

    @Environment(\.openURL) private var openURL
    @State private var localNetwork: LocalNetworkAccess.Status?
    @State private var isAskingLocalNetwork = false
    @State private var hasNoLocalNetwork = false
    @State private var askTask: Task<Void, Never>?
    #if os(macOS)
    @State private var accessibilityTrusted = SystemKeyInterceptor.isTrusted
    #endif

    var body: some View {
        VStack(spacing: 24) {
            VStack(spacing: 8) {
                Image(systemName: "hand.raised")
                    .font(.system(size: 40))
                    .foregroundStyle(.tint)
                Text("Before You Start").font(.title2.bold())
                Text("Allow what KVM Client needs now, so the system doesn't interrupt your first search or connection.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 20) {
                permission(icon: "wifi", title: "Local Network",
                           detail: "Required. Finds your KVMs and connects to them on this network.") {
                    localNetworkControl
                }
                #if os(macOS)
                if !SystemKeyInterceptor.isSandboxed {
                    permission(icon: "command", title: "Accessibility",
                               detail: "Optional. Sends system shortcuts such as ⌘Tab and ⌘Space to the remote computer instead of the Mac.") {
                        if accessibilityTrusted {
                            allowedLabel
                        } else {
                            Button("Allow…") { SystemKeyInterceptor.requestTrust() }
                        }
                    }
                }
                #endif
            }

            Button("Continue", action: onDone)
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
        }
        .padding(32)
        .frame(maxWidth: 480)
        .onDisappear { askTask?.cancel() }
        #if os(macOS)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            accessibilityTrusted = SystemKeyInterceptor.isTrusted
        }
        #endif
    }

    @ViewBuilder
    private var localNetworkControl: some View {
        if localNetwork == .allowed {
            allowedLabel
        } else if hasNoLocalNetwork {
            Text("Asked on first connection").font(.caption).foregroundStyle(.secondary)
        } else if isAskingLocalNetwork {
            VStack(alignment: .trailing, spacing: 4) {
                ProgressView().controlSize(.small)
                // Shown in case it was refused before: the system then asks no more.
                Button("Open Settings") { openLocalNetworkSettings() }
                    .font(.caption)
            }
        } else {
            Button("Allow") { askLocalNetwork() }
        }
    }

    private var allowedLabel: some View {
        Label("Allowed", systemImage: "checkmark.circle.fill")
            .foregroundStyle(.green)
    }

    private func permission(icon: String, title: LocalizedStringKey, detail: LocalizedStringKey,
                            @ViewBuilder control: () -> some View) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .font(.title2)
                .frame(width: 32)
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            control()
        }
    }

    /// Reaching an address on the local network brings up the system prompt; then waits for the answer.
    private func askLocalNetwork() {
        guard let address = LocalNetworkAccess.localAddress else {
            // No local network right now: the system will ask on the first connection.
            hasNoLocalNetwork = true
            return
        }
        isAskingLocalNetwork = true
        askTask = Task {
            await LocalNetworkAccess.waitUntilAllowed(address)
            guard !Task.isCancelled else { return }
            localNetwork = .allowed
            isAskingLocalNetwork = false
        }
    }

    private func openLocalNetworkSettings() {
        #if os(macOS)
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork")
        #else
        let url = URL(string: UIApplication.openSettingsURLString)
        #endif
        if let url { openURL(url) }
    }
}

#Preview {
    PermissionsView {}
}
