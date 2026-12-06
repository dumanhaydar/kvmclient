import SwiftUI

/// Small live readout of the video stream, refreshed every second while shown.
struct StreamStatsOverlay: View {
    let session: KVMSession

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 2) {
            if let stats = session.stats {
                row("Frame rate", stats.framesPerSecond.map { "\(Int($0.rounded())) fps" })
                row("Resolution", stats.resolution.map { "\(Int($0.width))×\(Int($0.height))" })
                row("Codec", stats.codec)
                row("Jitter buffer", stats.jitterBufferMs.map(Self.milliseconds))
                row("Decoding", stats.decodeMs.map(Self.milliseconds))
                row("Network round trip", stats.roundTripMs.map(Self.milliseconds))
                row("Bitrate", stats.megabitsPerSecond.map { String(format: "%.1f Mb/s", $0) })
                row("Path", stats.path.map(Self.pathName))
                row("Frames dropped", stats.framesDropped.map(String.init))
                row("Packets lost", stats.packetsLost.map(String.init))
            } else {
                Text("Measuring…")
            }
        }
        .font(.caption.monospacedDigit())
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
        .environment(\.colorScheme, .dark)
        .task {
            while !Task.isCancelled {
                await session.sampleStats()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    @ViewBuilder
    private func row(_ title: LocalizedStringKey, _ value: String?) -> some View {
        if let value {
            GridRow {
                Text(title).foregroundStyle(.secondary)
                Text(value)
            }
        }
    }

    private static func milliseconds(_ value: Double) -> String {
        value < 10 ? String(format: "%.1f ms", value) : "\(Int(value.rounded())) ms"
    }

    private static func pathName(_ candidateType: String) -> String {
        switch candidateType {
        case "host": String(localized: "Direct")
        case "srflx", "prflx": String(localized: "Through NAT")
        case "relay": String(localized: "Relayed (TURN)")
        default: candidateType
        }
    }
}
