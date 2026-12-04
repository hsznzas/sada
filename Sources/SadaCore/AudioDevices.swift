import CoreAudio
import Foundation

public struct AudioDevice: Identifiable, Hashable, Sendable {
    public let id: AudioDeviceID
    public let uid: String
    public let name: String
    public let inputChannels: Int
    public let outputChannels: Int
    public let transport: UInt32

    public var isBluetooth: Bool {
        transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE
    }

    /// Outputs where the mic is likely to hear the sound again and howl.
    public var isLikelySpeaker: Bool {
        let lower = name.lowercased()
        if lower.contains("headphone") || lower.contains("airpods") || lower.contains("headset") { return false }
        if lower.contains("speaker") { return true }
        return transport == kAudioDeviceTransportTypeHDMI || transport == kAudioDeviceTransportTypeDisplayPort
    }
}

/// Reads the Mac's audio devices straight from Core Audio.
public enum AudioDevices {

    public static func all() -> [AudioDevice] {
        var address = globalAddress(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.compactMap(device)
            .filter { !$0.uid.hasPrefix(AggregateDevice.uidPrefix) }
    }

    public static func inputs() -> [AudioDevice] { all().filter { $0.inputChannels > 0 } }
    public static func outputs() -> [AudioDevice] { all().filter { $0.outputChannels > 0 } }

    public static func defaultInput() -> AudioDevice? { defaultDevice(kAudioHardwarePropertyDefaultInputDevice) }
    public static func defaultOutput() -> AudioDevice? { defaultDevice(kAudioHardwarePropertyDefaultOutputDevice) }

    public static func device(_ id: AudioDeviceID) -> AudioDevice? {
        guard let uid = string(id, kAudioDevicePropertyDeviceUID) else { return nil }
        return AudioDevice(
            id: id,
            uid: uid,
            name: string(id, kAudioObjectPropertyName) ?? "Unknown device",
            inputChannels: channels(id, kAudioObjectPropertyScopeInput),
            outputChannels: channels(id, kAudioObjectPropertyScopeOutput),
            transport: uint32(id, kAudioDevicePropertyTransportType) ?? 0
        )
    }

    /// Asks the device for a smaller buffer. Smaller = less delay in the headphones.
    @discardableResult
    public static func setBufferSize(_ frames: UInt32, on id: AudioDeviceID) -> OSStatus {
        var address = globalAddress(kAudioDevicePropertyBufferFrameSize)
        var value = frames
        return AudioObjectSetPropertyData(id, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value)
    }

    public static func bufferSize(of id: AudioDeviceID) -> UInt32? {
        uint32(id, kAudioDevicePropertyBufferFrameSize)
    }

    public static func sampleRate(of id: AudioDeviceID) -> Double? {
        var address = globalAddress(kAudioDevicePropertyNominalSampleRate)
        var rate: Float64 = 0
        var size = UInt32(MemoryLayout<Float64>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &rate) == noErr else { return nil }
        return rate
    }

    /// Device + safety-offset latency for one direction, in frames.
    public static func hardwareLatencyFrames(of id: AudioDeviceID, input: Bool) -> UInt32 {
        let scope = input ? kAudioObjectPropertyScopeInput : kAudioObjectPropertyScopeOutput
        let latency = uint32(id, kAudioDevicePropertyLatency, scope: scope) ?? 0
        let safety = uint32(id, kAudioDevicePropertySafetyOffset, scope: scope) ?? 0
        return latency + safety
    }

    /// Calls `onChange` (on the main queue) whenever a device is plugged in or removed.
    public static func watchDeviceList(_ onChange: @escaping () -> Void) -> AudioObjectPropertyListenerBlock {
        var address = globalAddress(kAudioHardwarePropertyDevices)
        let block: AudioObjectPropertyListenerBlock = { _, _ in onChange() }
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, block)
        return block
    }

    // MARK: Helpers

    static func globalAddress(_ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func defaultDevice(_ selector: AudioObjectPropertySelector) -> AudioDevice? {
        guard let id = uint32(AudioObjectID(kAudioObjectSystemObject), selector) else { return nil }
        return device(id)
    }

    private static func string(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = globalAddress(selector)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr, let value else { return nil }
        return value.takeRetainedValue() as String
    }

    private static func uint32(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> UInt32? {
        var address = globalAddress(selector, scope: scope)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }

    private static func channels(_ id: AudioObjectID, _ scope: AudioObjectPropertyScope) -> Int {
        var address = globalAddress(kAudioDevicePropertyStreamConfiguration, scope: scope)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr, size > 0 else { return 0 }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, raw) == noErr else { return 0 }
        let list = UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self))
        return list.reduce(0) { $0 + Int($1.mNumberChannels) }
    }
}

/// On a Mac, one audio engine talks to one device. When the mic and the headphones are
/// different devices, we join them into a hidden, private "aggregate" device. The output
/// keeps the clock and the mic is resampled to it (drift correction), so they stay in sync.
public enum AggregateDevice {
    static let uidPrefix = "com.hassan.sada.pair."

    /// Device channels to feed into an engine input of `engineChannels` channels, taking only the
    /// mic's own channels. In a pair the output device comes first, so if it has inputs of its own
    /// (a headset mic) the chosen mic starts at `offset`. A mono mic is copied to every channel so
    /// folding to mono keeps its full level.
    public static func micChannelMap(micChannels: Int, engineChannels: Int, offset: Int = 0) -> [Int32] {
        guard micChannels > 0, engineChannels > 0, offset >= 0 else { return [] }
        return (0..<engineChannels).map { Int32(offset + $0 % micChannels) }
    }

    public static func create(input: AudioDevice, output: AudioDevice) throws -> AudioDeviceID {
        let description: [String: Any] = [
            kAudioAggregateDeviceUIDKey: uidPrefix + UUID().uuidString,
            kAudioAggregateDeviceNameKey: "Sada (\(input.name) → \(output.name))",
            kAudioAggregateDeviceIsPrivateKey: 1,
            kAudioAggregateDeviceMainSubDeviceKey: output.uid,
            // The output goes first: it sets the pair's clock and sample rate (a 96 kHz mic listed
            // first breaks a 48 kHz output). Its own input channels, if any, come before the mic's,
            // so the engine skips them with a channel map (see micChannelMap).
            kAudioAggregateDeviceSubDeviceListKey: [
                [kAudioSubDeviceUIDKey: output.uid, kAudioSubDeviceDriftCompensationKey: 0],
                [kAudioSubDeviceUIDKey: input.uid, kAudioSubDeviceDriftCompensationKey: 1],
            ],
        ]
        var id: AudioDeviceID = 0
        let status = AudioHardwareCreateAggregateDevice(description as CFDictionary, &id)
        guard status == noErr, id != 0 else { throw DeviceError.couldNotPair(status) }
        return id
    }

    public static func destroy(_ id: AudioDeviceID) {
        AudioHardwareDestroyAggregateDevice(id)
    }

    public enum DeviceError: LocalizedError {
        case couldNotPair(OSStatus)

        public var errorDescription: String? {
            switch self {
            case .couldNotPair(let status):
                return "Could not join the mic and the output together (code \(status)). Try another pair."
            }
        }
    }
}
