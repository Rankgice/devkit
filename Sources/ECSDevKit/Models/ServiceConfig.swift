import Foundation

enum ServiceKind: String, Codable, CaseIterable {
    case backend
    case frontend
}

enum RunMode: String, Codable, CaseIterable {
    case goRun = "go run"
    case dlvDebug = "dlv debug"
}

enum ProcessStatus: String {
    case idle = "idle"
    case starting = "starting"
    case running = "running"
    case stopping = "stopping"
    case stopped = "stopped"
    case error = "error"
}

struct ServiceConfig: Identifiable, Hashable {
    let id: String
    let name: String
    let displayName: String
    let kind: ServiceKind
    let isGateway: Bool
    let localDebugNote: String?
    let runtimeTargetID: String?
    let runtimeTargetName: String?

    var grpcPort: Int = 0
    var httpPort: Int = 0
    var dlvPort: Int = 0
    var devPort: Int = 0  // frontend only

    var runtimeServiceID: String { runtimeTargetID ?? id }
    var runtimeServiceName: String { runtimeTargetName ?? name }
    var usesRuntimeAlias: Bool { runtimeServiceID != id }

    static let backendServices: [ServiceConfig] = [
        ServiceConfig(id: "portal", name: "portal", displayName: "Portal (Gateway)", kind: .backend, isGateway: true, localDebugNote: nil, runtimeTargetID: nil, runtimeTargetName: nil),
        ServiceConfig(id: "user", name: "user", displayName: "User", kind: .backend, isGateway: false, localDebugNote: nil, runtimeTargetID: nil, runtimeTargetName: nil),
        ServiceConfig(id: "admin", name: "admin", displayName: "Admin", kind: .backend, isGateway: false, localDebugNote: nil, runtimeTargetID: nil, runtimeTargetName: nil),
        ServiceConfig(id: "org", name: "org", displayName: "Org", kind: .backend, isGateway: false, localDebugNote: nil, runtimeTargetID: nil, runtimeTargetName: nil),
        ServiceConfig(id: "project", name: "project", displayName: "Project", kind: .backend, isGateway: false, localDebugNote: "Uses the Org runtime.", runtimeTargetID: "org", runtimeTargetName: "org"),
        ServiceConfig(id: "app", name: "app", displayName: "App", kind: .backend, isGateway: false, localDebugNote: nil, runtimeTargetID: nil, runtimeTargetName: nil),
        ServiceConfig(id: "vault", name: "vault", displayName: "Vault", kind: .backend, isGateway: false, localDebugNote: nil, runtimeTargetID: nil, runtimeTargetName: nil),
        ServiceConfig(id: "job", name: "job", displayName: "Job", kind: .backend, isGateway: false, localDebugNote: nil, runtimeTargetID: nil, runtimeTargetName: nil),
        ServiceConfig(id: "material", name: "material", displayName: "Material", kind: .backend, isGateway: false, localDebugNote: nil, runtimeTargetID: nil, runtimeTargetName: nil),
        ServiceConfig(id: "activity", name: "activity", displayName: "Activity", kind: .backend, isGateway: false, localDebugNote: nil, runtimeTargetID: nil, runtimeTargetName: nil),
        ServiceConfig(id: "misc", name: "misc", displayName: "Misc", kind: .backend, isGateway: false, localDebugNote: nil, runtimeTargetID: nil, runtimeTargetName: nil),
        ServiceConfig(id: "scheduler", name: "scheduler", displayName: "Scheduler", kind: .backend, isGateway: false, localDebugNote: nil, runtimeTargetID: nil, runtimeTargetName: nil),
    ]

    static let frontendServices: [ServiceConfig] = [
        ServiceConfig(id: "aurora", name: "aurora", displayName: "Aurora (User)", kind: .frontend, isGateway: false, localDebugNote: nil, runtimeTargetID: nil, runtimeTargetName: nil, devPort: 5173),
        ServiceConfig(id: "boreas", name: "boreas", displayName: "Boreas (Admin)", kind: .frontend, isGateway: false, localDebugNote: nil, runtimeTargetID: nil, runtimeTargetName: nil, devPort: 5174),
    ]

    static let all: [ServiceConfig] = backendServices + frontendServices

    static func byID(_ id: String) -> ServiceConfig? {
        all.first { $0.id == id }
    }

    func hash(into hasher: inout Hasher) { hasher.combine(id) }
    static func == (lhs: ServiceConfig, rhs: ServiceConfig) -> Bool { lhs.id == rhs.id }
}
