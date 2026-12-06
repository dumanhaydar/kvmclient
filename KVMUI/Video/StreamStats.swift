import Foundation
import WebRTC

/// Live figures about the video stream, shown in the session's statistics overlay.
/// Rates and per-frame times are averaged over the last sampling interval.
struct StreamStats: Equatable {
    var framesPerSecond: Double?
    var resolution: CGSize?
    var codec: String?
    /// Time a frame waits in WebRTC's jitter buffer before decoding.
    var jitterBufferMs: Double?
    var decodeMs: Double?
    /// Network round trip to the KVM.
    var roundTripMs: Double?
    var megabitsPerSecond: Double?
    var framesDropped: Int?
    var packetsLost: Int?
    /// "host" (direct), "srflx"/"prflx" (through NAT) or "relay" (TURN).
    var path: String?
}

/// Turns successive WebRTC statistics reports into per-interval figures.
@MainActor
final class WebRTCStatsSampler {
    private struct Totals {
        var time: TimeInterval
        var framesDecoded: Double
        var decodeTime: Double
        var jitterDelay: Double
        var jitterEmitted: Double
        var bytes: Double
    }

    private var previous: Totals?

    func sample(_ peer: RTCPeerConnection) async -> StreamStats {
        let report = await withCheckedContinuation { continuation in
            peer.statistics { continuation.resume(returning: $0) }
        }
        let all = Array(report.statistics.values)
        var stats = StreamStats()

        guard let inbound = all.first(where: { $0.type == "inbound-rtp" && $0.string("kind") == "video" }) else {
            return stats
        }
        let now = Date.timeIntervalSinceReferenceDate
        let totals = Totals(time: now,
                            framesDecoded: inbound.number("framesDecoded") ?? 0,
                            decodeTime: inbound.number("totalDecodeTime") ?? 0,
                            jitterDelay: inbound.number("jitterBufferDelay") ?? 0,
                            jitterEmitted: inbound.number("jitterBufferEmittedCount") ?? 0,
                            bytes: inbound.number("bytesReceived") ?? 0)
        if let previous {
            let frames = totals.framesDecoded - previous.framesDecoded
            let seconds = totals.time - previous.time
            if seconds > 0 {
                stats.framesPerSecond = frames / seconds
                stats.megabitsPerSecond = (totals.bytes - previous.bytes) * 8 / seconds / 1_000_000
            }
            if frames > 0 { stats.decodeMs = (totals.decodeTime - previous.decodeTime) / frames * 1000 }
            let emitted = totals.jitterEmitted - previous.jitterEmitted
            if emitted > 0 { stats.jitterBufferMs = (totals.jitterDelay - previous.jitterDelay) / emitted * 1000 }
        }
        previous = totals

        if let width = inbound.number("frameWidth"), let height = inbound.number("frameHeight") {
            stats.resolution = CGSize(width: width, height: height)
        }
        stats.framesDropped = inbound.number("framesDropped").map(Int.init)
        stats.packetsLost = inbound.number("packetsLost").map(Int.init)
        if let codecID = inbound.string("codecId"), let codec = report.statistics[codecID] {
            stats.codec = codec.string("mimeType")?.components(separatedBy: "/").last
        }

        let pair = all.first { $0.type == "candidate-pair" && $0.values["nominated"] as? Bool == true && $0.string("state") == "succeeded" }
        if let pair {
            stats.roundTripMs = pair.number("currentRoundTripTime").map { $0 * 1000 }
            if let localID = pair.string("localCandidateId"), let local = report.statistics[localID] {
                stats.path = local.string("candidateType")
            }
        }
        return stats
    }
}

private extension RTCStatistics {
    func number(_ key: String) -> Double? { (values[key] as? NSNumber)?.doubleValue }
    func string(_ key: String) -> String? { values[key] as? String }
}
