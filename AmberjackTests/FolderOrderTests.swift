import Foundation
import Testing
@testable import Amberjack

@Suite struct FolderOrderTests {
    private func url(_ path: String) -> URL {
        URL(fileURLWithPath: "/music/" + path)
    }

    /// Arranges the files by track number, with the positions given by file name.
    private func arrange(_ paths: [String], _ positions: [String: TrackPosition]) async -> [String] {
        let arranged = await FolderOrder.trackNumber.arrange(paths.map(url)) { file in
            positions[file.lastPathComponent] ?? TrackPosition()
        }
        return arranged.map { $0.path.replacingOccurrences(of: "/music/", with: "") }
    }

    @Test func defaultIsFileName() {
        #expect(FolderOrder.named(nil) == .filename)
        #expect(FolderOrder.named("sideways") == .filename)
        #expect(FolderOrder.named("trackNumber") == .trackNumber)
    }

    @Test func fileNameOrderLeavesTheFilesAlone() async {
        let files = [url("b.mp3"), url("a.mp3")]
        let arranged = await FolderOrder.filename.arrange(files) { _ in
            Issue.record("no tags are read for the file name order")
            return TrackPosition()
        }
        #expect(arranged == files)
    }

    @Test func tracksGoByNumberNotName() async {
        let order = await arrange(
            ["Album/Alpha.mp3", "Album/Beta.mp3", "Album/Gamma.mp3"],
            ["Alpha.mp3": .init(track: 3), "Beta.mp3": .init(track: 1), "Gamma.mp3": .init(track: 2)]
        )
        #expect(order == ["Album/Beta.mp3", "Album/Gamma.mp3", "Album/Alpha.mp3"])
    }

    @Test func discsComeBeforeTracks() async {
        let order = await arrange(
            ["Album/a.mp3", "Album/b.mp3", "Album/c.mp3", "Album/d.mp3"],
            [
                "a.mp3": .init(disc: 2, track: 1), "b.mp3": .init(disc: 1, track: 2),
                "c.mp3": .init(disc: 2, track: 2), "d.mp3": .init(track: 1),
            ]
        )
        #expect(order == ["Album/d.mp3", "Album/b.mp3", "Album/a.mp3", "Album/c.mp3"])
    }

    @Test func filesWithoutANumberFollowByName() async {
        let order = await arrange(
            ["Album/a.wav", "Album/b.mp3", "Album/c.wav", "Album/d.mp3"],
            ["b.mp3": .init(track: 2), "d.mp3": .init(disc: 2, track: 1)]
        )
        #expect(order == ["Album/b.mp3", "Album/d.mp3", "Album/a.wav", "Album/c.wav"])
    }

    @Test func albumsInOneDropAreNotMixed() async {
        let order = await arrange(
            ["One/x.mp3", "One/y.mp3", "Two/p.mp3", "Two/q.mp3"],
            [
                "x.mp3": .init(track: 2), "y.mp3": .init(track: 1),
                "p.mp3": .init(track: 2), "q.mp3": .init(track: 1),
            ]
        )
        #expect(order == ["One/y.mp3", "One/x.mp3", "Two/q.mp3", "Two/p.mp3"])
    }

    @Test func numbersAreReadFromTagText() {
        #expect(TrackPosition.number(from: "7") == 7)
        #expect(TrackPosition.number(from: "07/12") == 7)
        #expect(TrackPosition.number(from: " 3 ") == 3)
        #expect(TrackPosition.number(from: "0") == nil)
        #expect(TrackPosition.number(from: "A1") == nil)
        #expect(TrackPosition.number(from: "") == nil)
    }

    @Test func numbersAreReadFromITunesAtoms() {
        #expect(TrackPosition.number(fromAtom: Data([0, 0, 0, 7, 0, 12, 0, 0])) == 7)
        #expect(TrackPosition.number(fromAtom: Data([0, 0, 1, 4])) == 260)
        #expect(TrackPosition.number(fromAtom: Data([0, 0, 0, 0, 0, 12])) == nil)
        #expect(TrackPosition.number(fromAtom: Data([0, 7])) == nil)
    }

    /// The model's setting decides the order of a folder that is added.
    @MainActor @Test func theModelAddsAFolderInTheChosenOrder() async throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("AmberjackTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        // Empty files carry no track numbers, so both orders come out by name;
        // what is checked is that either setting adds the folder whole.
        for name in ["b.mp3", "a.mp3"] {
            try Data().write(to: folder.appendingPathComponent(name))
        }
        for order in FolderOrder.allCases {
            let model = PlayerModel()
            model.folderOrder = order
            await model.add([folder]).value
            #expect(model.playlist.tracks.map(\.url.lastPathComponent) == ["a.mp3", "b.mp3"])
        }
    }

    /// Only the dropped folder's files are rearranged; a file dropped on its
    /// own stays where it was put.
    @Test func foldersAreArrangedAndSingleFilesAreNot() async throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("AmberjackTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let album = folder.appendingPathComponent("Album", isDirectory: true)
        try FileManager.default.createDirectory(at: album, withIntermediateDirectories: true)
        for name in ["Album/a.mp3", "Album/b.mp3", "z.mp3", "y.mp3"] {
            try Data().write(to: folder.appendingPathComponent(name))
        }
        let numbers = ["a.mp3": 2, "b.mp3": 1, "z.mp3": 1, "y.mp3": 2]
        let single = [folder.appendingPathComponent("y.mp3"), folder.appendingPathComponent("z.mp3")]

        let byNumber = await PlayerModel.audioFiles(in: single + [album], order: .trackNumber) { file in
            TrackPosition(track: numbers[file.lastPathComponent])
        }
        #expect(byNumber.map(\.lastPathComponent) == ["y.mp3", "z.mp3", "b.mp3", "a.mp3"])

        let byName = await PlayerModel.audioFiles(in: single + [album], order: .filename)
        #expect(byName.map(\.lastPathComponent) == ["y.mp3", "z.mp3", "a.mp3", "b.mp3"])
    }
}
