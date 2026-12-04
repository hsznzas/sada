import AVFoundation
import CoreAudio
import SadaCore
import SwiftUI

/// Owns the live audio: picks devices, runs the engine, applies knob changes, reports levels.
@MainActor
final class AudioController: ObservableObject {

    // MARK: Devices

    @Published private(set) var inputs: [AudioDevice] = []
    @Published private(set) var outputs: [AudioDevice] = []
    @Published var inputUID: String = "" { didSet { deviceChoiceChanged(oldValue != inputUID, key: Keys.input, value: inputUID) } }
    @Published var outputUID: String = "" { didSet { deviceChoiceChanged(oldValue != outputUID, key: Keys.output, value: outputUID) } }
    /// True while the app (not the user) is filling in a device, e.g. after an unplug.
    private var isAutoPicking = false
    @Published var bufferFrames: Int = 128 { didSet { if oldValue != bufferFrames { defaults.set(bufferFrames, forKey: Keys.buffer); restartIfRunning() } } }

    // MARK: State shown on screen

    @Published private(set) var isRunning = false
    @Published private(set) var isStarting = false
    @Published private(set) var problem: String?
    @Published private(set) var latencyMs: Double?
    @Published private(set) var micLevel: Double = -90
    @Published private(set) var outLevel: Double = -90
    @Published private(set) var micClipped = false

    // MARK: Sound

    @Published var settings: EffectSettings { didSet { settingsChanged() } }
    @Published var monitorVolume: Double { didSet { applyVolume(); defaults.set(monitorVolume, forKey: Keys.volume) } }
    @Published var isMuted = false { didSet { applyVolume() } }

    // MARK: Presets

    @Published private(set) var presets: [Preset] = BuiltInPresets.all
    @Published private(set) var selectedPresetID: UUID? { didSet { defaults.set(selectedPresetID?.uuidString, forKey: Keys.preset) } }

    var selectedPreset: Preset? { presets.first { $0.id == selectedPresetID } }
    var isEditedFromPreset: Bool { selectedPreset.map { $0.settings != settings } ?? true }

    var selectedOutput: AudioDevice? { outputs.first { $0.uid == outputUID } }

    // MARK: Private

    private enum Keys {
        static let input = "inputUID", output = "outputUID", buffer = "bufferFrames"
        static let volume = "monitorVolume", settings = "settings", preset = "presetID"
    }

    private let defaults = UserDefaults.standard
    private let store = PresetStore.standard()
    private var engine: AVAudioEngine?
    private var chain: EffectChain?
    private var aggregateID: AudioDeviceID?
    private var configObserver: NSObjectProtocol?
    private var deviceListener: AudioObjectPropertyListenerBlock?
    /// Bumped on every start and stop. Async work and level updates from an older run check it
    /// and quietly give up, so a stale run can never touch the current one.
    private var generation = 0
    /// A restart was asked for while a start was still in progress; run it when that start ends.
    private var restartPending = false

    init() {
        if let data = defaults.data(forKey: Keys.settings), let saved = try? JSONDecoder().decode(EffectSettings.self, from: data) {
            settings = saved.clamped()
        } else {
            settings = BuiltInPresets.largeMasjid.settings
        }
        let savedVolume = defaults.object(forKey: Keys.volume) as? Double
        monitorVolume = savedVolume ?? 0.35
        bufferFrames = (defaults.object(forKey: Keys.buffer) as? Int) ?? 128
        if let raw = defaults.string(forKey: Keys.preset), let id = UUID(uuidString: raw) {
            selectedPresetID = id
        } else if defaults.data(forKey: Keys.settings) == nil {
            selectedPresetID = BuiltInPresets.largeMasjid.id
        }
        loadUserPresets()
        refreshDevices(atLaunch: true)
        deviceListener = AudioDevices.watchDeviceList { [weak self] in
            Task { @MainActor in self?.devicesChanged() }
        }
    }

    // MARK: Start / stop

    func toggle() {
        if isRunning { stop() } else { Task { await start() } }
    }

    func start() async {
        guard !isStarting else {
            restartPending = true
            return
        }
        isStarting = true
        defer { finishStarting() }
        generation += 1
        let run = generation
        problem = nil
        // Always silence the old engine first, so no early exit below can leave a hot mic behind.
        teardown()
        // Use fresh device facts (a config change can arrive before the device-list callback).
        inputs = AudioDevices.inputs()
        outputs = AudioDevices.outputs()

        let allowed = await micAllowed()
        guard run == generation else { return }
        guard allowed else {
            isRunning = false
            problem = "Sada is not allowed to use the microphone. Open System Settings → Privacy & Security → Microphone and turn on Sada."
            return
        }
        guard let input = inputs.first(where: { $0.uid == inputUID }),
              let output = outputs.first(where: { $0.uid == outputUID }) else {
            isRunning = false
            problem = "Pick a microphone and an output first."
            return
        }

        do {
            let ioDevice: AudioDeviceID
            var micOffset = 0
            if input.id == output.id {
                ioDevice = input.id
            } else {
                micOffset = output.inputChannels
                let pair = try AggregateDevice.create(input: input, output: output)
                aggregateID = pair
                ioDevice = pair
                // A new device needs a moment before Core Audio will start it.
                try await Task.sleep(for: .milliseconds(300))
                // Stop was pressed or a device was unplugged meanwhile: that path already cleaned up.
                guard run == generation else { return }
            }
            AudioDevices.setBufferSize(UInt32(bufferFrames), on: ioDevice)
            try runEngine(on: ioDevice, micChannels: input.inputChannels, micOffset: micOffset, run: run)
            isRunning = true
        } catch {
            guard run == generation else { return }
            teardown()
            isRunning = false
            problem = error.localizedDescription
        }
    }

