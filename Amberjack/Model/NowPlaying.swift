import Foundation

/// What Amberjack tells macOS about its playback. macOS sends the media keys,
/// Control Center and headphone buttons to an app that reports a track, so one
/// is reported whenever there is something to play, also before the first
/// play and after Stop. Pure value logic with no audio or UI dependencies.
struct NowPlaying: Equatable, Sendable {
    var title: String
    var artist: String?
    var duration: TimeInterval
    var elapsed: TimeInterval
    /// False means paused. A stopped player with a track to play reports
    /// paused too: reporting stopped hands the Play key to another app.
    var isPlaying: Bool

    /// What to report, or nil when there is nothing to play.
    /// `duration` and `elapsed` are those of the loaded file and are only
    /// used while playing or paused.
    static func report(
        state: PlayerModel.PlaybackState, playlist: Playlist,
        duration: TimeInterval, elapsed: TimeInterval
    ) -> NowPlaying? {
        guard let track = track(in: playlist) else { return nil }
        switch state {
        case .stopped:
            return NowPlaying(
                title: track.title, artist: track.artist,
                duration: track.duration ?? 0, elapsed: 0, isPlaying: false
            )
        case .playing, .paused:
            return NowPlaying(
                title: track.title, artist: track.artist,
                duration: duration, elapsed: elapsed, isPlaying: state == .playing
            )
        }
    }

    /// The current track, or the one Play would start when there is none.
    static func track(in playlist: Playlist) -> Track? {
        if let current = playlist.current { return current }
        var copy = playlist
        return copy.advance()
    }
}
