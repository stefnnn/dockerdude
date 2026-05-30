import Foundation

enum AppConstants {
    static let maxLogLines = 5000
    static let containerNameMaxLength = 40
    static let logRefreshInterval: TimeInterval = 1.0
    static let containerRefreshInterval: TimeInterval = 2.0
    static let dockerSocketPath = "/var/run/docker.sock"
}
