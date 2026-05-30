import SwiftUI

struct ContainerListView: View {
    @EnvironmentObject var dockerService: DockerService
    
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(dockerService.containerGroups) { group in
                    ContainerGroupView(group: group)
                }
            }
            .padding(.vertical, 8)
        }
        .background(Color(nsColor: .controlBackgroundColor))
    }
}

struct ContainerGroupView: View {
    @EnvironmentObject var dockerService: DockerService
    let group: ContainerGroup
    
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: {
                dockerService.toggleGroup(group.id)
            }) {
                HStack {
                    Image(systemName: group.isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                    
                    Text(group.name)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.primary)
                    
                    Spacer()
                    
                    Text("\(group.containers.count)")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.secondary.opacity(0.2))
                        .cornerRadius(4)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
            .buttonStyle(PlainButtonStyle())
            
            if group.isExpanded {
                ForEach(Array(group.containers.enumerated()), id: \.element.id) { index, container in
                    ContainerRowView(container: container)
                    
                    if index < group.containers.count - 1 {
                        Divider()
                            .padding(.leading, 20)
                    }
                }
            }
        }
    }
}

struct ContainerRowView: View {
    @EnvironmentObject var dockerService: DockerService
    let container: DockerContainer
    @State private var isHovered = false
    @State private var showDeleteConfirmation = false
    
    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(statusColor)
                .frame(width: 8, height: 8)
            
            Text(container.displayName)
                .font(.system(size: 12))
                .foregroundColor(.primary)
                .lineLimit(1)
            
            Spacer()
            
            if let port = container.primaryPort {
                Text(port)
                    .font(.system(size: 11))
                    .foregroundColor(.gray)
            }
            
            if isHovered {
                HStack(spacing: 4) {
                    Button(action: {
                        dockerService.restartContainer(container)
                    }) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11))
                    }
                    .buttonStyle(PlainButtonStyle())
                    .foregroundColor(.secondary)
                    
                    Button(action: {
                        dockerService.stopContainer(container)
                    }) {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 11))
                    }
                    .buttonStyle(PlainButtonStyle())
                    .foregroundColor(.secondary)
                    
                    Button(action: {
                        showDeleteConfirmation = true
                    }) {
                        Image(systemName: "trash")
                            .font(.system(size: 11))
                    }
                    .buttonStyle(PlainButtonStyle())
                    .foregroundColor(.red)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .background(backgroundColor)
        .contentShape(Rectangle())
        .onHover { hovering in
            isHovered = hovering
        }
        .onTapGesture {
            dockerService.selectedContainer = container
        }
        .alert("Delete Container", isPresented: $showDeleteConfirmation) {
            Button("Delete Container", role: .destructive) {
                dockerService.deleteContainer(container, removeVolumes: false)
            }
            Button("Container + Volume", role: .destructive) {
                dockerService.deleteContainer(container, removeVolumes: true)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Are you sure you want to delete \(container.name)?")
        }
    }
    
    private var statusColor: Color {
        switch container.status {
        case .running:
            return .green
        case .exited, .dead:
            return .red
        case .paused:
            return .orange
        case .restarting:
            return .yellow
        default:
            return .gray
        }
    }
    
    private var backgroundColor: Color {
        if dockerService.selectedContainer?.id == container.id {
            return Color.accentColor.opacity(0.2)
        } else if isHovered {
            return Color.secondary.opacity(0.1)
        }
        return Color.clear
    }
}
