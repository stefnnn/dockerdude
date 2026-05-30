import Foundation

class PersistenceService {
    private let expandedStatesKey = "expandedGroups"
    
    func loadExpandedStates() -> [String: Bool] {
        guard let data = UserDefaults.standard.data(forKey: expandedStatesKey),
              let states = try? JSONDecoder().decode([String: Bool].self, from: data) else {
            return [:]
        }
        return states
    }
    
    func saveExpandedStates(_ states: [String: Bool]) {
        if let data = try? JSONEncoder().encode(states) {
            UserDefaults.standard.set(data, forKey: expandedStatesKey)
        }
    }
}
