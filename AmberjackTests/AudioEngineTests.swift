import AVFoundation
import Foundation
import Testing
@testable import Amberjack

/// Plays a short system sound, muted, through the real audio engine.
/// Needs an audio output device, so these are skipped where the sound is missing.
@MainActor
@Suite(.serialized, .enabled(if: FileManager.default.fileExists(atPath: testSound.path)))
struct AudioEngineTests {
    static let sound = testSound

    private func makeEngine() -> AudioEngine {
        let engine = AudioEngine()
        engine.volume = 0
        return engine
    }

    @Test func playsThroughAndReportsTheEndOnce() async throws {
        let engine = makeEngine()
        let info = try engine.load(Self.sound)
        #expect(info.duration > 0.5)
        try await confirmation(expectedCount: 1) { finished in
            engine.onFinish = { finished() }
            try engine.play()
            #expect(engine.isPlaying)
            try await Task.sleep(for: .seconds(0.5))
            #expect(engine.currentTime > 0.2 && engine.currentTime < info.duration)
            try await Task.sleep(for: .seconds(info.duration + 1))
        }
        #expect(!engine.isPlaying)
        #expect(engine.currentTime == 0)
    }

    @Test func seekMovesThePositionAndStillFinishes() async throws {
        let engine = makeEngine()
        let info = try engine.load(Self.sound)
        try await confirmation(expectedCount: 1) { finished in
            engine.onFinish = { finished() }
            try engine.play()
            engine.seek(to: info.duration - 0.5)
            try await Task.sleep(for: .seconds(0.2))
            #expect(engine.currentTime >= info.duration - 0.5)
            try await Task.sleep(for: .seconds(1.5))
        }
    }

    @Test func pauseHoldsThePositionAndResumeContinues() async throws {
        let engine = makeEngine()
        let info = try engine.load(Self.sound)
        try await confirmation(expectedCount: 1) { finished in
            engine.onFinish = { finished() }
            try engine.play()
            try await Task.sleep(for: .seconds(0.4))
            engine.pause()
            let held = engine.currentTime
            #expect(held > 0.1)
            try await Task.sleep(for: .seconds(0.4))
            #expect(engine.currentTime == held)
            try engine.play()
            try await Task.sleep(for: .seconds(0.2))
            #expect(engine.currentTime > held)
            try await Task.sleep(for: .seconds(info.duration + 0.5))
        }
    }

    @Test func stopAndSeekDoNotReportAnEnd() async throws {
        let engine = makeEngine()
        try engine.load(Self.sound)
        try await confirmation(expectedCount: 0) { finished in
            engine.onFinish = { finished() }
            try engine.play()
            try await Task.sleep(for: .seconds(0.2))
            engine.seek(to: 0.1)
            engine.pause()
            engine.seek(to: 0.3)
            #expect(abs(engine.currentTime - 0.3) < 0.01)
            try engine.play()
            try await Task.sleep(for: .seconds(0.1))
            engine.stop()
            try await Task.sleep(for: .seconds(2))
        }
        #expect(engine.currentTime == 0)
    }

    /// One engine, three loads with different sample rates and channel counts:
    /// the player has to be reconnected each time without tripping the engine.
    @Test func switchesBetweenFilesOfDifferentFormats() async throws {
        let mono = try Self.writeMonoFile()
        defer { try? FileManager.default.removeItem(at: mono) }
        let engine = makeEngine()

        try engine.load(Self.sound)
        try engine.play()
        try await Task.sleep(for: .seconds(0.3))

        let info = try engine.load(mono)
        #expect(info.channelCount == 1)
        #expect(info.sampleRate == 22_050)
        try await confirmation(expectedCount: 1) { finished in
            engine.onFinish = { finished() }
            try engine.play()
            try await Task.sleep(for: .seconds(0.3))
            #expect(engine.currentTime > 0.1)
            try await Task.sleep(for: .seconds(info.duration + 0.7))
        }

        engine.onFinish = nil
        try engine.load(Self.sound)
        try engine.play()
        try await Task.sleep(for: .seconds(0.3))
        #expect(engine.currentTime > 0.1)
        engine.stop()
    }

    private static func writeMonoFile() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("amberjack-\(UUID().uuidString).wav")
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: 22_050,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
        ]
        let file = try AVAudioFile(forWriting: url, settings: settings)
        let frames: AVAudioFrameCount = 22_050 * 6 / 10
        let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frames)!
        buffer.frameLength = frames
        let samples = buffer.floatChannelData![0]
        for frame in 0..<Int(frames) {
            samples[frame] = 0.2 * sinf(2 * .pi * 440 * Float(frame) / 22_050)
        }
        try file.write(from: buffer)
        return url
    }

    @Test func unreadableFileThrows() {
        let engine = makeEngine()
        #expect(throws: (any Error).self) {
            try engine.load(URL(fileURLWithPath: "/nonexistent/file.mp3"))
        }
    }
}

private let testSound = URL(fileURLWithPath: "/System/Library/Sounds/Submarine.aiff")
