import AudioToolbox
import AVFoundation

/// The signal path, in order:
/// source → mono fold → stereo → EQ → leveler/gate → echo → reverb → safety limiter → destination.
///
/// The same chain runs live (source = microphone) and offline in tests (source = a player node),
/// so what the tests measure is what Hassan hears.
public final class EffectChain {
    public let monoFold = AVAudioMixerNode()
    public let toStereo = AVAudioMixerNode()
    public let eq = AVAudioUnitEQ(numberOfBands: 5)
    public let dynamics = AVAudioUnitEffect(audioComponentDescription: EffectChain.apple(kAudioUnitSubType_DynamicsProcessor))
    public let echo = AVAudioUnitDelay()
    public let reverb = AVAudioUnitEffect(audioComponentDescription: EffectChain.apple(kAudioUnitSubType_MatrixReverb))
    public let limiter = AVAudioUnitEffect(audioComponentDescription: EffectChain.apple(kAudioUnitSubType_PeakLimiter))

    /// The node whose output is the mic after gain and tone (for the input meter).
    public var micLevelNode: AVAudioNode { eq }
    /// The final processed signal (for the output meter and recording).
    public var outputNode: AVAudioNode { limiter }

    public init() {}

    public static func apple(_ subType: OSType) -> AudioComponentDescription {
        AudioComponentDescription(
            componentType: kAudioUnitType_Effect,
            componentSubType: subType,
            componentManufacturer: kAudioUnitManufacturer_Apple,
            componentFlags: 0,
            componentFlagsMask: 0
        )
    }

    private var allNodes: [AVAudioNode] { [monoFold, toStereo, eq, dynamics, echo, reverb, limiter] }

    /// Attaches every node and wires them from `source` to `destination`.
    public func install(in engine: AVAudioEngine, source: AVAudioNode, sourceFormat: AVAudioFormat, destination: AVAudioNode) throws {
        let rate = sourceFormat.sampleRate
        guard rate > 0, sourceFormat.channelCount > 0,
              let mono = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1),
              let stereo = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)
        else {
            throw ChainError.noInputSignal
        }
        allNodes.forEach(engine.attach)
        engine.connect(source, to: monoFold, format: sourceFormat)
        engine.connect(monoFold, to: toStereo, format: mono)
        engine.connect(toStereo, to: eq, format: stereo)
        engine.connect(eq, to: dynamics, format: stereo)
        engine.connect(dynamics, to: echo, format: stereo)
        engine.connect(echo, to: reverb, format: stereo)
        engine.connect(reverb, to: limiter, format: stereo)
        engine.connect(limiter, to: destination, format: stereo)
        setAll(limiter, AudioParams.limiter)
    }

    /// Pushes settings into the running units. Cheap, safe to call on every slider move.
    public func apply(_ settings: EffectSettings) {
        let s = settings.clamped()
        applyVoice(s.voice)
        applyEcho(s.echo)
        applyReverb(s.reverb)
    }

    private func applyVoice(_ voice: VoiceSettings) {
        eq.globalGain = Float(voice.inputGain)
        for (band, values) in zip(eq.bands, AudioParams.eqBands(voice)) {
            band.filterType = values.type
            band.frequency = values.frequency
            band.gain = values.gain
            band.bandwidth = values.bandwidth
            band.bypass = !voice.enabled
        }
        setAll(dynamics, AudioParams.dynamics(voice))
        dynamics.bypass = !voice.enabled
    }

    private func applyEcho(_ settings: EchoSettings) {
        let values = AudioParams.echo(settings)
        echo.delayTime = values.delayTime
        echo.feedback = values.feedback
        echo.lowPassCutoff = values.lowPassCutoff
        echo.wetDryMix = values.wetDryMix
        echo.bypass = !settings.enabled
    }

    private func applyReverb(_ settings: ReverbSettings) {
        setAll(reverb, AudioParams.reverb(settings))
        reverb.bypass = !settings.enabled
    }

    private func setAll(_ unit: AVAudioUnit, _ values: [AudioUnitParameterID: Float]) {
        for (id, value) in values {
            AudioUnitSetParameter(unit.audioUnit, id, kAudioUnitScope_Global, 0, value, 0)
        }
    }

    public enum ChainError: LocalizedError {
        case noInputSignal

        public var errorDescription: String? {
            "The microphone is not sending any audio. Pick another input."
        }
    }
}
