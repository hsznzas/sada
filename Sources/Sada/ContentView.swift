import SadaCore
import SwiftUI

struct ContentView: View {
    @EnvironmentObject var audio: AudioController

    var body: some View {
        NavigationSplitView {
            PresetList()
                .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 280)
        } detail: {
            VStack(spacing: 0) {
                UpdateBanner()
                DeviceBar()
                Divider()
                ScrollView {
                    VStack(spacing: 14) {
                        VoiceCard()
                        EchoCard()
                        ReverbCard()
                    }
                    .padding(16)
                }
                Divider()
                MonitorBar()
            }
        }
    }
}

// MARK: - Presets

struct PresetList: View {
    @EnvironmentObject var audio: AudioController
    @State private var askingName = false
    @State private var newName = ""

    var body: some View {
        List(selection: Binding(get: { audio.selectedPresetID }, set: { id in
            if let preset = audio.presets.first(where: { $0.id == id }) { audio.choose(preset) }
        })) {
            Section("Presets") {
                ForEach(audio.presets.filter(\.isBuiltIn)) { row($0) }
            }
            let mine = audio.presets.filter { !$0.isBuiltIn }
            if !mine.isEmpty {
                Section("My presets") {
                    ForEach(mine) { preset in
                        row(preset).contextMenu {
                            Button("Delete “\(preset.name)”", role: .destructive) { audio.delete(preset) }
                        }
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            VStack(alignment: .leading, spacing: 6) {
                if audio.isEditedFromPreset {
                    Text(audio.selectedPreset == nil ? "Custom sound" : "Changed from “\(audio.selectedPreset!.name)”")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Button {
                    newName = audio.selectedPreset.map { $0.isBuiltIn ? "" : $0.name } ?? ""
                    askingName = true
                } label: {
                    Label("Save as preset…", systemImage: "square.and.arrow.down")
                        .frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                Text("Sada \(UpdateEngine.currentVersion)")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity)
            }
            .padding(12)
        }
        .alert("Save preset", isPresented: $askingName) {
            TextField("Name", text: $newName)
            Button("Save") { audio.saveCurrent(as: newName) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Saving with the name of one of your presets replaces it.")
        }
    }

    private func row(_ preset: Preset) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(preset.name)
            if !preset.arabicName.isEmpty {
                Text(preset.arabicName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
        .tag(preset.id)
    }
}

// MARK: - Devices, start button, meters

struct DeviceBar: View {
    @EnvironmentObject var audio: AudioController

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .bottom, spacing: 12) {
                picker("Microphone", selection: $audio.inputUID, devices: audio.inputs)
                picker("Listen on", selection: $audio.outputUID, devices: audio.outputs)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Delay").font(.caption).foregroundStyle(.secondary)
                    Picker("Delay", selection: $audio.bufferFrames) {
                        Text("Lowest").tag(64)
                        Text("Low").tag(128)
                        Text("Safe").tag(256)
                        Text("Very safe").tag(512)
                    }
                    .labelsHidden()
                    .frame(width: 110)
                    .help("Lower means less delay in your ears. If you hear clicks or crackles, pick a safer setting.")
                }
                Spacer()
                Button(action: audio.toggle) {
                    Label(audio.isRunning ? "Stop" : "Start", systemImage: audio.isRunning ? "stop.fill" : "mic.fill")
                        .frame(minWidth: 90)
                }
                .controlSize(.large)
                .buttonStyle(.borderedProminent)
                .tint(audio.isRunning ? .red : .accentColor)
                .disabled(audio.isStarting)
            }

            HStack(alignment: .center, spacing: 18) {
                VStack(spacing: 6) {
                    LevelMeter(label: "Mic", db: audio.micLevel, clipped: audio.micClipped)
                        .onTapGesture { audio.clearClip() }
                    LevelMeter(label: "Out", db: audio.outLevel)
                }
                KnobRow(title: "Mic boost", value: $audio.settings.voice.inputGain, range: VoiceSettings.Range.inputGain, step: 0.5, format: Fmt.dB, hint: "Raise until the Mic meter is mostly green.")
                    .frame(width: 220)
                Group {
                    if let ms = audio.latencyMs {
                        Text("At least \(Int(ms.rounded())) ms delay")
                            .help("Worked out from your settings and what the devices report. The real delay can be a little more.")
                    } else {
                        Text(audio.isRunning ? "" : "Stopped")
                    }
                }
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 140, alignment: .trailing)
            }

            ForEach(warnings, id: \.self) { warning in
                Label(warning, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(.orange)
            }
            if let problem = audio.problem {
                Label(problem, systemImage: "xmark.octagon.fill")
                    .font(.callout)
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
            }
        }
        .padding(16)
    }

    private var warnings: [String] {
        guard let output = audio.selectedOutput else { return [] }
        var list: [String] = []
        if output.isBluetooth {
            list.append("Bluetooth headphones add a long delay, so you will hear yourself late. Wired headphones work best.")
        }
        if output.isLikelySpeaker {
            list.append("Speakers can howl with a live mic. Headphones are best. If you use speakers, keep the volume low and the mic pointed away.")
        }
        return list
    }

    private func picker(_ title: String, selection: Binding<String>, devices: [AudioDevice]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Picker(title, selection: selection) {
                if selection.wrappedValue.isEmpty { Text("Choose…").tag("") }
                ForEach(devices) { Text($0.name).tag($0.uid) }
            }
            .labelsHidden()
            .frame(minWidth: 170, maxWidth: 240)
        }
    }
}

// MARK: - Effect cards

struct VoiceCard: View {
    @EnvironmentObject var audio: AudioController

