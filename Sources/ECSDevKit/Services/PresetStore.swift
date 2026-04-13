import Foundation

/// Manages preset configurations, persisted to UserDefaults.
struct PresetStore {
    private let key = "com.ecs-devkit.custom-presets"

    func load() -> [Preset] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let presets = try? JSONDecoder().decode([Preset].self, from: data) else {
            return []
        }
        return presets
    }

    func save(_ presets: [Preset]) {
        guard let data = try? JSONEncoder().encode(presets) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }

    func add(_ preset: Preset) {
        var current = load()
        current.removeAll { $0.name == preset.name }
        current.append(preset)
        save(current)
    }

    func remove(_ name: String) {
        var current = load()
        current.removeAll { $0.name == name }
        save(current)
    }
}
