import Foundation

enum RepeatMode: String, Codable, CaseIterable, Sendable {
    case off, all, one

    var next: RepeatMode {
        switch self {
        case .off: .all
        case .all: .one
        case .one: .off
        }
    }
}

/// The play queue: an ordered list of tracks, a current track, and the rules
/// for moving between them. Pure value logic with no audio or UI dependencies.
struct Playlist: Sendable {
    enum Advance: Sendable {
        /// The current track played to its end.
        case auto
        /// The user asked for the next track.
        case manual
    }

    private(set) var tracks: [Track] = []
    private(set) var currentID: Track.ID?
    var repeatMode: RepeatMode = .off
    var shuffle = false {
        didSet { if shuffle != oldValue { reshuffle() } }
    }

    /// Play order used while shuffle is on. Always holds exactly the track ids.
    private var shuffleOrder: [Track.ID] = []

    init(tracks: [Track] = [], currentID: Track.ID? = nil, shuffle: Bool = false, repeatMode: RepeatMode = .off) {
        self.tracks = tracks
        self.currentID = tracks.contains { $0.id == currentID } ? currentID : nil
        self.repeatMode = repeatMode
        self.shuffle = shuffle
        reshuffle()
    }

    var isEmpty: Bool { tracks.isEmpty }
    var count: Int { tracks.count }

    var current: Track? {
        guard let currentID else { return nil }
        return tracks.first { $0.id == currentID }
    }

    var currentIndex: Int? {
        guard let currentID else { return nil }
        return tracks.firstIndex { $0.id == currentID }
    }

    var totalDuration: TimeInterval {
        tracks.reduce(0) { $0 + ($1.duration ?? 0) }
    }

    // MARK: Editing

    mutating func append(_ newTracks: [Track]) {
        tracks.append(contentsOf: newTracks)
        // New tracks land at random positions after the current one, so they
        // are still reached in this pass through the shuffled order.
        let played = currentID.flatMap { shuffleOrder.firstIndex(of: $0) }.map { $0 + 1 } ?? 0
        for track in newTracks {
            shuffleOrder.insert(track.id, at: Int.random(in: played...shuffleOrder.count))
        }
    }

    mutating func remove(ids: Set<Track.ID>) {
        tracks.removeAll { ids.contains($0.id) }
        shuffleOrder.removeAll { ids.contains($0) }
        if let currentID, ids.contains(currentID) { self.currentID = nil }
    }

    mutating func clear() {
        tracks = []
        shuffleOrder = []
        currentID = nil
    }

    /// Same contract as SwiftUI's `move(fromOffsets:toOffset:)`.
    mutating func move(fromOffsets offsets: IndexSet, toOffset destination: Int) {
        let moving = offsets.map { tracks[$0] }
        let insertAt = destination - offsets.count { $0 < destination }
        tracks = tracks.enumerated().filter { !offsets.contains($0.offset) }.map(\.element)
        tracks.insert(contentsOf: moving, at: min(max(insertAt, 0), tracks.count))
    }

    mutating func update(id: Track.ID, title: String?, artist: String?, duration: TimeInterval?) {
        guard let index = tracks.firstIndex(where: { $0.id == id }) else { return }
        if let title, !title.isEmpty { tracks[index].title = title }
        if let artist, !artist.isEmpty { tracks[index].artist = artist }
        if let duration, duration.isFinite, duration > 0 { tracks[index].duration = duration }
    }

    // MARK: Navigation

    /// Makes the given track current. Returns it, or nil if it is not in the list.
    @discardableResult
    mutating func select(_ id: Track.ID) -> Track? {
        guard tracks.contains(where: { $0.id == id }) else { return nil }
        currentID = id
        return current
    }

    /// Moves to the next track and returns it. Returns nil, leaving the current
    /// track unchanged, when the end is reached with repeat off.
    @discardableResult
    mutating func advance(_ reason: Advance = .manual) -> Track? {
        if reason == .auto, repeatMode == .one, let current { return current }
        let order = playOrder
        guard !order.isEmpty else { return nil }
        guard let currentID, let index = order.firstIndex(of: currentID) else {
            self.currentID = order[0]
            return current
        }
        if index + 1 < order.count {
            self.currentID = order[index + 1]
        } else if repeatMode == .off {
            return nil
        } else {
            if shuffle {
                reshuffle(pinCurrentFirst: false)
                // Do not start the new pass with the track that just played.
                if shuffleOrder.count > 1, shuffleOrder[0] == currentID {
                    shuffleOrder.swapAt(0, shuffleOrder.count - 1)
                }
            }
            self.currentID = playOrder[0]
        }
        return current
    }

    /// Moves to the previous track and returns it. At the start it wraps to the
    /// end when repeat is on, and otherwise stays on the first track.
    @discardableResult
    mutating func retreat() -> Track? {
        let order = playOrder
        guard !order.isEmpty else { return nil }
        guard let currentID, let index = order.firstIndex(of: currentID) else {
            self.currentID = order[0]
            return current
        }
        if index > 0 {
            self.currentID = order[index - 1]
        } else if repeatMode != .off {
            self.currentID = order[order.count - 1]
        }
        return current
    }

    // MARK: Shuffle

    private var playOrder: [Track.ID] {
        shuffle ? shuffleOrder : tracks.map(\.id)
    }

    private mutating func reshuffle(pinCurrentFirst: Bool = true) {
        shuffleOrder = tracks.map(\.id).shuffled()
        if pinCurrentFirst, let currentID, let index = shuffleOrder.firstIndex(of: currentID) {
            shuffleOrder.swapAt(0, index)
        }
    }
}