    var body: some View {
        let v = $audio.settings.voice
        EffectCard(title: "Voice", subtitle: "Clear and steady", systemImage: "waveform", isOn: v.enabled) {
            Grid(horizontalSpacing: 24, verticalSpacing: 12) {
                GridRow {
                    KnobRow(title: "Leveling", value: v.leveling, range: VoiceSettings.Range.leveling, step: 1, format: Fmt.percent, hint: "Evens out loud and soft parts.")
                    KnobRow(title: "Noise gate", value: v.noiseGate, range: VoiceSettings.Range.noiseGate, step: 1, format: Fmt.gate, hint: "Quiets the room between phrases.")
                }
                GridRow {
                    KnobRow(title: "Clarity", value: v.clarity, range: VoiceSettings.Range.clarity, step: 0.5, format: Fmt.dB, hint: "Makes letters crisp (around 3.5 kHz).")
                    KnobRow(title: "Warmth", value: v.warmth, range: VoiceSettings.Range.warmth, step: 0.5, format: Fmt.dB, hint: "Fullness of the voice (around 200 Hz).")
                }
                GridRow {
                    KnobRow(title: "Air", value: v.air, range: VoiceSettings.Range.air, step: 0.5, format: Fmt.dB, hint: "Sparkle on top (10 kHz and up).")
                    KnobRow(title: "Remove boxiness", value: v.mudCut, range: VoiceSettings.Range.mudCut, step: 0.5, format: Fmt.cut, hint: "Cuts the hollow sound around 350 Hz.")
                }
                GridRow {
                    KnobRow(title: "Low cut", value: v.lowCut, range: VoiceSettings.Range.lowCut, step: 5, format: Fmt.hz, hint: "Removes rumble, fan hum and mic bumps.")
                    Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                }
            }
        }
    }
}

struct EchoCard: View {
    @EnvironmentObject var audio: AudioController

    var body: some View {
        let e = $audio.settings.echo
        EffectCard(title: "Echo", subtitle: "صدى", systemImage: "dot.radiowaves.right", isOn: e.enabled) {
            Grid(horizontalSpacing: 24, verticalSpacing: 12) {
                GridRow {
                    KnobRow(title: "Echo level", value: e.mix, range: EchoSettings.Range.mix, step: 1, format: Fmt.percent, hint: "How loud the echo is.")
                    KnobRow(title: "Time", value: e.time, range: EchoSettings.Range.time, step: 5, format: Fmt.ms, hint: "Gap between repeats.")
                }
                GridRow {
                    KnobRow(title: "Repeats", value: e.repeats, range: EchoSettings.Range.repeats, step: 1, format: Fmt.percent, hint: "More = the echo keeps going longer.")
                    KnobRow(title: "Tone", value: e.tone, range: EchoSettings.Range.tone, step: 100, format: Fmt.hz, hint: "Lower makes the repeats softer and darker.")
                }
            }
        }
    }
}

struct ReverbCard: View {
    @EnvironmentObject var audio: AudioController
    @State private var showMore = false

