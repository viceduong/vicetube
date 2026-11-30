import Foundation

public enum InnerTubeError: LocalizedError, Sendable {
    case transport(URLError)
    case http(status: Int, body: String?)
    case decoding(String)
    case unplayable(status: String, reason: String?)
    case liveStreamRequiresAudioOnly
    case noPlayableStream
    case cancelled

    public var errorDescription: String? {
        switch self {
        case let .transport(error):
            return "Network unavailable: \(error.localizedDescription)"
        case let .http(status, _):
            return "YouTube returned HTTP \(status)."
        case .decoding:
            return "The response from YouTube could not be understood."
        case let .unplayable(status, reason):
            let detail = reason.map { ": \($0)" } ?? "."
            return "This video cannot be played (\(status))\(detail)"
        case .liveStreamRequiresAudioOnly:
            return "Live streams play as audio only."
        case .noPlayableStream:
            return "No playable audio or video stream was offered."
        case .cancelled:
            return "Cancelled."
        }
    }

    /// Whether surfacing a retry affordance makes sense.
    public var isRetryable: Bool {
        switch self {
        case .transport, .http: return true
        default: return false
        }
    }
}
