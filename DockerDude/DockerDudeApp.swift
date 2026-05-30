import SwiftUI

@main
struct DockerDudeApp: App {
    @StateObject private var dockerService = DockerService()
    
    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(dockerService)
        }
    }
}
