import AVFoundation

/// The order the audio files of an added folder are put in.
enum FolderOrder: String, CaseIterable, Identifiable, Sendable {
    case filename, trackNumber

    var id: String { rawValue }

    var name: String {
        switch self {
        case .filename: "File Name"
        case .trackNumber: "Track Number"
        }
    }

    /// The order with the given raw value, or the default for a missing or unknown one.
    static func named(_ rawValue: String?) -> FolderOrder {
        rawValue.flatMap(FolderOrder.init(rawValue:)) ?? .filename
    }

    private static let readsAtOnce = 8

    /// Puts files that are already in file name order into this order.
    ///
    /// By track number, the files of each folder stay together, so that a
    /// folder holding several albums does not have its tracks mixed up. Inside
    /// a folder they go by disc, then track, then file name. Files without a
    /// track number follow the numbered ones, by file name.
    func arrange(
        _ files: [URL],
        position: @escaping @Sendable (URL) async -> TrackPosition = { await TrackPosition.read($0) }
    ) async -> [URL] {
        guard self == .trackNumber else { return files }
        var folders: [URL] = []
        var filesByFolder: [URL: [URL]] = [:]
        for file in files {
            let folder = file.deletingLastPathComponent()
            if filesByFolder[folder] == nil { folders.append(folder) }
            filesByFolder[folder, default: []].append(file)
        }
        var result: [URL] = []
        for folder in folders {
            let members = filesByFolder[folder] ?? []
            // A few files are read side by side; a folder can hold thousands.
            let positions = await withTaskGroup(of: (Int, TrackPosition).self) { group in
                var found = [TrackPosition](repeating: TrackPosition(), count: members.count)
                var next = 0
                func startNext() {
                    guard next < members.count else { return }
                    let (index, file) = (next, members[next])
                    group.addTask { (index, await position(file)) }
                    next += 1
                }
                for _ in 0..<Self.readsAtOnce { startNext() }
                for await (index, position) in group {
                    found[index] = position
                    startNext()
                }
                return found
            }
            // Equal positions keep their file name order.
            let order = members.indices.sorted {
                let (a, b) = (positions[$0].sortKey, positions[$1].sortKey)
                return a == b ? $0 < $1 : a < b
            }
            result += order.map { members[$0] }
        }
        return result
    }
}

/// Where a file sits on its album, as far as its tags say.
struct TrackPosition: Equatable, Sendable {
    var disc: Int?
    var track: Int?

    /// Numbered tracks first, by disc and track; a missing disc counts as the first.
    fileprivate var sortKey: (Int, Int, Int) {
        guard let track else { return (1, 0, 0) }
        return (0, disc ?? 1, track)
    }

    /// Reads the disc and track numbers from a file's tags.
    static func read(_ url: URL) async -> TrackPosition {
        let items = (try? await AVURLAsset(url: url).load(.metadata)) ?? []
        var position = TrackPosition()
        for item in items {
            // ID3 (MP3), iTunes (M4A) and Vorbis comments (FLAC, Ogg).
            switch item.identifier?.rawValue.lowercased() {
            case "id3/trck", "itsk/trkn", "vorb/tracknumber":
                if position.track == nil { position.track = await number(of: item) }
            case "id3/tpos", "itsk/disk", "vorb/discnumber":
                if position.disc == nil { position.disc = await number(of: item) }
            default:
                continue
            }
        }
        return position
    }

    private static func number(of item: AVMetadataItem) async -> Int? {
        if let text = try? await item.load(.stringValue), let number = number(from: text) {
            return number
        }
        if let data = try? await item.load(.dataValue) { return number(fromAtom: data) }
        return nil
    }

    /// The number at the start of a tag such as "7" or "7/12". Nil when there
    /// is none, or it is not above zero.
    static func number(from text: String) -> Int? {
        let digits = text.trimmingCharacters(in: .whitespaces).prefix { $0.isASCII && $0.isNumber }
        guard let number = Int(digits), number > 0 else { return nil }
        return number
    }

    /// The number in an iTunes `trkn` or `disk` atom: two reserved bytes, then
    /// the number and the total as 16-bit big-endian values.
    static func number(fromAtom data: Data) -> Int? {
        let bytes = [UInt8](data)
        guard bytes.count >= 4 else { return nil }
        let number = Int(bytes[2]) << 8 | Int(bytes[3])
        return number > 0 ? number : nil
    }
}
