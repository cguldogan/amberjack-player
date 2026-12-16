import Foundation
import Testing
@testable import Amberjack

@Suite struct PlaylistLibraryTests {
    private func track(_ name: String) -> Track {
        Track(url: URL(fileURLWithPath: "/music/\(name).mp3"))
    }

    @Test func startsWithOneEmptyPlaylist() {
        let library = PlaylistLibrary()
        #expect(library.playlists.count == 1)
        #expect(library.active.name == "Playlist")
        #expect(library.active.tracks.isEmpty)
        #expect(!library.canDelete)
    }

    @Test func unknownActiveIDFallsBackToTheFirstPlaylist() {
        let lists = [StoredPlaylist(name: "A"), StoredPlaylist(name: "B")]
        #expect(PlaylistLibrary(playlists: lists, activeID: UUID()).activeID == lists[0].id)
        #expect(PlaylistLibrary(playlists: lists, activeID: lists[1].id).activeID == lists[1].id)
    }

    @Test func addedPlaylistsGetUniqueNames() {
        var library = PlaylistLibrary()
        let names = ["Playlist", "playlist", "  Road Trip ", " "].map { library.add(name: $0).name }
        #expect(names == ["Playlist 2", "playlist 3", "Road Trip", "Playlist 4"])
        #expect(library.playlists.count == 5)
        #expect(library.active.name == "Playlist", "adding does not switch")
    }

    @Test func renameKeepsNamesUniqueButAllowsTheSameName() {
        var library = PlaylistLibrary()
        let other = library.add(name: "Other")
        library.rename(other.id, to: "Playlist")
        #expect(library.playlists[1].name == "Playlist 2")
        library.rename(other.id, to: "Playlist 2")
        #expect(library.playlists[1].name == "Playlist 2")
        library.rename(other.id, to: "Mix")
        #expect(library.playlists.map(\.name) == ["Playlist", "Mix"])
    }

    @Test func activatingAndStoringKeepTracksWithTheirPlaylist() {
        var library = PlaylistLibrary()
        let first = library.activeID
        let a = track("a")
        library.store(tracks: [a], currentID: a.id)

        let second = library.add(name: "Second", tracks: [track("b"), track("c")])
        let activated = library.activate(second.id)
        #expect(activated?.tracks.count == 2)
        #expect(library.active.id == second.id)
        let missing = library.activate(UUID())
        #expect(missing == nil)
        #expect(library.activeID == second.id)

        library.activate(first)
        #expect(library.active.tracks == [a])
        #expect(library.active.currentID == a.id)
    }

    @Test func removingTheActivePlaylistActivatesItsNeighbour() {
        var library = PlaylistLibrary()
        let first = library.activeID
        let second = library.add(name: "Second")
        let third = library.add(name: "Third")

        library.activate(second.id)
        let removedSecond = library.remove(second.id)
        #expect(removedSecond)
        #expect(library.activeID == third.id)
        let removedThird = library.remove(third.id)
        #expect(removedThird)
        #expect(library.activeID == first)
        let removedLast = library.remove(first)
        #expect(!removedLast, "the last playlist stays")
        #expect(library.playlists.count == 1)
    }

    @Test func removingAnotherPlaylistKeepsTheActiveOne() {
        var library = PlaylistLibrary()
        let first = library.activeID
        let second = library.add(name: "Second")
        library.remove(second.id)
        #expect(library.playlists.count == 1)
        #expect(library.activeID == first)
    }

    @Test func tracksCanBeAddedToAndUpdatedInAnInactivePlaylist() {
        var library = PlaylistLibrary()
        let other = library.add(name: "Other")
        let a = track("a")
        library.append([a], to: other.id)
        library.updateTrack(a.id, in: other.id, title: "Title", artist: "", duration: 12)
        let stored = library.playlists[1].tracks[0]
        #expect(stored.title == "Title")
        #expect(stored.artist == nil)
        #expect(stored.duration == 12)
        #expect(library.active.tracks.isEmpty)
    }
}
