import AVFoundation
import XCTest
@testable import SadaCore

final class PresetTests: XCTestCase {

    func testBuiltInsHaveUniqueIdsAndNames() {
        let all = BuiltInPresets.all
        XCTAssertGreaterThanOrEqual(all.count, 5)
        XCTAssertEqual(Set(all.map(\.id)).count, all.count)
        XCTAssertEqual(Set(all.map(\.name)).count, all.count)
        XCTAssertTrue(all.allSatisfy { $0.isBuiltIn })
    }

    func testBuiltInsAreAlreadyInsideTheirRanges() {
        for preset in BuiltInPresets.all {
            XCTAssertEqual(preset.settings, preset.settings.clamped(), "\(preset.name) has a value outside its slider range")
        }
    }

    func testSettingsSurviveJSONRoundTrip() throws {
        let original = BuiltInPresets.grandMosque
        let data = try JSONEncoder().encode(original)
        XCTAssertEqual(try JSONDecoder().decode(Preset.self, from: data), original)
    }

    func testClampingPullsWildValuesBack() {
        var settings = EffectSettings()
        settings.echo.repeats = 500
        settings.reverb.decay = -3
        settings.voice.inputGain = 99
        let clamped = settings.clamped()
        XCTAssertEqual(clamped.echo.repeats, EchoSettings.Range.repeats.max)
        XCTAssertEqual(clamped.reverb.decay, ReverbSettings.Range.decay.min)
        XCTAssertEqual(clamped.voice.inputGain, VoiceSettings.Range.inputGain.max)
    }

    func testUpsertAddsThenReplacesByName() {
        let start = BuiltInPresets.all
        let first = Preset(name: "  Fajr  ", settings: EffectSettings())
        let added = PresetStore.upserting(first, into: start)
        XCTAssertEqual(added.count, start.count + 1)
        XCTAssertEqual(added.last?.name, "Fajr")

        var changed = EffectSettings()
        changed.reverb.decay = 4
        let replaced = PresetStore.upserting(Preset(name: "Fajr", settings: changed), into: added)
        XCTAssertEqual(replaced.count, added.count)
        XCTAssertEqual(replaced.last?.settings.reverb.decay, 4)
        XCTAssertEqual(replaced.last?.id, added.last?.id)
        XCTAssertEqual(start.count, BuiltInPresets.all.count, "input list must not change")
    }

    func testSavingAsABuiltInNameMakesAUserCopy() {
        let list = PresetStore.upserting(Preset(name: "Grand Mosque", settings: EffectSettings()), into: BuiltInPresets.all)
        XCTAssertEqual(list.filter { $0.name == "Grand Mosque" }.count, 2)
        XCTAssertTrue(list.contains(BuiltInPresets.grandMosque))
    }

    func testBuiltInsCannotBeRemoved() {
        let list = PresetStore.removing(id: BuiltInPresets.clean.id, from: BuiltInPresets.all)
        XCTAssertEqual(list, BuiltInPresets.all)
    }

    func testStoreWritesOnlyUserPresets() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = PresetStore(fileURL: dir.appendingPathComponent("presets.json"))
        XCTAssertEqual(try store.load(), [])

        let list = PresetStore.upserting(Preset(name: "Taraweeh", settings: BuiltInPresets.largeMasjid.settings), into: BuiltInPresets.all)
        try store.save(list)
        let loaded = try store.load()
        XCTAssertEqual(loaded.map(\.name), ["Taraweeh"])
        XCTAssertEqual(loaded.first?.settings, BuiltInPresets.largeMasjid.settings)
    }

    func testDamagedFileIsReportedNotWiped() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("presets.json")
        try Data("not json".utf8).write(to: url)
        XCTAssertThrowsError(try PresetStore(fileURL: url).load())
        XCTAssertEqual(try Data(contentsOf: url), Data("not json".utf8))
    }
}

final class ParamTests: XCTestCase {

    /// Checks our mapped values against the ranges the real Apple units report.
    private func assertInsideLiveRanges(_ values: [AudioUnitParameterID: Float], subType: OSType, file: StaticString = #filePath, line: UInt = #line) {
        let unit = AVAudioUnitEffect(audioComponentDescription: EffectChain.apple(subType))
        let params = Dictionary(uniqueKeysWithValues: (unit.auAudioUnit.parameterTree?.allParameters ?? []).map { ($0.address, $0) })
        for (id, value) in values {
            guard let param = params[AUParameterAddress(id)] else {
                XCTFail("unit has no parameter \(id)", file: file, line: line)
                continue
            }
            XCTAssertGreaterThanOrEqual(value, param.minValue, "\(param.displayName) too low", file: file, line: line)
            XCTAssertLessThanOrEqual(value, param.maxValue, "\(param.displayName) too high", file: file, line: line)
        }
    }

    private func extremes() -> [EffectSettings] {
        var low = EffectSettings()
        var high = EffectSettings()
        low.voice.leveling = 0; low.voice.noiseGate = 0
        high.voice.leveling = 100; high.voice.noiseGate = 100
        low.reverb.decay = 0; low.reverb.earlySize = 0; low.reverb.preDelay = 0; low.reverb.tailDelay = 0
        high.reverb.decay = 100; high.reverb.earlySize = 100; high.reverb.preDelay = 100; high.reverb.tailDelay = 1000
        return [low, high] + BuiltInPresets.all.map(\.settings)
    }

    func testReverbValuesFitTheRealUnit() {
        for s in extremes() { assertInsideLiveRanges(AudioParams.reverb(s.reverb), subType: kAudioUnitSubType_MatrixReverb) }
    }

    func testDynamicsValuesFitTheRealUnit() {
        for s in extremes() { assertInsideLiveRanges(AudioParams.dynamics(s.voice), subType: kAudioUnitSubType_DynamicsProcessor) }
    }

    func testLimiterValuesFitTheRealUnit() {
        assertInsideLiveRanges(AudioParams.limiter, subType: kAudioUnitSubType_PeakLimiter)
    }

    func testLevelingZeroMeansNoGateAndNoMakeupGain() {
        var voice = VoiceSettings()
        voice.leveling = 0
        voice.noiseGate = 0
        let d = AudioParams.dynamics(voice)
        XCTAssertEqual(d[AudioParams.Dynamics.expansionRatio], 1)
        XCTAssertEqual(d[AudioParams.Dynamics.gain], 0)
    }
}

final class ChannelMapTests: XCTestCase {
    func testStereoMicUsesItsOwnTwoChannels() {
        XCTAssertEqual(AggregateDevice.micChannelMap(micChannels: 2, engineChannels: 2), [0, 1])
    }

    func testMonoMicIsCopiedToBothSides() {
        XCTAssertEqual(AggregateDevice.micChannelMap(micChannels: 1, engineChannels: 2), [0, 0])
    }

    func testBigInterfaceOnlyFeedsWhatTheEngineTakes() {
        XCTAssertEqual(AggregateDevice.micChannelMap(micChannels: 8, engineChannels: 2), [0, 1])
    }

    func testMicAfterAHeadsetMicIsShifted() {
        XCTAssertEqual(AggregateDevice.micChannelMap(micChannels: 2, engineChannels: 2, offset: 1), [1, 2])
        XCTAssertEqual(AggregateDevice.micChannelMap(micChannels: 1, engineChannels: 2, offset: 2), [2, 2])
    }

    func testNoChannelsMeansNoMap() {
        XCTAssertEqual(AggregateDevice.micChannelMap(micChannels: 0, engineChannels: 2), [])
    }
}
