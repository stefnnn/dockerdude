import Foundation

struct DockerContainer: Identifiable, Equatable {
    let id: String
    let name: String
    let status: ContainerStatus
    let state: String
    let ports: [PortMapping]
    let composeProject: String?
    let composeService: String?
    let image: String
    
    var displayName: String {
        let truncated = name.prefix(AppConstants.containerNameMaxLength)
        return String(truncated)
    }
    
    var primaryPort: String? {
        ports.first?.publicPort.map { ":\($0)" }
    }
    
    static func == (lhs: DockerContainer, rhs: DockerContainer) -> Bool {
        lhs.id == rhs.id && lhs.status == rhs.status && lhs.state == rhs.state
    }
}

enum ContainerStatus: String {
    case running = "running"
    case exited = "exited"
    case paused = "paused"
    case restarting = "restarting"
    case dead = "dead"
    case created = "created"
    case removing = "removing"
    case unknown = "unknown"
    
    var isHealthy: Bool {
        self == .running
    }
}

struct PortMapping: Codable {
    let privatePort: UInt16
    let publicPort: UInt16?
    let type: String
    
    enum CodingKeys: String, CodingKey {
        case privatePort = "PrivatePort"
        case publicPort = "PublicPort"
        case type = "Type"
    }
}

struct ContainerGroup: Identifiable {
    let id: String
    let name: String
    var containers: [DockerContainer]
    var isExpanded: Bool
}
