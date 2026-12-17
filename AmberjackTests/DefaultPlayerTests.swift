import Foundation
import Testing
import UniformTypeIdentifiers
@testable import Amberjack

/// Making Amberjack the default player. A stand-in takes the place of macOS,
/// so the apps that open files on this Mac are left alone.
@MainActor
@Suite struct DefaultPlayerTests {
    private struct Refused: LocalizedError {
        var errorDescription: String? { "Not allowed." }
    }

    /// Remembers what was asked and answers as told.
    @MainActor
    private final class FakeSystem {
        let app = URL(fileURLWithPath: "/Applications/Amberjack.app")
        let other = URL(fileURLWithPath: "/System/Applications/Music.app")
        /// Types for which the request throws.
        var refused: Set<UTType> = []
        /// Types for which the request is accepted but nothing changes, as
        /// when the user declines.
        var ignored: Set<UTType> = []
        private(set) var asked: [UTType] = []
        private var defaults: [UTType: URL] = [:]

        var workspace: DefaultPlayer.Workspace {
            DefaultPlayer.Workspace(
                setDefault: { app, type in
                    self.asked.append(type)
                    if self.refused.contains(type) { throw Refused() }
                    if !self.ignored.contains(type) { self.defaults[type] = app }
                },
                defaultApp: { self.defaults[$0] ?? self.other }
            )
        }
    }

    // MARK: Types

    @Test func theTypesAreConcreteOnesTheAppOpens() {
        let types = DefaultPlayer.types
        #expect(Set(types).count == types.count)
        for type in types {
            #expect(type.isDeclared && !type.isDynamic, "\(type.identifier)")
            #expect(type.conforms(to: .audio) || type == .m3uPlaylist, "\(type.identifier)")
        }
        // Each needs setting by itself; the general type would change nothing.
        #expect(!types.contains(.audio))
        for expected in [UTType.mp3, .wav, .aiff, .m3uPlaylist] {
            #expect(types.contains(expected), "\(expected.identifier)")
        }
        for name in ["m4a", "flac", "aac"] {
            #expect(UTType(filenameExtension: name).map(types.contains) == true, "\(name)")
        }
    }

    // MARK: Asking

    @Test func everyTypeIsAskedForAndCountedWhenItChanged() async {
        let system = FakeSystem()
        let outcome = await DefaultPlayer.makeDefault(app: system.app, types: [.mp3, .wav], workspace: system.workspace)
        #expect(system.asked == [.mp3, .wav])
        #expect(outcome == DefaultPlayer.Outcome(changed: [.mp3, .wav]))
    }

    @Test func aRefusedTypeIsReportedAndTheRestStillAsked() async {
        let system = FakeSystem()
        system.refused = [.mp3]
        let outcome = await DefaultPlayer.makeDefault(app: system.app, types: [.mp3, .wav], workspace: system.workspace)
        #expect(system.asked == [.mp3, .wav])
        #expect(outcome.changed == [.wav])
        #expect(outcome.failed == [.init(type: .mp3, reason: "Not allowed.")])
    }

    /// No error is not enough: the default has to be Amberjack afterwards.
    @Test func aTypeThatDidNotChangeIsNotCountedAsChanged() async {
        let system = FakeSystem()
        system.ignored = [.wav]
        let outcome = await DefaultPlayer.makeDefault(app: system.app, types: [.mp3, .wav], workspace: system.workspace)
        #expect(outcome.changed == [.mp3])
        #expect(outcome.failed == [.init(type: .wav, reason: "macOS did not make the change.")])
    }

    // MARK: Telling the user

    @Test func successNamesTheTypes() {
        let summary = DefaultPlayer.summary(of: .init(changed: [.mp3, .wav, .aiff]))
        #expect(summary.message == "Amberjack is now the default player.")
        #expect(summary.detail.hasPrefix("It opens MP3, WAV and AIFF files from Finder."))
    }

    @Test func partSuccessSaysWhichTypesFailedAndWhy() {
        let summary = DefaultPlayer.summary(of: .init(
            changed: [.wav], failed: [.init(type: .mp3, reason: "Not allowed.")]
        ))
        #expect(summary.message == "Amberjack is now the default player for some file types only.")
        #expect(summary.detail.hasPrefix("It opens WAV files from Finder."))
        #expect(summary.detail.hasSuffix("These were not changed:\nMP3: Not allowed."))
    }

    @Test func failureDoesNotClaimSuccess() {
        let failed = DefaultPlayer.summary(of: .init(failed: [
            .init(type: .mp3, reason: "Not allowed."), .init(type: .wav, reason: "Not allowed."),
        ]))
        #expect(failed.message == "Amberjack could not be made the default player.")
        #expect(failed.detail == "Nothing was changed.\n\nMP3: Not allowed.\nWAV: Not allowed.")

        let nothing = DefaultPlayer.summary(of: .init())
        #expect(nothing.message == "Amberjack could not be made the default player.")
    }
}
