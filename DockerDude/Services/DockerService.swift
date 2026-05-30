import Foundation
import Combine

class DockerService: ObservableObject {
    @Published var containers: [DockerContainer] = []
    @Published var containerGroups: [ContainerGroup] = []
    @Published var selectedContainer: DockerContainer? {
        didSet {
            if selectedContainer?.id != oldValue?.id {
                logs = []
                fetchLogs()
            }
        }
    }
    @Published var logs: [String] = []
    @Published var isConnected = false
    
    private var containerTimer: Timer?
    private var logTimer: Timer?
    private let persistenceService = PersistenceService()
    private let socketClient = UnixSocketClient(socketPath: AppConstants.dockerSocketPath)
    
    init() {
        startMonitoring()
    }
    
    deinit {
        stopMonitoring()
    }
    
    func startMonitoring() {
        fetchContainers()
        
        containerTimer = Timer.scheduledTimer(withTimeInterval: AppConstants.containerRefreshInterval, repeats: true) { [weak self] _ in
            self?.fetchContainers()
        }
        
        logTimer = Timer.scheduledTimer(withTimeInterval: AppConstants.logRefreshInterval, repeats: true) { [weak self] _ in
            self?.fetchLogs()
        }
    }
    
    func stopMonitoring() {
        containerTimer?.invalidate()
        logTimer?.invalidate()
    }
    
    func fetchContainers() {
        socketClient.request(method: "GET", path: "/containers/json?all=true") { [weak self] data, error in
            guard let data = data, error == nil else {
                DispatchQueue.main.async {
                    self?.isConnected = false
                }
                return
            }
            
            do {
                let containers = try JSONDecoder().decode([ContainerResponse].self, from: data)
                let mappedContainers = containers.map { $0.toDockerContainer() }
                
                DispatchQueue.main.async {
                    self?.isConnected = true
                    self?.containers = mappedContainers
                    self?.updateGroups()
                }
            } catch {
                print("Failed to decode containers: \(error)")
                DispatchQueue.main.async {
                    self?.isConnected = false
                }
            }
        }
    }
    
    private func updateGroups() {
        var groups: [String: [DockerContainer]] = [:]
        var standalone: [DockerContainer] = []
        
        for container in containers {
            if let project = container.composeProject {
                if groups[project] == nil {
                    groups[project] = []
                }
                groups[project]?.append(container)
            } else {
                standalone.append(container)
            }
        }
        
        let expandedStates = persistenceService.loadExpandedStates()
        
        var newGroups = groups.map { (key, value) in
            ContainerGroup(
                id: key,
                name: key,
                containers: value.sorted { $0.name < $1.name },
                isExpanded: expandedStates[key] ?? true
            )
        }.sorted { $0.name < $1.name }
        
        if !standalone.isEmpty {
            newGroups.append(ContainerGroup(
                id: "standalone",
                name: "Standalone",
                containers: standalone.sorted { $0.name < $1.name },
                isExpanded: expandedStates["standalone"] ?? true
            ))
        }
        
        containerGroups = newGroups
    }
    
    func toggleGroup(_ groupId: String) {
        if let index = containerGroups.firstIndex(where: { $0.id == groupId }) {
            containerGroups[index].isExpanded.toggle()
            persistenceService.saveExpandedStates(
                Dictionary(uniqueKeysWithValues: containerGroups.map { ($0.id, $0.isExpanded) })
            )
        }
    }
    
    func fetchLogs() {
        guard let container = selectedContainer else {
            DispatchQueue.main.async {
                if !self.logs.isEmpty {
                    self.logs = []
                }
            }
            return
        }
        
        let containerID = container.id
        socketClient.request(method: "GET", path: "/containers/\(container.id)/logs?stdout=true&stderr=true&tail=\(AppConstants.maxLogLines)") { [weak self] data, error in
            guard let self = self, self.selectedContainer?.id == containerID else { return }
            guard let data = data, error == nil else { return }
            
            let lines = Self.parseDockerLogStream(data: data)
            let trimmedLines = Array(lines.suffix(AppConstants.maxLogLines))
            
            DispatchQueue.main.async {
                if self.logs != trimmedLines {
                    self.logs = trimmedLines
                }
            }
        }
    }
    