    var body: some View {
        let r = $audio.settings.reverb
        EffectCard(title: "Reverb", subtitle: "Hall sound · صدى المكان", systemImage: "building.columns", isOn: r.enabled) {
            VStack(alignment: .leading, spacing: 12) {
                Grid(horizontalSpacing: 24, verticalSpacing: 12) {
                    GridRow {
                        KnobRow(title: "Reverb level", value: r.mix, range: ReverbSettings.Range.mix, step: 1, format: Fmt.percent, hint: "How much hall you hear.")
                        KnobRow(title: "Hall size (decay)", value: r.decay, range: ReverbSettings.Range.decay, step: 0.1, format: Fmt.seconds, hint: "Roughly how long the sound rings.")
                    }
                    GridRow {
                        KnobRow(title: "Brightness", value: r.brightness, range: ReverbSettings.Range.brightness, step: 0.01, format: Fmt.unit, hint: "Low = soft stone hall. High = bright hall.")
                        KnobRow(title: "Pre-delay", value: r.preDelay, range: ReverbSettings.Range.preDelay, step: 1, format: Fmt.ms, hint: "Gap before the hall answers. Keeps words clear.")
                    }
                }
                DisclosureGroup("Fine tuning", isExpanded: $showMore) {
                    Grid(horizontalSpacing: 24, verticalSpacing: 12) {
                        GridRow {
                            KnobRow(title: "Tail vs early", value: r.tailAmount, range: ReverbSettings.Range.tailAmount, step: 1, format: Fmt.percent, hint: "0 = close walls only. 100 = long tail only.")
                            KnobRow(title: "Tail gap", value: r.tailDelay, range: ReverbSettings.Range.tailDelay, step: 1, format: Fmt.ms, hint: "Extra wait before the long tail starts.")
                        }
                        GridRow {
                            KnobRow(title: "Tail thickness", value: r.density, range: ReverbSettings.Range.density, step: 0.01, format: Fmt.unit, hint: "Low sounds grainy, high sounds smooth.")
                            KnobRow(title: "Tail spread", value: r.spread, range: ReverbSettings.Range.spread, step: 0.01, format: Fmt.unit, hint: "Higher sounds less metallic.")
                        }
                        GridRow {
                            KnobRow(title: "Early room size", value: r.earlySize, range: ReverbSettings.Range.earlySize, step: 1, format: Fmt.ms, hint: "Size of the nearby walls.")
                            KnobRow(title: "Early brightness", value: r.earlyBrightness, range: ReverbSettings.Range.earlyBrightness, step: 0.01, format: Fmt.unit, hint: "Tone of the nearby walls.")
                        }
                        GridRow {
                            KnobRow(title: "Early thickness", value: r.earlyDensity, range: ReverbSettings.Range.earlyDensity, step: 0.01, format: Fmt.unit)
                            KnobRow(title: "Shimmer depth", value: r.shimmerDepth, range: ReverbSettings.Range.shimmerDepth, step: 0.01, format: Fmt.unit, hint: "Gentle movement in the tail.")
                        }
                        GridRow {
                            KnobRow(title: "Shimmer speed", value: r.shimmerRate, range: ReverbSettings.Range.shimmerRate, step: 0.01, format: Fmt.rate)
                            Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                        }
                    }
                    .padding(.top, 8)
                }
            }
        }
    }
}

// MARK: - Monitor volume

struct MonitorBar: View {
    @EnvironmentObject var audio: AudioController

    var body: some View {
        HStack(spacing: 12) {
            Button {
                audio.isMuted.toggle()
            } label: {
                Image(systemName: audio.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .frame(width: 22)
            }
            .help(audio.isMuted ? "Unmute" : "Mute your ears (the mic keeps running)")
            Text("Listening volume")
                .font(.callout)
            Slider(value: $audio.monitorVolume, in: 0...1)
                .frame(maxWidth: 360)
            Text(audio.isMuted ? "muted" : Fmt.unit(audio.monitorVolume))
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 56, alignment: .leading)
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}

// MARK: - Updates

/// Shows only when there is something to say: an update, progress, a result or a problem.
struct UpdateBanner: View {
    @EnvironmentObject var updater: Updater
    @EnvironmentObject var audio: AudioController

    var body: some View {
        if let content {
            HStack(spacing: 10) {
                Image(systemName: content.icon)
                Text(content.text).font(.callout)
                Spacer()
                if case .available = updater.phase {
                    Button("Install and restart") { Task { await updater.install() } }
                        .buttonStyle(.borderedProminent)
                        .help(audio.isRunning ? "This stops the mic, installs, and reopens Sada." : "Installs and reopens Sada.")
                }
                if case .working = updater.phase {
                    ProgressView().controlSize(.small)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(content.tint.opacity(0.15))
        }
    }

    private var content: (text: String, icon: String, tint: Color)? {
        switch updater.phase {
        case .available:
            return ("Sada \(updater.latest?.version ?? "") is ready to install. You are on \(updater.current).", "arrow.down.circle.fill", .accentColor)
        case .working(let message):
            return (message, "arrow.down.circle", .accentColor)
        case .upToDate:
            return ("Sada \(updater.current) is the latest version.", "checkmark.circle.fill", .green)
        case .failed(let message):
            return (message, "exclamationmark.triangle.fill", .orange)
        case .idle, .checking:
            return nil
        }
    }
}
