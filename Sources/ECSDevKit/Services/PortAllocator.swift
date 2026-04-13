import Foundation

/// Checks if a TCP port is in use on localhost.
enum PortAllocator {

    /// Returns true if the port is currently in use.
    static func isPortInUse(_ port: Int) -> Bool {
        let sock = socket(AF_INET, SOCK_STREAM, 0)
        guard sock >= 0 else { return false }
        defer { close(sock) }

        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = in_port_t(port).bigEndian
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")

        let result = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                connect(sock, sockPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }

        return result == 0
    }

    /// Check all allocated ports for conflicts.
    static func checkConflicts(services: [String: ServiceConfig]) -> [String] {
        var conflicts: [String] = []
        for (_, svc) in services {
            if svc.kind == .backend {
                if isPortInUse(svc.grpcPort) {
                    conflicts.append("\(svc.name) gRPC port \(svc.grpcPort) is in use")
                }
                if isPortInUse(svc.httpPort) {
                    conflicts.append("\(svc.name) HTTP port \(svc.httpPort) is in use")
                }
                if svc.dlvPort > 0 && isPortInUse(svc.dlvPort) {
                    conflicts.append("\(svc.name) dlv port \(svc.dlvPort) is in use")
                }
            } else if svc.kind == .frontend {
                if isPortInUse(svc.devPort) {
                    conflicts.append("\(svc.name) dev port \(svc.devPort) is in use")
                }
            }
        }
        return conflicts
    }
}
