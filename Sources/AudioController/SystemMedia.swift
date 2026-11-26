import Foundation
import AppKit
import MediaPlayer

/// Lets the Mac's hardware media keys, AirPods/headphone buttons and Control Center control the INTERNAL player
/// from any app or window. This path needs NO Accessibility permission.
/// It is switched off in External mode so it never steals media keys from the other app you are controlling.
final class SystemMediaBridge {
    static let shared = SystemMediaBridge()

    private var timer: Timer?
    private var started = false

    private var active: Bool {
        AppController.shared.mode == .internalPlayer && AppController.shared.player.current != nil
    }

    private func handle(_ block: @escaping () -> Void) -> MPRemoteCommandHandlerStatus {
        guard active else { return .noActionableNowPlayingItem }
        DispatchQueue.main.async {
            block()
            AppController.shared.pokeMiniPlayer?()
        }
        return .success
    }

    func start() {
        guard !started else { return }
        started = true
        let c = MPRemoteCommandCenter.shared()
        let player = AppController.shared.player
        let settings = Settings.shared

        _ = c.playCommand.addTarget { [weak self] _ in
            self?.handle { if !player.isPlaying { player.resume() } } ?? .commandFailed
        }
        _ = c.pauseCommand.addTarget { [weak self] _ in
            self?.handle { player.pause() } ?? .commandFailed
        }
        _ = c.togglePlayPauseCommand.addTarget { [weak self] _ in
            self?.handle { player.togglePlay() } ?? .commandFailed
        }
        _ = c.nextTrackCommand.addTarget { [weak self] _ in
            self?.handle { player.next() } ?? .commandFailed
        }
        _ = c.previousTrackCommand.addTarget { [weak self] _ in
            self?.handle { player.previous() } ?? .commandFailed
        }
        c.skipForwardCommand.preferredIntervals = [NSNumber(value: 5)]
        c.skipBackwardCommand.preferredIntervals = [NSNumber(value: 5)]
        _ = c.skipForwardCommand.addTarget { [weak self] _ in
            self?.handle { player.seek(by: settings.activeProfile.seekForward) } ?? .commandFailed
        }
        _ = c.skipBackwardCommand.addTarget { [weak self] _ in
            self?.handle { player.seek(by: -settings.activeProfile.seekBack) } ?? .commandFailed
        }
        _ = c.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let e = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let t = e.positionTime
            return self?.handle { player.seek(to: t) } ?? .commandFailed
        }
        c.changePlaybackRateCommand.supportedPlaybackRates = [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2].map { NSNumber(value: $0) }
        _ = c.changePlaybackRateCommand.addTarget { [weak self] event in
            guard let e = event as? MPChangePlaybackRateCommandEvent else { return .commandFailed }
            let r = Double(e.playbackRate)
            return self?.handle { player.setRate(r) } ?? .commandFailed
        }

        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.update() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        update()
    }

    private func update() {
        let c = MPRemoteCommandCenter.shared()
        let center = MPNowPlayingInfoCenter.default()
        let player = AppController.shared.player
        let on = active

        let cmds: [MPRemoteCommand] = [c.playCommand, c.pauseCommand, c.togglePlayPauseCommand, c.nextTrackCommand,
                                       c.previousTrackCommand, c.skipForwardCommand, c.skipBackwardCommand,
                                       c.changePlaybackPositionCommand, c.changePlaybackRateCommand]
        for cmd in cmds where cmd.isEnabled != on { cmd.isEnabled = on }

        guard on, let t = player.current else {
            center.nowPlayingInfo = nil
            center.playbackState = .stopped
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: t.title,
            MPMediaItemPropertyArtist: t.artist,
            MPMediaItemPropertyAlbumTitle: t.album,
            MPMediaItemPropertyPlaybackDuration: player.duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: player.position,
            MPNowPlayingInfoPropertyPlaybackRate: player.isPlaying ? player.rate : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0
        ]
        if let img = player.artwork {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
        }
        center.nowPlayingInfo = info
        center.playbackState = player.isPlaying ? .playing : .paused
    }
}
