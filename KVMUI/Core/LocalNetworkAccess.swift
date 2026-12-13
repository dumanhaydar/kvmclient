import Foundation
import Network

/// Local network privacy (iOS 14+, macOS 15+). Until the user allows the app, every connection
/// to a LAN address fails at once, also while the system prompt is still on screen. There is no
/// API to read the setting, but a connection's path tells: it stays unsatisfied with
/// "local network denied". The first such connection also brings up the system prompt.
enum LocalNetworkAccess {
    enum Status { case allowed, denied }

    /// Whether the app may reach `host` (LAN address or name, optionally host:port). Nothing is
    /// sent: the answer comes from the system's path evaluation.
    static func status(of host: String) async -> Status {
        guard let endpoint = endpoint(host) else { return .allowed }
        return await withCheckedContinuation { continuation in
            let queue = DispatchQueue(label: "kvmclient.localnetwork")
            let connection = NWConnection(to: endpoint, using: .tcp)
            var done = false
            let finish: (Status) -> Void = { status in
                guard !done else { return }
                done = true
                connection.cancel()
                continuation.resume(returning: status)
            }
            let check = {
                if connection.currentPath?.unsatisfiedReason == .localNetworkDenied { finish(.denied) }
            }
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready: finish(.allowed)
                case .waiting(.posix(.ENETDOWN)): finish(.denied)
                case .waiting, .failed:
                    check()
                    finish(.allowed) // refused or unreachable: a network matter, not the permission
                default: check()
                }
            }
            connection.pathUpdateHandler = { _ in check() }
            connection.start(queue: queue)
            // A host that doesn't exist leaves the connection preparing: the path was allowed.
            queue.asyncAfter(deadline: .now() + 1) { check(); finish(.allowed) }
        }
    }

    /// Returns once access to `host` is allowed (the user answered the prompt or changed the
    /// setting), or when `keepWaiting` turns false or the task is cancelled.
    @MainActor
    static func waitUntilAllowed(_ host: String, while keepWaiting: () -> Bool = { true }) async {
        while keepWaiting(), !Task.isCancelled {
            if await status(of: host) == .allowed { return }
            try? await Task.sleep(for: .seconds(1))
        }
    }

    /// An address on this device's local network to ask about, nil without one (e.g. cellular only).
    @MainActor static var localAddress: String? {
        LANScanner.localSubnets().first?.hosts.first
    }

    private static func endpoint(_ host: String) -> NWEndpoint? {
        guard let url = URL(string: "http://\(host)"), let name = url.host(), !name.isEmpty else { return nil }
        return .hostPort(host: NWEndpoint.Host(name), port: NWEndpoint.Port(rawValue: UInt16(url.port ?? 80)) ?? .http)
    }
}
