import Foundation
import Testing
@testable import Amberjack

@Suite struct PlaylistTests {
    private func tracks(_ count: Int) -> [Track] {
        (1...count).map { Track(url: URL(fileURLWithPath: "/music/\($0).mp3")) }
    }

    @Test func titleDefaultsToFileName() {
        let track = Track(url: URL(fileURLWithPath: "/music/My Song.mp3"))
        #expect(track.title == "My Song")
        #expect(track.displayTitle == "My Song")
        #expect(Track(url: track.url, title: "T", artist: "A").displayTitle == "A – T")
    }

    @Test func advanceWalksInOrderAndStopsAtEnd() {
        let items = tracks(3)
        var playlist = Playlist(tracks: items)
        #expect(playlist.current == nil)
        #expect(playlist.advance()?.id == items[0].id)
        #expect(playlist.advance()?.id == items[1].id)
        #expect(playlist.advance()?.id == items[2].id)
        #expect(playlist.advance() == nil)
        #expect(playlist.currentID == items[2].id, "the last track stays current")
    }

    @Test func repeatAllWrapsBothWays() {
        let items = tracks(3)
        var playlist = Playlist(tracks: items, currentID: items[2].id, repeatMode: .all)
        #expect(playlist.advance(.auto)?.id == items[0].id)
        #expect(playlist.retreat()?.id == items[2].id)
    }

    @Test func repeatOneRepeatsOnlyOnAutoAdvance() {
        let items = tracks(3)
        var playlist = Playlist(tracks: items, currentID: items[0].id, repeatMode: .one)
        #expect(playlist.advance(.auto)?.id == items[0].id)
        #expect(playlist.advance(.manual)?.id == items[1].id)
    }

    @Test func retreatStaysOnFirstTrackWithoutRepeat() {
        let items = tracks(3)
        var playlist = Playlist(tracks: items, currentID: items[1].id)
        #expect(playlist.retreat()?.id == items[0].id)
        #expect(playlist.retreat()?.id == items[0].id)
    }

    @Test func emptyPlaylistHasNothingToPlay() {
        var playlist = Playlist()
        #expect(playlist.advance() == nil)
        #expect(playlist.retreat() == nil)
    }

    @Test func currentIDNotInListIsDropped() {
        let playlist = Playlist(tracks: tracks(2), currentID: UUID())
        #expect(playlist.currentID == nil)
    }

    @Test func shuffleVisitsEveryTrackOncePerPass() {
        let items = tracks(20)
        var playlist = Playlist(tracks: items, currentID: items[4].id, shuffle: true)
        var seen: Set<Track.ID> = [items[4].id]
        while let next = playlist.advance(.auto) {
            #expect(seen.insert(next.id).inserted, "no track repeats within a pass")
        }
        #expect(seen.count == items.count)
    }

    @Test func shuffleWithRepeatDoesNotReplayTheSameTrackAtTheSeam() {
        let items = tracks(2)
        var playlist = Playlist(tracks: items, shuffle: true, repeatMode: .all)
        var previous = playlist.advance(.auto)?.id
        for _ in 0..<50 {
            let next = playlist.advance(.auto)?.id
            #expect(next != nil && next != previous)
            previous = next
        }
    }

    @Test func tracksAddedDuringShuffleAreStillReached() {
        let items = tracks(5)
        var playlist = Playlist(tracks: items, shuffle: true)
        playlist.advance()
        playlist.advance()
        let extra = Track(url: URL(fileURLWithPath: "/music/extra.mp3"))
        playlist.append([extra])
        var upcoming: [Track.ID] = []
        while let next = playlist.advance(.auto) { upcoming.append(next.id) }
        #expect(upcoming.contains(extra.id))
        #expect(upcoming.count == 4)
    }

    @Test func turningShuffleOffContinuesFromCurrentTrackInListOrder() {
        let items = tracks(5)
        var playlist = Playlist(tracks: items, currentID: items[2].id, shuffle: true)
        playlist.shuffle = false
        #expect(playlist.advance()?.id == items[3].id)
    }

    @Test func removingCurrentTrackClearsCurrent() {
        let items = tracks(3)
        var playlist = Playlist(tracks: items, currentID: items[1].id)
        playlist.remove(ids: [items[1].id])
        #expect(playlist.currentID == nil)
        #expect(playlist.tracks.map(\.id) == [items[0].id, items[2].id])
        playlist.remove(ids: [items[0].id])
        #expect(playlist.count == 1)
    }

    @Test func moveMatchesSwiftUISemantics() {
        let items = tracks(4)
        var playlist = Playlist(tracks: items, currentID: items[0].id)
        playlist.move(fromOffsets: [0], toOffset: 3)
        #expect(playlist.tracks.map(\.id) == [items[1].id, items[2].id, items[0].id, items[3].id])
        #expect(playlist.currentID == items[0].id)
        playlist.move(fromOffsets: [2, 3], toOffset: 0)
        #expect(playlist.tracks.map(\.id) == [items[0].id, items[3].id, items[1].id, items[2].id])
        playlist.move(fromOffsets: [0], toOffset: 4)
        #expect(playlist.tracks.last?.id == items[0].id)
    }

    @Test func updateFillsInTagsAndIgnoresEmptyValues() {
        let items = tracks(1)
        var playlist = Playlist(tracks: items)
        playlist.update(id: items[0].id, title: "", artist: "Artist", duration: 61)
        #expect(playlist.tracks[0].title == "1")
        #expect(playlist.tracks[0].artist == "Artist")
        #expect(playlist.totalDuration == 61)
    }

    @Test func fillInKeepsWhatIsAlreadyKnown() {
        var track = Track(url: URL(fileURLWithPath: "/music/a.mp3"), title: "Old", artist: "Someone", duration: 5)
        track.fillIn(title: nil, artist: "", duration: .nan)
        #expect(track == Track(id: track.id, url: track.url, title: "Old", artist: "Someone", duration: 5))
        track.fillIn(title: "New", artist: "Other", duration: 0)
        #expect(track.displayTitle == "Other – New")
        #expect(track.duration == 5)
    }

    @Test func clockFormatting() {
        #expect(TimeFormat.clock(0) == "0:00")
        #expect(TimeFormat.clock(65.9) == "1:05")
        #expect(TimeFormat.clock(3725) == "1:02:05")
        #expect(TimeFormat.clock(.nan) == "0:00")
    }
}
