#if os(iOS)
import MediaPlayer
import UIKit

/// Lock screen and Control Center (docs/03 mục 14): `MPNowPlayingInfoCenter` and `MPRemoteCommandCenter`.
/// iOS only, main actor. Only play, pause and play/pause are enabled (R-F14-3).
@MainActor
final class NowPlayingController {
    struct Commands {
        let play: () -> Void
        let pause: () -> Void
        let toggle: () -> Void
    }

    static let artworkName = "NowPlayingArtwork"
    static let artist = "Noize"

    private var registrations: [(command: MPRemoteCommand, target: Any)] = []
    private var artwork: MPMediaItemArtwork?

    func activate(_ commands: Commands) {
        let center = MPRemoteCommandCenter.shared()
        let play = commands.play
        let pause = commands.pause
        let toggle = commands.toggle
        center.playCommand.isEnabled = true
        center.pauseCommand.isEnabled = true
        center.togglePlayPauseCommand.isEnabled = true
        registrations.append((center.playCommand, center.playCommand.addTarget { _ in
            play()
            return .success
        }))
        registrations.append((center.pauseCommand, center.pauseCommand.addTarget { _ in
            pause()
            return .success
        }))
        registrations.append((center.togglePlayPauseCommand, center.togglePlayPauseCommand.addTarget { _ in
            toggle()
            return .success
        }))
        let disabled: [MPRemoteCommand] = [
            center.stopCommand, center.nextTrackCommand, center.previousTrackCommand,
            center.skipForwardCommand, center.skipBackwardCommand, center.seekForwardCommand,
            center.seekBackwardCommand, center.changePlaybackPositionCommand, center.changePlaybackRateCommand,
            center.changeRepeatModeCommand, center.changeShuffleModeCommand,
            center.likeCommand, center.dislikeCommand, center.bookmarkCommand,
            center.enableLanguageOptionCommand, center.disableLanguageOptionCommand,
        ]
        for command in disabled {
            command.isEnabled = false
        }
        if let image = UIImage(named: Self.artworkName) {
            artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        }
    }

    func deactivate() {
        for registration in registrations {
            registration.command.removeTarget(registration.target)
        }
        registrations.removeAll()
    }

    /// `progress` nil = live stream (no progress bar).
    func update(title: String, isPlaying: Bool, progress: (elapsed: Double, total: Double)?) {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: title,
            MPMediaItemPropertyArtist: Self.artist,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
        ]
        if let artwork {
            info[MPMediaItemPropertyArtwork] = artwork
        }
        if let progress {
            info[MPMediaItemPropertyPlaybackDuration] = max(0, progress.total)
            info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = min(max(0, progress.elapsed), max(0, progress.total))
            info[MPNowPlayingInfoPropertyIsLiveStream] = false
        } else {
            info[MPNowPlayingInfoPropertyIsLiveStream] = true
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}
#endif
