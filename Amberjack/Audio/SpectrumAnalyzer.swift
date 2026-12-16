import Accelerate
import AVFoundation

/// Turns PCM buffers into a small set of log-spaced band levels in 0...1.
/// Used from the audio tap thread only.
final class SpectrumAnalyzer: @unchecked Sendable {
    static let bandCount = 24

    private let size = 1024
    private let log2Size: vDSP_Length = 10
    private let setup: FFTSetup
    private let window: [Float]
    private var samples: [Float]
    private var real: [Float]
    private var imaginary: [Float]
    private var magnitudes: [Float]

    init() {
        setup = vDSP_create_fftsetup(log2Size, FFTRadix(kFFTRadix2))!
        window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: size, isHalfWindow: false)
        samples = [Float](repeating: 0, count: size)
        real = [Float](repeating: 0, count: size / 2)
        imaginary = [Float](repeating: 0, count: size / 2)
        magnitudes = [Float](repeating: 0, count: size / 2)
    }

    deinit {
        vDSP_destroy_fftsetup(setup)
    }

    func process(_ buffer: AVAudioPCMBuffer) -> [Float]? {
        let frames = Int(buffer.frameLength)
        guard let channels = buffer.floatChannelData, frames >= size else { return nil }
        let channelCount = Int(buffer.format.channelCount)
        let offset = frames - size

        // Mono mix of the most recent `size` frames.
        samples.withUnsafeMutableBufferPointer { out in
            vDSP_mmov(channels[0] + offset, out.baseAddress!, vDSP_Length(size), 1, vDSP_Length(size), vDSP_Length(size))
            if channelCount > 1 {
                vDSP_vadd(out.baseAddress!, 1, channels[1] + offset, 1, out.baseAddress!, 1, vDSP_Length(size))
                var half: Float = 0.5
                vDSP_vsmul(out.baseAddress!, 1, &half, out.baseAddress!, 1, vDSP_Length(size))
            }
        }
        vDSP.multiply(samples, window, result: &samples)

        real.withUnsafeMutableBufferPointer { realPtr in
            imaginary.withUnsafeMutableBufferPointer { imagPtr in
                var split = DSPSplitComplex(realp: realPtr.baseAddress!, imagp: imagPtr.baseAddress!)
                samples.withUnsafeBytes { raw in
                    vDSP_ctoz(raw.bindMemory(to: DSPComplex.self).baseAddress!, 2, &split, 1, vDSP_Length(size / 2))
                }
                vDSP_fft_zrip(setup, &split, 1, log2Size, FFTDirection(FFT_FORWARD))
                vDSP_zvmags(&split, 1, &magnitudes, 1, vDSP_Length(size / 2))
            }
        }

        let sampleRate = buffer.format.sampleRate
        let binWidth = sampleRate / Double(size)
        let lowest = 45.0
        let highest = min(16_000.0, sampleRate / 2)
        let ratio = pow(highest / lowest, 1.0 / Double(Self.bandCount))
        // A full-scale sine peaks at size/2 after the Hann window and vDSP's 2x scaling.
        let reference = Float(size / 2) * Float(size / 2)

        var levels = [Float](repeating: 0, count: Self.bandCount)
        var previousBin = 0
        for band in 0..<Self.bandCount {
            let low = lowest * pow(ratio, Double(band))
            let firstBin = max(previousBin + 1, Int(low / binWidth))
            let lastBin = max(firstBin, Int(low * ratio / binWidth))
            previousBin = lastBin
            guard firstBin < magnitudes.count else { break }
            let peak = magnitudes[firstBin...min(lastBin, magnitudes.count - 1)].max() ?? 0
            let decibels = 10 * log10(max(peak / reference, 1e-10))
            // Gentle treble tilt so the high bands are not always empty.
            let tilted = decibels + Float(band) * 0.6
            levels[band] = min(max((tilted + 72) / 60, 0), 1)
        }
        return levels
    }
}