    func restartContainer(_ container: DockerContainer) {
        socketClient.request(method: "POST", path: "/containers/\(container.id)/restart") { [weak self] _, _ in
            self?.fetchContainers()
        }
    }
    
    func stopContainer(_ container: DockerContainer) {
        socketClient.request(method: "POST", path: "/containers/\(container.id)/stop") { [weak self] _, _ in
            self?.fetchContainers()
        }
    }
    
    func deleteContainer(_ container: DockerContainer, removeVolumes: Bool) {
        let vParam = removeVolumes ? "true" : "false"
        socketClient.request(method: "DELETE", path: "/containers/\(container.id)?v=\(vParam)") { [weak self] _, _ in
            self?.fetchContainers()
        }
    }
    
    static func parseDockerLogStream(data: Data) -> [String] {
        guard !data.isEmpty else { return [] }
        
        let first = data[data.startIndex]
        guard first == 0 || first == 1 || first == 2 else {
            if let text = String(data: data, encoding: .utf8) {
                return text.components(separatedBy: .newlines).filter { !$0.isEmpty }
            }
            return []
        }
        
        var lines: [String] = []
        var offset = 0
        
        while offset + 8 <= data.count {
            let headerIdx = data.index(data.startIndex, offsetBy: offset)
            let streamType = data[headerIdx]
            
            guard streamType == 0 || streamType == 1 || streamType == 2 else {
                let remaining = data[data.index(data.startIndex, offsetBy: offset)...]
                if let text = String(data: remaining, encoding: .utf8) {
                    lines.append(contentsOf: text.components(separatedBy: .newlines).filter { !$0.isEmpty })
                }
                break
            }
            
            let sizeIdx = data.index(headerIdx, offsetBy: 4)
            let b0 = data[sizeIdx]
            let b1 = data[data.index(sizeIdx, offsetBy: 1)]
            let b2 = data[data.index(sizeIdx, offsetBy: 2)]
            let b3 = data[data.index(sizeIdx, offsetBy: 3)]
            let frameSize = Int(b0) << 24 | Int(b1) << 16 | Int(b2) << 8 | Int(b3)
            
            guard frameSize > 0 else {
                offset += 8
                continue
            }
            
            let frameStart = offset + 8
            let frameEnd = min(frameStart + frameSize, data.count)
            
            if frameStart < frameEnd {
                let frameData = data[data.index(data.startIndex, offsetBy: frameStart)..<data.index(data.startIndex, offsetBy: frameEnd)]
                if let text = String(data: frameData, encoding: .utf8) {
                    let trimmed = text.trimmingCharacters(in: .newlines)
                    if !trimmed.isEmpty {
                        lines.append(trimmed)
                    }
                }
            }
            
            offset = frameEnd
        }
        
        return lines
    }
}

struct ContainerResponse: Codable {
    let id: String
    let names: [String]
    let image: String
    let state: String
    let status: String
    let ports: [PortMapping]
    let labels: [String: String]
    
    enum CodingKeys: String, CodingKey {
        case id = "Id"
        case names = "Names"
        case image = "Image"
        case state = "State"
        case status = "Status"
        case ports = "Ports"
        case labels = "Labels"
    }
    
    func toDockerContainer() -> DockerContainer {
        let name = names.first?.replacingOccurrences(of: "/", with: "") ?? "unknown"
        let composeProject = labels["com.docker.compose.project"]
        let composeService = labels["com.docker.compose.service"]
        
        let statusEnum: ContainerStatus
        switch state.lowercased() {
        case "running": statusEnum = .running
        case "exited": statusEnum = .exited
        case "paused": statusEnum = .paused
        case "restarting": statusEnum = .restarting
        case "dead": statusEnum = .dead
        case "created": statusEnum = .created
        case "removing": statusEnum = .removing
        default: statusEnum = .unknown
        }
        
        return DockerContainer(
            id: id,
            name: name,
            status: statusEnum,
            state: status,
            ports: ports,
            composeProject: composeProject,
            composeService: composeService,
            image: image
        )
    }
}