    private func finishStarting() {
        isStarting = false
        guard restartPending else { return }
        restartPending = false
        if isRunning { Task { await start() } }
    }

    func stop() {
        generation += 1
        restartPending = false
        teardown()
        isRunning = false
    }

    private func runEngine(on device: AudioDeviceID, micChannels: Int, micOffset: Int, run: Int) throws {
        let engine = AVAudioEngine()
        // On a Mac the input and output nodes share one hardware unit, so one device setting covers both.
        guard let unit = engine.outputNode.audioUnit else { throw StartError.noAudioUnit }
        var id = device
        let status = AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &id, UInt32(MemoryLayout<AudioDeviceID>.size))
        guard status == noErr else { throw StartError.deviceRefused(status) }

        // Check the formats before connecting: a bad pairing throws an exception inside
        // AVAudioEngine that Swift cannot catch, which would quit the app.
        let hardwareIn = engine.inputNode.inputFormat(forBus: 0)
        let hardwareOut = engine.outputNode.outputFormat(forBus: 0)
        guard hardwareIn.sampleRate > 0, hardwareIn.channelCount > 0,
              hardwareOut.sampleRate > 0, hardwareOut.channelCount > 0,
              hardwareIn.sampleRate == hardwareOut.sampleRate else {
            throw StartError.formatsDoNotMatch
        }

        // Take only the chosen mic's channels, never a headset's built-in mic.
        let format = engine.inputNode.outputFormat(forBus: 0)
        var map = AggregateDevice.micChannelMap(micChannels: micChannels, engineChannels: Int(format.channelCount), offset: micOffset)
        if !map.isEmpty, let inputUnit = engine.inputNode.audioUnit {
            let mapStatus = AudioUnitSetProperty(inputUnit, kAudioOutputUnitProperty_ChannelMap, kAudioUnitScope_Output, 1, &map, UInt32(map.count * MemoryLayout<Int32>.size))
            guard mapStatus == noErr else { throw StartError.deviceRefused(mapStatus) }
        }
        let chain = EffectChain()
        try chain.install(in: engine, source: engine.inputNode, sourceFormat: format, destination: engine.mainMixerNode)
        chain.apply(settings)
        installMeters(chain, run: run)

        self.engine = engine
        self.chain = chain
        applyVolume()

