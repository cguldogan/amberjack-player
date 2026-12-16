import Foundation

/// Reading and writing `.m3u` / `.m3u8` playlist files. Pure text handling with
/// no audio or UI dependencies.
enum PlaylistFile {
    static let fileExtensions: Set<String> = ["m3u", "m3u8"]

    static func isPlaylist(_ url: URL) -> Bool {
        fileExtensions.contains(url.pathExtension.lowercased())
    }

    /// Reads the playlist file at `url`. Relative entries are resolved against
    /// the folder the file is in.
    static func read(_ url: URL) throws -> [Track] {
        parse(try Data(contentsOf: url), relativeTo: url.deletingLastPathComponent())
    }

    /// Parses playlist text. Entries that are not local files, such as web
    /// streams, are skipped. Files are not checked for existence, so a
    /// playlist for a drive that is not connected still loads.
    static func parse(_ data: Data, relativeTo folder: URL? = nil) -> [Track] {
        // `.m3u8` is UTF-8 by definition; old `.m3u` files are often Latin-1.
        let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
        var tracks: [Track] = []
        var info: (title: String?, artist: String?, duration: TimeInterval?)?

        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces.union(["\u{FEFF}"]))
            if line.isEmpty { continue }
            if line.hasPrefix("#") {
                if line.hasPrefix("#EXTINF:") { info = extendedInfo(line.dropFirst("#EXTINF:".count)) }
                continue
            }
            if let url = fileURL(line, relativeTo: folder) {
                tracks.append(Track(url: url, title: info?.title, artist: info?.artist, duration: info?.duration))
            }
            info = nil
        }
        return tracks
    }

    /// Extended M3U text for the tracks, with absolute paths.
    static func text(for tracks: [Track]) -> String {
        var lines = ["#EXTM3U"]
        for track in tracks {
            let seconds = track.duration.map { Int($0.rounded()) } ?? -1
            let title = [track.artist, track.title]
                .compactMap { $0 }.filter { !$0.isEmpty }
                .joined(separator: " - ")
                .split(whereSeparator: \.isNewline).joined(separator: " ")
            lines.append("#EXTINF:\(seconds),\(title)")
            lines.append(track.url.path)
        }
        return lines.joined(separator: "\n") + "\n"
    }

    static func write(_ tracks: [Track], to url: URL) throws {
        try Data(text(for: tracks).utf8).write(to: url, options: .atomic)
    }

    // MARK: Parsing

    /// The part of an `#EXTINF:` line after the colon: `<seconds>,<Artist> - <Title>`.
    private static func extendedInfo(_ body: Substring) -> (title: String?, artist: String?, duration: TimeInterval?) {
        let parts = body.split(separator: ",", maxSplits: 1, omittingEmptySubsequences: false)
        // Some writers add attributes after the seconds: `123 tvg-id="…",Title`.
        let seconds = parts[0].split(separator: " ").first.flatMap { TimeInterval($0) }
        let duration = seconds.flatMap { $0 > 0 ? $0 : nil }
        guard parts.count > 1 else { return (nil, nil, duration) }

        let name = parts[1].trimmingCharacters(in: .whitespaces)
        if name.isEmpty { return (nil, nil, duration) }
        if let dash = name.range(of: " - ") {
            let artist = String(name[..<dash.lowerBound]).trimmingCharacters(in: .whitespaces)
            let title = String(name[dash.upperBound...]).trimmingCharacters(in: .whitespaces)
            if !artist.isEmpty, !title.isEmpty { return (title, artist, duration) }
        }
        return (name, nil, duration)
    }

    private static func fileURL(_ entry: String, relativeTo folder: URL?) -> URL? {
        if entry.lowercased().hasPrefix("file:") {
            guard let url = URL(string: entry), url.isFileURL else { return nil }
            return url.standardizedFileURL
        }
        // Any other scheme is a stream, which Amberjack does not play.
        if entry.contains("://") { return nil }

        // Playlists written on Windows use backslashes.
        var path = entry
        if !path.hasPrefix("/"), !path.hasPrefix("~"), path.contains("\\") {
            path = path.replacing("\\", with: "/")
        }
        if path.hasPrefix("/") {
            return URL(fileURLWithPath: path).standardizedFileURL
        }
        if path.hasPrefix("~") {
            return URL(fileURLWithPath: NSString(string: path).expandingTildeInPath).standardizedFileURL
        }
        guard let folder else { return nil }
        return URL(fileURLWithPath: path, relativeTo: folder).standardizedFileURL
    }
}
