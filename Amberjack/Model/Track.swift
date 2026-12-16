import Foundation

/// One entry in the playlist.
struct Track: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    let url: URL
    var title: String
    var artist: String?
    var duration: TimeInterval?

    init(id: UUID = UUID(), url: URL, title: String? = nil, artist: String? = nil, duration: TimeInterval? = nil) {
        self.id = id
        self.url = url
        self.title = title ?? url.deletingPathExtension().lastPathComponent
        self.artist = artist
        self.duration = duration
    }

    /// Fills in what was read from the file. Missing and empty values are ignored.
    mutating func fillIn(title: String?, artist: String?, duration: TimeInterval?) {
        if let title, !title.isEmpty { self.title = title }
        if let artist, !artist.isEmpty { self.artist = artist }
        if let duration, duration.isFinite, duration > 0 { self.duration = duration }
    }

    /// "Artist – Title" when the artist is known, otherwise just the title.
    var displayTitle: String {
        if let artist, !artist.isEmpty { return "\(artist) – \(title)" }
        return title
    }
}

enum TimeFormat {
    /// Formats seconds as `m:ss`, or `h:mm:ss` from one hour up.
    static func clock(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds)
        let (h, m, s) = (total / 3600, (total % 3600) / 60, total % 60)
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}
