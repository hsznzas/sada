import Foundation

/// A slider-able value with a fixed range. Every effect knob is described by one of these,
/// so the UI, the clamping and the tests all read the same numbers.
public struct ParamRange: Sendable, Equatable {
    public let min: Double
    public let max: Double

    public init(_ min: Double, _ max: Double) {
        self.min = min
        self.max = max
    }

    public func clamp(_ value: Double) -> Double {
        Swift.min(Swift.max(value, min), max)
    }
}

/// Voice cleanup that runs before the echo and reverb: gain, tone and leveling.
public struct VoiceSettings: Codable, Equatable, Sendable {
    public var enabled: Bool = true
    /// Input boost in dB before anything else.
    public var inputGain: Double = 0
    /// High-pass cutoff in Hz. Removes rumble, desk knocks and breath pops.
    public var lowCut: Double = 90
    /// Low shelf at 200 Hz, in dB. Body and warmth of the voice.
    public var warmth: Double = 1
    /// Bell cut around 350 Hz, in dB (positive number = more cut). Removes boxiness.
    public var mudCut: Double = 2
    /// Bell boost around 3.5 kHz, in dB. Makes letters and makharij clear.
    public var clarity: Double = 3
    /// High shelf at 10 kHz, in dB. Air and sparkle.
    public var air: Double = 2
    /// How much the leveler evens out loud and soft parts, 0 to 100.
    public var leveling: Double = 40
    /// Quiets background noise between phrases, 0 (off) to 100.
    public var noiseGate: Double = 0

    public init() {}

    public enum Range {
        public static let inputGain = ParamRange(-12, 24)
        public static let lowCut = ParamRange(40, 300)
        public static let warmth = ParamRange(-6, 6)
        public static let mudCut = ParamRange(0, 9)
        public static let clarity = ParamRange(-3, 9)
        public static let air = ParamRange(-3, 8)
        public static let leveling = ParamRange(0, 100)
        public static let noiseGate = ParamRange(0, 100)
    }

    public func clamped() -> VoiceSettings {
        var copy = self
        copy.inputGain = Range.inputGain.clamp(inputGain)
        copy.lowCut = Range.lowCut.clamp(lowCut)
        copy.warmth = Range.warmth.clamp(warmth)
        copy.mudCut = Range.mudCut.clamp(mudCut)
        copy.clarity = Range.clarity.clamp(clarity)
        copy.air = Range.air.clamp(air)
        copy.leveling = Range.leveling.clamp(leveling)
        copy.noiseGate = Range.noiseGate.clamp(noiseGate)
        return copy
    }
}

/// A repeating echo (one delay line with feedback).
public struct EchoSettings: Codable, Equatable, Sendable {
    public var enabled: Bool = true
    /// Time between repeats in milliseconds.
    public var time: Double = 250
    /// How many repeats you hear, 0 to 90 percent fed back.
    public var repeats: Double = 25
    /// Highest frequency in the repeats, Hz. Lower is darker and softer.
    public var tone: Double = 5000
    /// How loud the echo is against your dry voice, 0 to 100.
    public var mix: Double = 15

    public init() {}

    public enum Range {
        public static let time = ParamRange(20, 1500)
        public static let repeats = ParamRange(0, 90)
        public static let tone = ParamRange(800, 15000)
        public static let mix = ParamRange(0, 100)
    }

    public func clamped() -> EchoSettings {
        var copy = self
        copy.time = Range.time.clamp(time)
        copy.repeats = Range.repeats.clamp(repeats)
        copy.tone = Range.tone.clamp(tone)
        copy.mix = Range.mix.clamp(mix)
        return copy
    }
}

/// The hall sound. Built on Apple's Matrix Reverb, which has two parts:
/// early reflections (the "small" room) and the long tail (the "large" room).
public struct ReverbSettings: Codable, Equatable, Sendable {
    public var enabled: Bool = true
    /// How loud the reverb is against your dry voice, 0 to 100.
    public var mix: Double = 30
    /// Roughly how many seconds the tail rings out.
    public var decay: Double = 2.5
    /// Gap before the reverb starts, milliseconds.
    public var preDelay: Double = 15
    /// 0 = only early reflections, 100 = only the long tail.
    public var tailAmount: Double = 60
    /// Size of the early reflections, milliseconds.
    public var earlySize: Double = 15
    /// 0.25 = dark stone hall, 1 = bright hall.
    public var brightness: Double = 0.65
    /// Brightness of the early reflections.
    public var earlyBrightness: Double = 0.75
    /// How thick the tail is, 0 to 1. Low values sound grainy.
    public var density: Double = 0.75
    /// How thick the early reflections are, 0 to 1.
    public var earlyDensity: Double = 0.65
    /// Extra gap before the tail, milliseconds.
    public var tailDelay: Double = 10
    /// Spread of the tail's delay lines, 0 to 1. Higher sounds less metallic.
    public var spread: Double = 0.6
    /// Slow wobble that keeps long tails from sounding metallic, Hz.
    public var shimmerRate: Double = 1.0
    /// Depth of that wobble, 0 to 1.
    public var shimmerDepth: Double = 0.3

    public init() {}

    public enum Range {
        public static let mix = ParamRange(0, 100)
        public static let decay = ParamRange(0.3, 8)
        public static let preDelay = ParamRange(1, 30)
        public static let tailAmount = ParamRange(0, 100)
        public static let earlySize = ParamRange(1, 50)
        public static let brightness = ParamRange(0.25, 1)
        public static let earlyBrightness = ParamRange(0.25, 1)
        public static let density = ParamRange(0, 1)
        public static let earlyDensity = ParamRange(0, 1)
        public static let tailDelay = ParamRange(1, 100)
        public static let spread = ParamRange(0, 1)
        public static let shimmerRate = ParamRange(0.01, 2)
        public static let shimmerDepth = ParamRange(0, 1)
    }

    public func clamped() -> ReverbSettings {
        var copy = self
        copy.mix = Range.mix.clamp(mix)
        copy.decay = Range.decay.clamp(decay)
        copy.preDelay = Range.preDelay.clamp(preDelay)
        copy.tailAmount = Range.tailAmount.clamp(tailAmount)
        copy.earlySize = Range.earlySize.clamp(earlySize)
        copy.brightness = Range.brightness.clamp(brightness)
        copy.earlyBrightness = Range.earlyBrightness.clamp(earlyBrightness)
        copy.density = Range.density.clamp(density)
        copy.earlyDensity = Range.earlyDensity.clamp(earlyDensity)
        copy.tailDelay = Range.tailDelay.clamp(tailDelay)
        copy.spread = Range.spread.clamp(spread)
        copy.shimmerRate = Range.shimmerRate.clamp(shimmerRate)
        copy.shimmerDepth = Range.shimmerDepth.clamp(shimmerDepth)
        return copy
    }
}

/// Everything a preset stores. Monitor volume is deliberately not part of it,
/// so switching presets never makes the headphones suddenly louder.
public struct EffectSettings: Codable, Equatable, Sendable {
    public var voice = VoiceSettings()
    public var echo = EchoSettings()
    public var reverb = ReverbSettings()

    public init(voice: VoiceSettings = .init(), echo: EchoSettings = .init(), reverb: ReverbSettings = .init()) {
        self.voice = voice
        self.echo = echo
        self.reverb = reverb
    }

    public func clamped() -> EffectSettings {
        EffectSettings(voice: voice.clamped(), echo: echo.clamped(), reverb: reverb.clamped())
    }
}
