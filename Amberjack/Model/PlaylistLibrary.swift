import Foundation

/// A named playlist as it is kept while it is not the one being played.
struct StoredPlaylist: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var name: String
    var tracks: [Track]
    var currentID: Track.ID?

    init(id: UUID = UUID(), name: String, tracks: [Track] = [], currentID: Track.ID? = nil) {
        self.id = id
        self.name = name
        self.tracks = tracks
        self.currentID = currentID
    }
}

/// The user's named playlists and which one is active. There is always at
/// least one. Pure value logic with no audio or UI dependencies.
///
/// The active playlist's tracks live in the player's `Playlist` while it is
/// loaded; `store(tracks:currentID:)` copies them back here.
struct PlaylistLibrary: Sendable {
    static let defaultName = "Playlist"

    private(set) var playlists: [StoredPlaylist]
    private(set) var activeID: StoredPlaylist.ID

    init(playlists: [StoredPlaylist] = [], activeID: StoredPlaylist.ID? = nil) {
        let playlists = playlists.isEmpty ? [StoredPlaylist(name: Self.defaultName)] : playlists
        self.playlists = playlists
        self.activeID = playlists.contains { $0.id == activeID } ? activeID! : playlists[0].id
    }

    var active: StoredPlaylist {
        playlists.first { $0.id == activeID } ?? playlists[0]
    }

    var canDelete: Bool { playlists.count > 1 }

    /// Adds a playlist after the others and returns it. The name is made
    /// unique, and an empty name becomes the default one.
    @discardableResult
    mutating func add(name: String, tracks: [Track] = []) -> StoredPlaylist {
        let playlist = StoredPlaylist(name: uniqueName(name), tracks: tracks)
        playlists.append(playlist)
        return playlist
    }

    /// Makes the given playlist active. Returns it, or nil if there is none.
    @discardableResult
    mutating func activate(_ id: StoredPlaylist.ID) -> StoredPlaylist? {
        guard let playlist = playlists.first(where: { $0.id == id }) else { return nil }
        activeID = id
        return playlist
    }

    mutating func rename(_ id: StoredPlaylist.ID, to name: String) {
        guard let index = playlists.firstIndex(where: { $0.id == id }) else { return }
        playlists[index].name = uniqueName(name, excluding: id)
    }

    /// Removes a playlist. The last one cannot be removed. When the active
    /// playlist goes, its neighbour becomes active.
    @discardableResult
    mutating func remove(_ id: StoredPlaylist.ID) -> Bool {
        guard canDelete, let index = playlists.firstIndex(where: { $0.id == id }) else { return false }
        playlists.remove(at: index)
        if activeID == id {
            activeID = playlists[min(index, playlists.count - 1)].id
        }
        return true
    }

    /// Copies the playing queue back into the active playlist.
    mutating func store(tracks: [Track], currentID: Track.ID?) {
        guard let index = playlists.firstIndex(where: { $0.id == activeID }) else { return }
        playlists[index].tracks = tracks
        playlists[index].currentID = currentID
    }

    mutating func append(_ tracks: [Track], to id: StoredPlaylist.ID) {
        guard let index = playlists.firstIndex(where: { $0.id == id }) else { return }
        playlists[index].tracks.append(contentsOf: tracks)
    }

    mutating func updateTrack(
        _ trackID: Track.ID, in id: StoredPlaylist.ID,
        title: String?, artist: String?, duration: TimeInterval?
    ) {
        guard let index = playlists.firstIndex(where: { $0.id == id }),
              let trackIndex = playlists[index].tracks.firstIndex(where: { $0.id == trackID }) else { return }
        playlists[index].tracks[trackIndex].fillIn(title: title, artist: artist, duration: duration)
    }

    /// `name`, or `name 2`, `name 3`… when another playlist already has it.
    func uniqueName(_ name: String, excluding id: StoredPlaylist.ID? = nil) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = trimmed.isEmpty ? Self.defaultName : trimmed
        let taken = Set(playlists.filter { $0.id != id }.map { $0.name.lowercased() })
        if !taken.contains(base.lowercased()) { return base }
        var number = 2
        while taken.contains("\(base) \(number)".lowercased()) { number += 1 }
        return "\(base) \(number)"
    }
}
