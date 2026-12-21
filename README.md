# Amberjack

A small, no-nonsense music player for macOS. Drop files in, press play.

Amberjack is for people who miss the compact desktop players of the late 1990s:
one little window, a playlist, an equalizer, and nothing to sign in to. It has
no library, no streaming and no accounts.

Website: <https://cguldogan.github.io/amberjack-player/>

![Amberjack playing a track](docs/screenshot.png)

## Features

- Plays the audio formats macOS can decode natively, such as MP3, AAC/M4A, FLAC, WAV and AIFF
- Playlist with drag-and-drop of files and folders, reordering, shuffle and repeat (off / all / one)
- Adds a dropped album folder by file name or by the track numbers in the tags (Playlist → Order Added Folders By)
- Named playlists: keep as many as you like and switch between them from the playlist's title or the Playlist menu
- Imports and exports `.m3u` / `.m3u8` playlist files
- 10-band equalizer with preamp
- Spectrum display in five styles (click it, or View → Visualizer): Bars, Mirror, Dots, Wave and Line
- Scrolling title, elapsed or remaining time
- Media keys, Control Center and headphone buttons, which come to Amberjack whenever it is open with something in the playlist
- "Open With" from Finder, and dropping files on the Dock icon
- Can be made the default player for audio and playlist files (Amberjack → Make Amberjack the Default Player)
- Six colour skins (View → Skin): Amber, Phosphor, Glacier, Orchid, Graphite and the light Paper
- Remembers the playlists, volume, equalizer, skin, visualizer and folder order between launches
- Collapses to a compact window when the playlist and equalizer are hidden

## Keyboard

| Key | Action |
| --- | --- |
| Space | Play / pause |
| ⌘. | Stop |
| ⌘→ / ⌘← | Next / previous track |
| ⇧⌘→ / ⇧⌘← | Forward / back 5 seconds |
| ⌘↑ / ⌘↓ | Volume up / down |
| ⇧⌘S | Shuffle |
| ⌘R | Cycle repeat mode |
| ⌘E | Show or hide the equalizer |
| ⌘L | Show or hide the playlist |
| ⌘O | Add files, folders or playlist files |
| ⌘N | New playlist |
| ⇧⌘O | Import a playlist file |
| ⌘S | Export the playlist as `.m3u8` |
| Delete | Remove the selected tracks |

Double-click a track to play it. Click the time to switch between elapsed and
remaining. Click the spectrum to change how it is drawn.

## Playlists

Click the playlist's name above the track list, or use the Playlist menu, to
switch playlists and to create, rename or delete one. Deleting a playlist never
touches the audio files. Choosing another playlist stops playback.

**Import Playlist…** reads an `.m3u` or `.m3u8` file into a new playlist named
after the file. Dropping such a file on the window, or opening it from Finder,
does the same. Relative paths are resolved against the playlist file's folder,
web streams are skipped, and entries whose files are missing are kept and
struck through when they fail to play.

**Export Playlist…** writes the current playlist as extended M3U in UTF-8
(`.m3u8`) with absolute paths, which other players can read.

## Media keys and the default player

While Amberjack is open and its playlist has a track in it, the Play key
starts Amberjack, also right after opening it, before the first play, and
after Stop. To get the keys that early, Amberjack tells macOS for a moment
that it is playing when it opens; no sound is made. It is then listed in
Control Center as paused, and Next and Previous there start playback.

When Amberjack is not open, macOS sends the Play key to Music; an app cannot
change that.

**Amberjack → Make Amberjack the Default Player** makes Finder open MP3, M4A,
AAC, FLAC, WAV, AIFF, AIFC, CAF, AU and M3U files with Amberjack. It is only
done when you choose it, and a message says how it went, type by type. macOS
may ask you to confirm. To change a type back, select such a file in Finder,
choose File → Get Info, pick another app under Open With and click Change All.

## Installing

