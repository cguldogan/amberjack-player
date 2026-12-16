# Amberjack

A small, no-nonsense music player for macOS. Drop files in, press play.

Amberjack is for people who miss the compact desktop players of the late 1990s:
one little window, a playlist, an equalizer, and nothing to sign in to. It has
no library, no streaming and no accounts.

![Amberjack playing a track](docs/screenshot.png)

## Features

- Plays the audio formats macOS can decode natively, such as MP3, AAC/M4A, FLAC, WAV and AIFF
- Playlist with drag-and-drop of files and folders, reordering, shuffle and repeat (off / all / one)
- 10-band equalizer with preamp
- Spectrum display in five styles (click it, or View → Visualizer): Bars, Mirror, Dots, Wave and Line
- Scrolling title, elapsed or remaining time
- Media keys, Control Center and headphone buttons
- "Open With" from Finder, and dropping files on the Dock icon
- Six colour skins (View → Skin): Amber, Phosphor, Glacier, Orchid, Graphite and the light Paper
- Remembers the playlist, volume, equalizer, skin and visualizer between launches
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
| ⌘O | Add files or folders |
| Delete | Remove the selected tracks |

Double-click a track to play it. Click the time to switch between elapsed and
remaining. Click the spectrum to change how it is drawn.

## Installing

Download `Amberjack-<version>.dmg` from the
[Releases](https://github.com/cguldogan/amberjack-player/releases) page, open
it and drag Amberjack to Applications. It runs on Apple silicon and Intel Macs
with macOS 14 or later.

The app is not signed or notarized, so macOS blocks the first launch. Open it
once, dismiss the warning, then go to System Settings → Privacy & Security and
click **Open Anyway**. Alternatively, clear the quarantine flag yourself:

```sh
xattr -dr com.apple.quarantine /Applications/Amberjack.app
```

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
`dist/Amberjack-<version>.dmg`.

### Tests

```sh
xcodebuild -project Amberjack.xcodeproj -scheme Amberjack -derivedDataPath build test
```

The playlist tests are pure logic. The audio engine tests play a short system
sound, muted, through the real engine, so they need an audio output device.

## How it is put together

| Path | What it holds |
| --- | --- |
| `Amberjack/Audio/AudioEngine.swift` | `AVAudioEngine` playback: player → EQ → mixer, seeking, end-of-track detection |
| `Amberjack/Audio/SpectrumAnalyzer.swift` | FFT of the playing audio into band levels (Accelerate) |
| `Amberjack/Model/Playlist.swift` | Play queue rules: next, previous, shuffle, repeat. No audio or UI |
| `Amberjack/Model/PlayerModel.swift` | App state, persistence, Now Playing and media keys |
| `Amberjack/UI/` | SwiftUI views |
| `Amberjack/UI/Visualizer.swift` | The spectrum styles and how each is drawn |
| `Amberjack/UI/Skin.swift` | The colour skins. Add one to `Skin.all` and it appears in the menu |
| `Scripts/make-icon.swift` | Draws the app icon |

State is stored in `~/Library/Application Support/Amberjack/state.json`.

## Limits

- No gapless playback: there is a very short gap between tracks.
- Only formats macOS can decode on its own are supported; no extra codecs are bundled. Files that fail to open are struck through in the playlist and skipped.
- No playlist files (`.m3u`), no album art and no tag editing.
- The app is not sandboxed, so that a saved playlist can reopen its files.

## License

MIT. See [LICENSE](LICENSE).
