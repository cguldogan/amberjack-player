import Foundation
import Testing
@testable import Amberjack

@Suite struct PlaylistFileTests {
    private let folder = URL(fileURLWithPath: "/lists", isDirectory: true)

    private func parse(_ text: String) -> [Track] {
        PlaylistFile.parse(Data(text.utf8), relativeTo: folder)
    }

    @Test func recognisesPlaylistFilesByExtension() {
        #expect(PlaylistFile.isPlaylist(URL(fileURLWithPath: "/a/mix.m3u")))
        #expect(PlaylistFile.isPlaylist(URL(fileURLWithPath: "/a/MIX.M3U8")))
        #expect(!PlaylistFile.isPlaylist(URL(fileURLWithPath: "/a/song.mp3")))
    }

    @Test func writtenPlaylistReadsBackTheSame() {
        let tracks = [
            Track(url: URL(fileURLWithPath: "/music/Ünï cødé/one, two.mp3"), title: "One, Two", artist: "Some Band", duration: 184.4),
            Track(url: URL(fileURLWithPath: "/music/untagged.flac")),
        ]
        let text = PlaylistFile.text(for: tracks)
        #expect(text.hasPrefix("#EXTM3U\n#EXTINF:184,Some Band - One, Two\n/music/Ünï cødé/one, two.mp3\n"))

        let loaded = parse(text)
        #expect(loaded.map(\.url) == tracks.map(\.url))
        #expect(loaded[0].title == "One, Two")
        #expect(loaded[0].artist == "Some Band")
        #expect(loaded[0].duration == 184)
        #expect(loaded[1].title == "untagged")
        #expect(loaded[1].artist == nil)
        #expect(loaded[1].duration == nil)
    }

    @Test func plainListWithoutHeaderLoads() {
        let loaded = parse("/music/a.mp3\n/music/b.mp3\n")
        #expect(loaded.map(\.url.path) == ["/music/a.mp3", "/music/b.mp3"])
        #expect(loaded[0].title == "a")
    }

    @Test func relativePathsResolveAgainstThePlaylistFolder() {
        let loaded = parse("a.mp3\nsub/b.mp3\n../other/c.mp3\nwin\\d.mp3\n")
        #expect(loaded.map(\.url.path) == ["/lists/a.mp3", "/lists/sub/b.mp3", "/other/c.mp3", "/lists/win/d.mp3"])
    }

    @Test func fileURLsLoadAndStreamsAreSkipped() {
        let loaded = parse("""
            #EXTM3U
            #EXTINF:-1,Radio
            http://example.com/stream.mp3
            file:///music/My%20Song.mp3
            #EXTINF:10,Kept
            /music/kept.mp3
            """)
        #expect(loaded.map(\.url.path) == ["/music/My Song.mp3", "/music/kept.mp3"])
        #expect(loaded[0].title == "My Song", "the stream's title is not carried over")
        #expect(loaded[1].title == "Kept")
    }

    @Test func byteOrderMarkWindowsLineEndingsAndCommentsAreHandled() {
        let loaded = parse("\u{FEFF}#EXTM3U\r\n# a comment\r\n\r\n#EXTINF:61, Artist - Title \r\n/music/a.mp3\r\n")
        #expect(loaded.count == 1)
        #expect(loaded[0].url.path == "/music/a.mp3")
        #expect(loaded[0].title == "Title")
        #expect(loaded[0].artist == "Artist")
        #expect(loaded[0].duration == 61)
    }

    @Test func latin1FilesStillLoad() {
        let data = Data("/music/caf".utf8) + Data([0xE9]) + Data(".mp3\n".utf8)
        let loaded = PlaylistFile.parse(data, relativeTo: folder)
        #expect(loaded.map(\.url.path) == ["/music/café.mp3"])
    }

    @Test func readsAndWritesFiles() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AmberjackTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let file = directory.appendingPathComponent("mix.m3u8")
        try PlaylistFile.write([Track(url: URL(fileURLWithPath: "/music/a.mp3"), title: "A")], to: file)
        try "song.mp3\n".write(to: directory.appendingPathComponent("relative.m3u"), atomically: true, encoding: .utf8)

        #expect(try PlaylistFile.read(file).map(\.url.path) == ["/music/a.mp3"])
        let relative = try PlaylistFile.read(directory.appendingPathComponent("relative.m3u"))
        #expect(relative.map(\.url.lastPathComponent) == ["song.mp3"])
        #expect(relative[0].url.deletingLastPathComponent().standardizedFileURL.path == directory.standardizedFileURL.path)
        #expect(throws: (any Error).self) { try PlaylistFile.read(directory.appendingPathComponent("missing.m3u")) }
    }
}
