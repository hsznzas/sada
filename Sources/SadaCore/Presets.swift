import Foundation

public struct Preset: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    /// Short Arabic label shown under the name. Empty for presets the user saves.
    public var arabicName: String
    public var settings: EffectSettings
    public var isBuiltIn: Bool

    public init(id: UUID = UUID(), name: String, arabicName: String = "", settings: EffectSettings, isBuiltIn: Bool = false) {
        self.id = id
        self.name = name
        self.arabicName = arabicName
        self.settings = settings
        self.isBuiltIn = isBuiltIn
    }
}

/// Starting points. These are first guesses tuned by measurement, not by ear yet:
/// expect to adjust them after listening.
public enum BuiltInPresets {

    public static let all: [Preset] = [clean, smallMasjid, largeMasjid, grandMosque, classicEcho, dome, warmStudio]

    // Fixed ids so a saved "last used preset" still finds them after an update.
    private static func id(_ n: Int) -> UUID {
        UUID(uuidString: String(format: "5ADA0000-0000-0000-0000-%012d", n))!
    }

    public static let clean = Preset(
        id: id(1), name: "Clean Voice", arabicName: "صوت نقي",
        settings: make(
            voice: { $0.leveling = 45 },
            echo: { $0.enabled = false },
            reverb: { $0.mix = 12; $0.decay = 0.8; $0.tailAmount = 35; $0.preDelay = 5 }
        ),
        isBuiltIn: true
    )

    public static let smallMasjid = Preset(
        id: id(2), name: "Small Masjid", arabicName: "مسجد صغير",
        settings: make(
            echo: { $0.enabled = false },
            reverb: { $0.mix = 25; $0.decay = 1.6; $0.tailAmount = 55; $0.preDelay = 10; $0.brightness = 0.7 }
        ),
        isBuiltIn: true
    )

    public static let largeMasjid = Preset(
        id: id(3), name: "Large Masjid", arabicName: "مسجد كبير",
        settings: make(
            echo: { $0.time = 180; $0.repeats = 15; $0.mix = 10; $0.tone = 4000 },
            reverb: { $0.mix = 33; $0.decay = 3.2; $0.tailAmount = 65; $0.preDelay = 20; $0.brightness = 0.62 }
        ),
        isBuiltIn: true
    )

    public static let grandMosque = Preset(
        id: id(4), name: "Grand Mosque", arabicName: "الحرم",
        settings: make(
            voice: { $0.clarity = 4; $0.leveling = 50 },
            echo: { $0.time = 320; $0.repeats = 25; $0.mix = 16; $0.tone = 3500 },
            reverb: { $0.mix = 40; $0.decay = 5.5; $0.tailAmount = 75; $0.preDelay = 25; $0.tailDelay = 30; $0.brightness = 0.55; $0.density = 0.85 }
        ),
        isBuiltIn: true
    )

    public static let classicEcho = Preset(
        id: id(5), name: "Classic Echo", arabicName: "صدى كلاسيكي",
        settings: make(
            echo: { $0.time = 280; $0.repeats = 40; $0.mix = 28; $0.tone = 5000 },
            reverb: { $0.mix = 15; $0.decay = 1.2; $0.tailAmount = 50 }
        ),
        isBuiltIn: true
    )

    public static let dome = Preset(
        id: id(6), name: "Stone Dome", arabicName: "قبة",
        settings: make(
            echo: { $0.enabled = false },
            reverb: { $0.mix = 45; $0.decay = 7.5; $0.tailAmount = 85; $0.preDelay = 30; $0.tailDelay = 45; $0.brightness = 0.5; $0.density = 0.9; $0.shimmerDepth = 0.4 }
        ),
        isBuiltIn: true
    )

    public static let warmStudio = Preset(
        id: id(7), name: "Warm Studio", arabicName: "استوديو دافئ",
        settings: make(
            voice: { $0.warmth = 3; $0.clarity = 2; $0.leveling = 60; $0.noiseGate = 20 },
            echo: { $0.enabled = false },
            reverb: { $0.mix = 15; $0.decay = 1.0; $0.tailAmount = 45; $0.earlySize = 8; $0.brightness = 0.8 }
        ),
        isBuiltIn: true
    )

    private static func make(
        voice: (inout VoiceSettings) -> Void = { _ in },
        echo: (inout EchoSettings) -> Void = { _ in },
        reverb: (inout ReverbSettings) -> Void = { _ in }
    ) -> EffectSettings {
        var v = VoiceSettings()
        var e = EchoSettings()
        var r = ReverbSettings()
        voice(&v)
        echo(&e)
        reverb(&r)
        return EffectSettings(voice: v, echo: e, reverb: r)
    }
}
