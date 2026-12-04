import AudioToolbox
import AVFoundation

/// Turns friendly settings into the raw values Apple's audio units expect.
/// Kept as plain functions so tests can check the numbers without any audio running.
public enum AudioParams {

    // MARK: Voice: 5-band EQ

    public struct EQBand: Equatable {
        public let type: AVAudioUnitEQFilterType
        public let frequency: Float
        public let gain: Float
        public let bandwidth: Float
    }

    public static let warmthFrequency: Float = 200
    public static let mudFrequency: Float = 350
    public static let clarityFrequency: Float = 3500
    public static let airFrequency: Float = 10_000

    public static func eqBands(_ voice: VoiceSettings) -> [EQBand] {
        let v = voice.clamped()
        return [
            EQBand(type: .highPass, frequency: Float(v.lowCut), gain: 0, bandwidth: 0.5),
            EQBand(type: .lowShelf, frequency: warmthFrequency, gain: Float(v.warmth), bandwidth: 1),
            EQBand(type: .parametric, frequency: mudFrequency, gain: Float(-v.mudCut), bandwidth: 1.0),
            EQBand(type: .parametric, frequency: clarityFrequency, gain: Float(v.clarity), bandwidth: 1.2),
            EQBand(type: .highShelf, frequency: airFrequency, gain: Float(v.air), bandwidth: 1),
        ]
    }

    // MARK: Voice: leveler and noise gate (AUDynamicsProcessor)

    public enum Dynamics {
        public static let threshold: AudioUnitParameterID = 0
        public static let headroom: AudioUnitParameterID = 1
        public static let expansionRatio: AudioUnitParameterID = 2
        public static let expansionThreshold: AudioUnitParameterID = 3
        public static let attack: AudioUnitParameterID = 4
        public static let release: AudioUnitParameterID = 5
        public static let gain: AudioUnitParameterID = 6
    }

    public static func dynamics(_ voice: VoiceSettings) -> [AudioUnitParameterID: Float] {
        let v = voice.clamped()
        let level = v.leveling / 100
        let gate = v.noiseGate / 100
        return [
            Dynamics.threshold: Float(-40 * level),
            Dynamics.headroom: Float(30 - 27 * level),
            Dynamics.gain: Float(10 * level),
            Dynamics.attack: 0.005,
            Dynamics.release: 0.15,
            Dynamics.expansionRatio: Float(1 + 9 * gate),
            Dynamics.expansionThreshold: Float(-75 + 35 * gate),
        ]
    }

    // MARK: Echo (AVAudioUnitDelay)

    public struct EchoValues: Equatable {
        public let delayTime: TimeInterval
        public let feedback: Float
        public let lowPassCutoff: Float
        public let wetDryMix: Float
    }

    public static func echo(_ echo: EchoSettings) -> EchoValues {
        let e = echo.clamped()
        return EchoValues(
            delayTime: e.time / 1000,
            feedback: Float(e.repeats),
            lowPassCutoff: Float(e.tone),
            wetDryMix: Float(e.mix)
        )
    }

    // MARK: Reverb (AUMatrixReverb)
    // Addresses and ranges read from the live unit (not the SDK header, which is out of date).

    public enum Matrix {
        public static let dryWet: AudioUnitParameterID = 0
        public static let smallLargeMix: AudioUnitParameterID = 1
        public static let smallSize: AudioUnitParameterID = 2
        public static let largeSize: AudioUnitParameterID = 3
        public static let preDelay: AudioUnitParameterID = 4
        public static let largeDelay: AudioUnitParameterID = 5
        public static let smallDensity: AudioUnitParameterID = 6
        public static let largeDensity: AudioUnitParameterID = 7
        public static let largeDelayRange: AudioUnitParameterID = 8
        public static let smallBrightness: AudioUnitParameterID = 9
        public static let largeBrightness: AudioUnitParameterID = 10
        public static let smallDelayRange: AudioUnitParameterID = 11
        public static let modulationRate: AudioUnitParameterID = 12
        public static let modulationDepth: AudioUnitParameterID = 13
    }

    /// Measured: the tail rings for about 55 seconds per second of "Large Size".
    /// (0.02 → 1.1 s, 0.06 → 3.3 s, 0.10 → 5.4 s, 0.15 → 8.2 s)
    public static let secondsOfDecayPerLargeSize = 55.0

    public static func largeSize(forDecay decay: Double) -> Float {
        Float(min(max(decay / secondsOfDecayPerLargeSize, 0.005), 0.15))
    }

    public static func reverb(_ reverb: ReverbSettings) -> [AudioUnitParameterID: Float] {
        let r = reverb.clamped()
        return [
            Matrix.dryWet: Float(r.mix),
            Matrix.smallLargeMix: Float(r.tailAmount),
            Matrix.smallSize: Float(r.earlySize / 1000),
            Matrix.largeSize: largeSize(forDecay: r.decay),
            Matrix.preDelay: Float(r.preDelay / 1000),
            Matrix.largeDelay: Float(r.tailDelay / 1000),
            Matrix.smallDensity: Float(r.earlyDensity),
            Matrix.largeDensity: Float(r.density),
            Matrix.largeDelayRange: Float(r.spread),
            Matrix.smallBrightness: Float(r.earlyBrightness),
            Matrix.largeBrightness: Float(r.brightness),
            Matrix.smallDelayRange: 0.5,
            Matrix.modulationRate: Float(r.shimmerRate),
            Matrix.modulationDepth: Float(r.shimmerDepth),
        ]
    }

    // MARK: Safety limiter (AUPeakLimiter), fixed settings

    public static let limiter: [AudioUnitParameterID: Float] = [
        0: 0.002, // attack
        1: 0.02,  // release
        2: 0,     // pre-gain
    ]
}
