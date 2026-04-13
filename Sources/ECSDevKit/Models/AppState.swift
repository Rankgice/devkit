import Foundation
import SwiftUI

@Observable
final class AppState {
    // MARK: - Project paths (each independently configurable, persisted)
    var polarisRoot: String {
        didSet { UserDefaults.standard.set(polarisRoot, forKey: "com.ecs-devkit.polaris-root") }
    }
    var auroraRoot: String {
        didSet { UserDefaults.standard.set(auroraRoot, forKey: "com.ecs-devkit.aurora-root") }
    }
    var boreasRoot: String {
        didSet { UserDefaults.standard.set(boreasRoot, forKey: "com.ecs-devkit.boreas-root") }
    }

    /// Whether the backend project path is valid
    var needsSetup: Bool {
        !FileManager.default.fileExists(atPath: "\(polarisRoot)/go.work")
    }

    var isAuroraConfigured: Bool {
        !auroraRoot.isEmpty && FileManager.default.fileExists(atPath: "\(auroraRoot)/package.json")
    }

    var isBoreasConfigured: Bool {
        !boreasRoot.isEmpty && FileManager.default.fileExists(atPath: "\(boreasRoot)/package.json")
    }

    // MARK: - Selection
    var selectedServiceIDs: Set<String> = ["portal"]
    var runMode: RunMode = .dlvDebug

    // MARK: - Runtime state
    var serviceStates: [String: ServiceProcessState] = [:]
    var isLaunching = false
    var isStopping = false
    var lastError: String? = nil

    // MARK: - Presets
    var presets: [Preset] = []
    var customPresets: [Preset] = []

    // MARK: - Config
    var baseGRPCPort = 17000
    var baseHTTPPort = 18000
    var baseDlvPort = 2345

    init() {
        self.polarisRoot = UserDefaults.standard.string(forKey: "com.ecs-devkit.polaris-root") ?? ""
        self.auroraRoot = UserDefaults.standard.string(forKey: "com.ecs-devkit.aurora-root") ?? ""
        self.boreasRoot = UserDefaults.standard.string(forKey: "com.ecs-devkit.boreas-root") ?? ""

        let store = PresetStore()
        self.customPresets = store.load()
        self.selectedServiceIDs.insert("portal")
    }

    // MARK: - Computed

    var allPresets: [Preset] { Preset.defaultPresets + customPresets }

    var selectedServices: [ServiceConfig] {
        ServiceConfig.all.filter { selectedServiceIDs.contains($0.id) }
    }

    var selectedBackendServices: [ServiceConfig] {
        selectedServices.filter { $0.kind == .backend }
    }

    var runtimeBackendServices: [ServiceConfig] {
        let runtimeIDs = Set(selectedBackendServices.map(\.runtimeServiceID))
        return ServiceConfig.backendServices.filter { runtimeIDs.contains($0.id) }
    }

    var selectedFrontendServices: [ServiceConfig] {
        selectedServices.filter { $0.kind == .frontend }
    }

    var runningCount: Int {
        serviceStates.values.filter { $0.status == .running }.count
    }

    var selectedCount: Int {
        selectedServiceIDs.count
    }

    var hasRunningProcesses: Bool {
        serviceStates.values.contains { $0.status == .running || $0.status == .starting }
    }

    // MARK: - Selection helpers

    func toggleService(_ id: String) {
        if id == "portal" { return }
        // Don't allow selecting unconfigured frontends
        if id == "aurora" && !isAuroraConfigured { return }
        if id == "boreas" && !isBoreasConfigured { return }
        if selectedServiceIDs.contains(id) {
            selectedServiceIDs.remove(id)
        } else {
            selectedServiceIDs.insert(id)
        }
    }

    func applyPreset(_ preset: Preset) {
        selectedServiceIDs = Set(preset.serviceIDs)
        selectedServiceIDs.insert("portal")
    }

    func allocatePorts() -> [String: ServiceConfig] {
        var configs: [String: ServiceConfig] = [:]
        for (idx, svc) in runtimeBackendServices.enumerated() {
            var config = svc
            config.grpcPort = baseGRPCPort + idx
            config.httpPort = baseHTTPPort + idx
            config.dlvPort = baseDlvPort + idx
            configs[svc.id] = config
        }
        for svc in selectedFrontendServices {
            configs[svc.id] = svc
        }
        return configs
    }

    var portalHTTPPort: Int {
        let allocated = allocatePorts()
        return allocated["portal"]?.httpPort ?? baseHTTPPort
    }

    func frontendRoot(for serviceID: String) -> String? {
        switch serviceID {
        case "aurora": return isAuroraConfigured ? auroraRoot : nil
        case "boreas": return isBoreasConfigured ? boreasRoot : nil
        default: return nil
        }
    }

    func runtimeServiceID(for serviceID: String) -> String {
        ServiceConfig.byID(serviceID)?.runtimeServiceID ?? serviceID
    }

    func runtimeService(for serviceID: String) -> ServiceConfig? {
        let runtimeID = runtimeServiceID(for: serviceID)
        return ServiceConfig.byID(runtimeID)
    }

    func processState(for serviceID: String) -> ServiceProcessState? {
        serviceStates[runtimeServiceID(for: serviceID)]
    }

    func logFileURL(for serviceID: String) -> URL? {
        processState(for: serviceID)?.logFileURL
    }
}

@Observable
final class ServiceProcessState: Identifiable, @unchecked Sendable {
    var id: String { serviceID }
    let serviceID: String
    var status: ProcessStatus = .idle
    var pid: Int32? = nil
    var logLines: [String] = []
    var process: Process? = nil
    var dlvPort: Int? = nil
    var httpPort: Int? = nil
    var grpcPort: Int? = nil
    var devPort: Int? = nil
    var logFileURL: URL? = nil

    init(serviceID: String) {
        self.serviceID = serviceID
    }

    func appendLog(_ line: String) {
        logLines.append(line)
        if logLines.count > 2000 {
            logLines.removeFirst(logLines.count - 2000)
        }
    }
}
