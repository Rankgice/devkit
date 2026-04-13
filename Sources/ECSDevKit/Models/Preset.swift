import Foundation

struct Preset: Identifiable, Codable, Hashable {
    var id: String { name }
    let name: String
    let serviceIDs: [String]

    static let defaultPresets: [Preset] = [
        Preset(name: "Gateway Only", serviceIDs: ["portal"]),
        Preset(name: "Portal + Org + Project + Boreas", serviceIDs: ["portal", "org", "project", "boreas"]),
        Preset(name: "Full Backend", serviceIDs: ServiceConfig.backendServices.map(\.id)),
    ]
}
