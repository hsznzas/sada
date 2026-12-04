import AVFoundation
@testable import SadaCore

/// Runs a signal through the real effect chain offline and returns the left channel.
enum OfflineRender {
    static let rate = 48_000.0

    static func run(_ settings: EffectSettings, input: [Float], seconds: Double) throws -> [Float] {
        let engine = AVAudioEngine()
        let stereo = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!
        let mono = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!
        try engine.enableManualRenderingMode(.offline, format: stereo, maximumFrameCount: 4096)
        let player = AVAudioPlayerNode()
        engine.attach(player)
        let chain = EffectChain()
        try chain.install(in: engine, source: player, sourceFormat: mono, destination: engine.mainMixerNode)
        chain.apply(settings)

        let buffer = AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: AVAudioFrameCount(input.count))!
        buffer.frameLength = AVAudioFrameCount(input.count)
        for (i, sample) in input.enumerated() { buffer.floatChannelData![0][i] = sample }

        try engine.start()
        player.scheduleBuffer(buffer)
        player.play()

        let out = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: 4096)!
        var result: [Float] = []
        let total = Int(seconds * rate)
        while result.count < total {
            let status = try engine.renderOffline(4096, to: out)
            guard status == .success else { break }
            result.append(contentsOf: UnsafeBufferPointer(start: out.floatChannelData![0], count: Int(out.frameLength)))
        }
        engine.stop()
        return result
    }

    /// A short burst of noise, like a consonant, at the given peak level.
    static func burst(seconds: Double = 0.2, level: Float = 0.25) -> [Float] {
        var generator = SystemRandomNumberGenerator()
        return (0..<Int(seconds * rate)).map { _ in Float.random(in: -level...level, using: &generator) }
    }

    static func sine(seconds: Double, frequency: Double = 440, level: Float) -> [Float] {
        (0..<Int(seconds * rate)).map { level * Float(sin(2 * .pi * frequency * Double($0) / rate)) }
    }

    /// RMS level in dBFS of a slice, by time in seconds.
    static func rmsDB(_ samples: [Float], from start: Double, to end: Double) -> Double {
        let a = max(0, Int(start * rate)), b = min(samples.count, Int(end * rate))
        guard b > a else { return -200 }
        let sum = samples[a..<b].reduce(0.0) { $0 + Double($1 * $1) }
        return 10 * log10(max(sum / Double(b - a), 1e-20))
    }
}