        // A new paired device often reports a config change while it settles, with the engine still
        // running. Only rebuild when the engine really stopped (device unplugged, format changed).
        configObserver = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self, weak engine] _ in
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(500))
                guard let self, let engine, self.engine === engine, !engine.isRunning else { return }
                self.restartIfRunning()
            }
        }

        engine.prepare()
        try engine.start()

        // A floor, worked out from settings (buffers + what the devices report), not a measurement.
        let rate = format.sampleRate
        let buffer = Double(AudioDevices.bufferSize(of: device) ?? UInt32(bufferFrames))
        let hardware = Double(AudioDevices.hardwareLatencyFrames(of: device, input: true) + AudioDevices.hardwareLatencyFrames(of: device, input: false))
        let reported = engine.inputNode.presentationLatency + engine.outputNode.presentationLatency
        latencyMs = max(reported, hardware / rate) * 1000 + 2 * buffer / rate * 1000
    }

    private func teardown() {
        if let configObserver { NotificationCenter.default.removeObserver(configObserver) }
        configObserver = nil
        if let engine {
            chain?.micLevelNode.removeTap(onBus: 0)
            chain?.outputNode.removeTap(onBus: 0)
            engine.stop()
            engine.reset()
        }
        engine = nil
        chain = nil
        if let aggregateID { AggregateDevice.destroy(aggregateID) }
        aggregateID = nil
        latencyMs = nil
        micLevel = -90
        outLevel = -90
    }

    /// Rebuilds the audio with the current choices. If a start is in progress it runs right after.
    private func restartIfRunning() {
        if isStarting {
            restartPending = true
            return
        }
        guard isRunning else { return }
        Task { await start() }
    }

    private func micAllowed() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .audio)
        default: return false
        }
    }

    enum StartError: LocalizedError {
        case noAudioUnit
        case deviceRefused(OSStatus)
        case formatsDoNotMatch

        var errorDescription: String? {
            switch self {
            case .noAudioUnit: return "The Mac's audio system did not respond. Try again."
            case .deviceRefused(let code): return "That device would not start (code \(code)). Pick another one."
            case .formatsDoNotMatch: return "This mic and output could not be joined. Try another pair, or set both to 48 kHz in Audio MIDI Setup."
            }
        }
    }

    // MARK: Levels

    private func installMeters(_ chain: EffectChain, run: Int) {
        chain.micLevelNode.installTap(onBus: 0, bufferSize: 1024, format: nil) { [weak self] buffer, _ in
            let peak = Self.peakDB(buffer)
            DispatchQueue.main.async { self?.updateMic(peak, run: run) }
        }
        chain.outputNode.installTap(onBus: 0, bufferSize: 1024, format: nil) { [weak self] buffer, _ in
            let peak = Self.peakDB(buffer)
            DispatchQueue.main.async { self?.updateOut(peak, run: run) }
        }
    }

    nonisolated private static func peakDB(_ buffer: AVAudioPCMBuffer) -> Double {
        guard let data = buffer.floatChannelData else { return -90 }
        var peak: Float = 0
        for channel in 0..<Int(buffer.format.channelCount) {
            for i in 0..<Int(buffer.frameLength) { peak = max(peak, abs(data[channel][i])) }
        }
        return peak > 0 ? max(-90, 20 * log10(Double(peak))) : -90
    }

    private func updateMic(_ db: Double, run: Int) {
        guard isRunning, run == generation else { return }
        micLevel = max(db, micLevel - 3)
        if db > -1 { micClipped = true }
    }

    private func updateOut(_ db: Double, run: Int) {
        guard isRunning, run == generation else { return }
        outLevel = max(db, outLevel - 3)
    }

    func clearClip() { micClipped = false }

    // MARK: Knobs

    private func settingsChanged() {
        chain?.apply(settings)
        if let data = try? JSONEncoder().encode(settings) { defaults.set(data, forKey: Keys.settings) }
    }

    private func applyVolume() {
        engine?.mainMixerNode.outputVolume = isMuted ? 0 : Float(monitorVolume)
    }

    // MARK: Presets

    func choose(_ preset: Preset) {
        selectedPresetID = preset.id
        settings = preset.settings
    }

    func saveCurrent(as name: String) {
        let next = PresetStore.upserting(Preset(name: name, settings: settings), into: presets)
        do {
            try store.save(next)
            presets = next
            selectedPresetID = next.first { !$0.isBuiltIn && $0.name == name.trimmingCharacters(in: .whitespacesAndNewlines) }?.id
        } catch {
            problem = "Could not save the preset: \(error.localizedDescription)"
        }
    }

    func delete(_ preset: Preset) {
        guard !preset.isBuiltIn else { return }
        let next = PresetStore.removing(id: preset.id, from: presets)
        do {
            try store.save(next)
            presets = next
            if selectedPresetID == preset.id { selectedPresetID = nil }
        } catch {
            problem = "Could not delete the preset: \(error.localizedDescription)"
        }
    }

    private func loadUserPresets() {
        do {
            presets = BuiltInPresets.all + (try store.load())
        } catch {
            problem = "Your saved presets file could not be read. It was left untouched at \(store.fileURL.path)."
        }
    }

    // MARK: Device list

    /// Reloads the device lists. Prefers the devices the user last chose (so replugging brings
    /// them back). Only at launch does it fall back to the Mac's defaults; after an unplug the
    /// slot is left empty so Start needs an explicit choice and a mic never lands on the speakers.
    /// Never changes the choice while audio is live. Automatic picks are not saved.
    private func refreshDevices(atLaunch: Bool = false) {
        inputs = AudioDevices.inputs()
        outputs = AudioDevices.outputs()
        guard !isRunning, !isStarting else { return }
        isAutoPicking = true
        defer { isAutoPicking = false }
        inputUID = Self.pick(saved: defaults.string(forKey: Keys.input), current: inputUID, from: inputs,
                             fallback: atLaunch ? AudioDevices.defaultInput() : nil)
        outputUID = Self.pick(saved: defaults.string(forKey: Keys.output), current: outputUID, from: outputs,
                              fallback: atLaunch ? AudioDevices.defaultOutput() : nil)
    }

    private static func pick(saved: String?, current: String, from list: [AudioDevice], fallback: AudioDevice?) -> String {
        if let saved, list.contains(where: { $0.uid == saved }) { return saved }
        if list.contains(where: { $0.uid == current }) { return current }
        if let fallback, list.contains(where: { $0.uid == fallback.uid }) { return fallback.uid }
        return ""
    }

    private func devicesChanged() {
        let inputGone = !AudioDevices.inputs().contains { $0.uid == inputUID }
        let outputGone = !AudioDevices.outputs().contains { $0.uid == outputUID }
        // Stop before switching to anything else, so a hot mic never jumps to the speakers.
        if isRunning && (inputGone || outputGone) {
            stop()
            problem = "A device was unplugged, so Sada stopped. Check your mic and headphones, then press Start."
        }
        refreshDevices()
    }

    private func deviceChoiceChanged(_ changed: Bool, key: String, value: String) {
        guard changed, !isAutoPicking else { return }
        defaults.set(value, forKey: key)
        restartIfRunning()
    }
}
