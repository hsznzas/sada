import XCTest
@testable import SadaCore

final class RenderTests: XCTestCase {

    func testEveryPresetMakesCleanSound() throws {
        for preset in BuiltInPresets.all {
            let out = try OfflineRender.run(preset.settings, input: OfflineRender.burst(), seconds: 3)
            XCTAssertFalse(out.contains { !$0.isFinite }, "\(preset.name) produced NaN or infinity")
            let peak = out.map(abs).max() ?? 0
            XCTAssertGreaterThan(peak, 0.01, "\(preset.name) is silent")
            XCTAssertLessThanOrEqual(peak, 1.0, "\(preset.name) clips")
        }
    }

    func testLimiterStopsClippingEvenWithHugeGain() throws {
        var settings = BuiltInPresets.grandMosque.settings
        settings.voice.inputGain = 24
        let out = try OfflineRender.run(settings, input: OfflineRender.sine(seconds: 1, level: 0.9), seconds: 1.5)
        let peak = out.map(abs).max() ?? 0
        XCTAssertLessThanOrEqual(peak, 1.0)
        XCTAssertGreaterThan(peak, 0.5)
    }

    func testBigHallRingsLongerThanCleanVoice() throws {
        let clean = try OfflineRender.run(BuiltInPresets.clean.settings, input: OfflineRender.burst(), seconds: 5)
        let dome = try OfflineRender.run(BuiltInPresets.dome.settings, input: OfflineRender.burst(), seconds: 5)
        let cleanTail = OfflineRender.rmsDB(clean, from: 2.5, to: 3.5)
        let domeTail = OfflineRender.rmsDB(dome, from: 2.5, to: 3.5)
        XCTAssertGreaterThan(domeTail - cleanTail, 30, "dome tail \(domeTail) dB vs clean \(cleanTail) dB")
        XCTAssertGreaterThan(domeTail, -70, "dome tail should still be audible at 3 s")
    }

    func testDecayKnobRoughlyMatchesSeconds() throws {
        for target in [1.0, 2.5, 5.0] {
            var settings = EffectSettings()
            settings.voice.enabled = false
            settings.echo.enabled = false
            settings.reverb.mix = 100
            settings.reverb.tailAmount = 100
            settings.reverb.decay = target
            let out = try OfflineRender.run(settings, input: OfflineRender.burst(seconds: 0.05), seconds: target + 3)
            let start = OfflineRender.rmsDB(out, from: 0.05, to: 0.15)
            // Find when the tail has dropped 40 dB, then extrapolate to 60 dB.
            var t40 = target + 3
            var t = 0.15
            while t < target + 2.9 {
                if OfflineRender.rmsDB(out, from: t, to: t + 0.1) < start - 40 { t40 = t; break }
                t += 0.05
            }
            let measured = t40 * 1.5
            XCTAssertEqual(measured, target, accuracy: target * 0.5, "asked \(target) s, measured \(measured) s")
        }
    }

    func testEchoRepeatsAtTheSetTime() throws {
        var settings = EffectSettings()
        settings.voice.enabled = false
        settings.reverb.enabled = false
        settings.echo.time = 400
        settings.echo.repeats = 30
        settings.echo.mix = 50
        let out = try OfflineRender.run(settings, input: OfflineRender.burst(seconds: 0.02), seconds: 1.2)
        let gap = OfflineRender.rmsDB(out, from: 0.15, to: 0.35)
        let firstRepeat = OfflineRender.rmsDB(out, from: 0.39, to: 0.43)
        XCTAssertGreaterThan(firstRepeat - gap, 30, "repeat \(firstRepeat) dB vs silence \(gap) dB")
    }

    func testTurningEverythingOffPassesTheVoiceThrough() throws {
        var settings = EffectSettings()
        settings.voice.enabled = false
        settings.echo.enabled = false
        settings.reverb.enabled = false
        let input = OfflineRender.sine(seconds: 0.5, level: 0.3)
        let out = try OfflineRender.run(settings, input: input, seconds: 1)
        let inLevel = OfflineRender.rmsDB(input, from: 0.1, to: 0.4)
        let outLevel = OfflineRender.rmsDB(out, from: 0.1, to: 0.4)
        XCTAssertEqual(outLevel, inLevel, accuracy: 4, "dry path should be about unity gain")
        XCTAssertLessThan(OfflineRender.rmsDB(out, from: 0.7, to: 1.0), -80, "no tail when effects are off")
    }
}
