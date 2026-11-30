import AVFoundation
import Foundation

/// Configures `AVAudioSession` for background audio and CarPlay.
///
/// `.playback` is the only category that keeps playing while the phone is
/// locked and while the car owns the session. `notifyOthersOnDeactivation` is
/// on so that resuming a podcast after leaving the car does not fight for the
/// route.
public enum AudioSessionController {
    public static func activate() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .moviePlayback, policy: .longFormAudio)
        try session.setActive(true, options: [])
    }

    public static func deactivate() {
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }

    /// True when the current route is a CarPlay head unit.
    public static var isCarPlayRoute: Bool {
        AVAudioSession.sharedInstance().currentRoute.outputs.contains { output in
            output.portType == .carAudio
        }
    }
}
