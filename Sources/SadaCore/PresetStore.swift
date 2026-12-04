import Foundation

/// Saves the user's own presets as a JSON file. Built-in presets are never written to disk.
public struct PresetStore {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    /// ~/Library/Application Support/Sada/presets.json
    public static func standard() -> PresetStore {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return PresetStore(fileURL: base.appendingPathComponent("Sada/presets.json"))
    }

    /// Returns the saved presets, or an empty list if none were saved yet.
    /// Throws only if a file exists but cannot be read, so a damaged file is reported, not wiped.
    public func load() throws -> [Preset] {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return [] }
        let data = try Data(contentsOf: fileURL)
        return try JSONDecoder().decode([Preset].self, from: data)
            .map { preset in
                var copy = preset
                copy.isBuiltIn = false
                copy.settings = preset.settings.clamped()
                return copy
            }
    }

    public func save(_ presets: [Preset]) throws {
        let mine = presets.filter { !$0.isBuiltIn }
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(mine).write(to: fileURL, options: .atomic)
    }

    // MARK: Pure list edits (return a new list, never change the input)

    /// Adds a preset, or replaces the user's preset with the same name.
    public static func upserting(_ preset: Preset, into presets: [Preset]) -> [Preset] {
        let trimmed = preset.name.trimmingCharacters(in: .whitespacesAndNewlines)
        var newPreset = preset
        newPreset.name = trimmed.isEmpty ? "My Preset" : trimmed
        newPreset.isBuiltIn = false
        if let existing = presets.first(where: { !$0.isBuiltIn && $0.name == newPreset.name }) {
            newPreset.id = existing.id
            return presets.map { $0.id == existing.id ? newPreset : $0 }
        }
        return presets + [newPreset]
    }

    /// Removes one of the user's presets. Built-in presets cannot be removed.
    public static func removing(id: UUID, from presets: [Preset]) -> [Preset] {
        presets.filter { $0.isBuiltIn || $0.id != id }
    }
}