Download `Amberjack-<version>.dmg` from the
[latest release](https://github.com/cguldogan/amberjack-player/releases/latest), open
it and drag Amberjack to Applications. It runs on Apple silicon and Intel Macs
with macOS 14 or later. Every change is released, so the newest release is
always the current state of the app. To update, replace the copy in
Applications with the new one; playlists and settings are kept.

The app is not signed or notarized, so macOS blocks the first launch:

1. Open Amberjack once and dismiss the warning.
2. Within the hour, go to System Settings → Privacy & Security, scroll down to
   Security and click **Open Anyway**.
3. Confirm that you want to open it; macOS may ask for your login password.

macOS remembers this, and later launches are normal. If there is no **Open
Anyway** button, or macOS says the app is damaged, clear the quarantine flag
in Terminal instead:

```sh
xattr -dr com.apple.quarantine /Applications/Amberjack.app
```

Each release also carries a `.sha256` file. To check the download, put both
files in one folder and run `shasum -a 256 -c Amberjack-<version>.dmg.sha256`
there.

If you would rather not trust a downloaded binary, build it from source.

## Building

Requirements: macOS 14 or later, a recent Xcode with Swift 6 (developed and
tested with Xcode 27 on macOS 26), and
[XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```sh
xcodegen generate
xcodebuild -project Amberjack.xcodeproj -scheme Amberjack -configuration Release -derivedDataPath build build
open build/Build/Products/Release/Amberjack.app
```

Or run `xcodegen generate`, open `Amberjack.xcodeproj` and press Run.

Code signing is turned off, so no Apple developer account is needed. The Xcode
project is generated from `project.yml` and is not
checked in.

To make the disk image, run `Scripts/make-dmg.sh`; it writes
`dist/Amberjack-<version>.dmg` and its checksum in a `.sha256` file beside it.
The version is the one in `project.yml`; set `AMBERJACK_VERSION`, and
optionally `AMBERJACK_BUILD`, to build another.

### Tests

```sh
xcodebuild -project Amberjack.xcodeproj -scheme Amberjack -derivedDataPath build test
```

The playlist, playlist library, playlist file and Now Playing tests are pure
logic. The default player tests use a stand-in for macOS, so they never change
which apps open files. The audio engine tests play a short system sound,
muted, through the real engine, so they need an audio output device.

### Releasing

Every push to `main` is released. The Release workflow
(`.github/workflows/release.yml`) builds the disk image, tags the commit and
publishes a GitHub Release with the image, its `.sha256` file and generated
notes. There is nothing to tag or bump by hand.

The version is `<major>.<minor>.<patch>`. Major and minor come from
`MARKETING_VERSION` in `project.yml`; the workflow sets the patch number, and
the build number, to the number of commits on `main`, so every commit gets
its own, higher version. To start a new major or minor version, change
`MARKETING_VERSION` and push; its patch part is ignored. A local build keeps
the version written in `project.yml`.

To try a build without publishing, for `main` or
another branch, run the workflow by hand from the Actions tab; the image is
kept as a workflow artifact.

## How it is put together

| Path | What it holds |
| --- | --- |
| `Amberjack/Audio/AudioEngine.swift` | `AVAudioEngine` playback: player → EQ → mixer, seeking, end-of-track detection |
| `Amberjack/Audio/SpectrumAnalyzer.swift` | FFT of the playing audio into band levels (Accelerate) |
| `Amberjack/Model/Playlist.swift` | Play queue rules: next, previous, shuffle, repeat. No audio or UI |
| `Amberjack/Model/PlaylistLibrary.swift` | The named playlists and which one is active. No audio or UI |
| `Amberjack/Model/PlaylistFile.swift` | Reading and writing `.m3u` / `.m3u8` files |
| `Amberjack/Model/PlayerModel.swift` | App state, persistence, Now Playing and media keys |
| `Amberjack/Model/NowPlaying.swift` | What is reported to macOS as playing, which decides where the media keys go |
| `Amberjack/App/DefaultPlayer.swift` | Making Amberjack the default app for audio files |
| `Amberjack/UI/` | SwiftUI views |
| `Amberjack/UI/Visualizer.swift` | The spectrum styles and how each is drawn |
| `Amberjack/UI/Skin.swift` | The colour skins. Add one to `Skin.all` and it appears in the menu |
| `Scripts/make-icon.swift` | Draws the app icon |

State is stored in `~/Library/Application Support/Amberjack/state.json`.

## Limits

- No gapless playback: there is a very short gap between tracks.
- Only formats macOS can decode on its own are supported; no extra codecs are bundled. Files that fail to open are struck through in the playlist and skipped.
- Playlist files are M3U only (no `.pls` or `.xspf`), and exported playlists use absolute paths, so they do not travel to another computer.
- No album art and no tag editing.
- No automatic updates; a new version is installed by hand.
- The media keys only come to Amberjack while it is open.
- The app is not sandboxed, so that a saved playlist can reopen its files.

## License

MIT. See [LICENSE](LICENSE).
