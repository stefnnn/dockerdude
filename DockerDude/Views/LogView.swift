import SwiftUI

struct LogView: View {
    @EnvironmentObject var dockerService: DockerService
    @State private var searchText = ""
    @State private var currentMatchIndex = 0
    @State private var matchingLines: [Int] = []
    @State private var scrollProxy: ScrollViewProxy?
    @AppStorage("logWrapEnabled") private var wrapEnabled = false
    @AppStorage("logTimestampsEnabled") private var timestampsEnabled = false
    @AppStorage("logLevelFilter") private var logLevelFilter = "All"
    @State private var lastContainerID: String?
    
    var body: some View {
        VStack(spacing: 0) {
            if !dockerService.isConnected {
                VStack {
                    Spacer()
                    Text("Docker currently not running")
                        .font(.system(size: 16))
                        .foregroundColor(.secondary)
                    Spacer()
                }
            } else if dockerService.selectedContainer == nil {
                VStack {
                    Spacer()
                    Text("Select a container to view logs")
                        .font(.system(size: 16))
                        .foregroundColor(.secondary)
                    Spacer()
                }
            } else {
                searchToolbar
                
                Divider()
                
                logContent
            }
        }
        .onChange(of: dockerService.selectedContainer?.id) { newID in
            if newID != lastContainerID {
                lastContainerID = newID
                scrollToBottom()
            }
        }
    }
    
    private var searchToolbar: some View {
        HStack(spacing: 8) {
            HStack {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(.secondary)
                
                TextField("Search logs...", text: $searchText)
                    .textFieldStyle(PlainTextFieldStyle())
                    .onSubmit {
                        performSearch()
                    }
                
                if !searchText.isEmpty {
                    Button(action: { searchText = ""; matchingLines = [] }) {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.secondary)
                    }
                    .buttonStyle(PlainButtonStyle())
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color(nsColor: .controlBackgroundColor))
            .cornerRadius(6)
            
            Picker("", selection: $logLevelFilter) {
                Text("All").tag("All")
                Text("E").tag("Error")
                Text("W").tag("Warning")
                Text("I").tag("Info")
                Text("D").tag("Debug")
            }
            .pickerStyle(.segmented)
            .frame(width: 240)
            
            if !matchingLines.isEmpty {
                Text("\(currentMatchIndex + 1)/\(matchingLines.count)")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                
                Button(action: navigatePrevious) {
                    Image(systemName: "chevron.up")
                }
                .buttonStyle(PlainButtonStyle())
                .disabled(matchingLines.isEmpty)
                
                Button(action: navigateNext) {
                    Image(systemName: "chevron.down")
                }
                .buttonStyle(PlainButtonStyle())
                .disabled(matchingLines.isEmpty)
            }
            
            Spacer()
            
            Button(action: { wrapEnabled.toggle() }) {
                Image(systemName: "text.word.spacing")
                    .foregroundColor(wrapEnabled ? .accentColor : .secondary)
            }
            .buttonStyle(PlainButtonStyle())
            .help("Toggle line wrapping")
            
            Button(action: { timestampsEnabled.toggle() }) {
                Image(systemName: "clock")
                    .foregroundColor(timestampsEnabled ? .accentColor : .secondary)
            }
            .buttonStyle(PlainButtonStyle())
            .help("Toggle timestamps")
        }
        .padding(8)
    }
    
    private var logContent: some View {
        GeometryReader { geometry in
            HStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView(wrapEnabled ? [.vertical] : [.horizontal, .vertical]) {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(filteredLogs.enumerated()), id: \.offset) { index, line in
                                LogLineView(
                                    line: line,
                                    index: index,
                                    isMatched: matchingLines.contains(index),
                                    isCurrentMatch: matchingLines.isEmpty ? false : matchingLines[currentMatchIndex] == index,
                                    wrapEnabled: wrapEnabled,
                                    showTimestamps: timestampsEnabled,
                                    viewportWidth: geometry.size.width
                                )
                                .id(index)
                            }
                        }
                        .frame(width: geometry.size.width, alignment: .leading)
                        .padding(.vertical, 8)
                    }
                    .onChange(of: matchingLines) { _ in
                        if !matchingLines.isEmpty {
                            withAnimation {
                                proxy.scrollTo(matchingLines[currentMatchIndex], anchor: .center)
                            }
                        }
                    }
                    .onAppear {
                        scrollProxy = proxy
                    }
                }
                
                if !matchingLines.isEmpty {
                    SearchIndicatorView(
                        totalLines: filteredLogs.count,
                        matchingLines: matchingLines,
                        currentMatch: currentMatchIndex,
                        height: geometry.size.height
                    )
                    .frame(width: 8)
                }
            }
        }
        .background(Color(nsColor: .textBackgroundColor))
    }
    
    private var filteredLogs: [String] {
        guard logLevelFilter != "All" else { return dockerService.logs }
        
        let patterns: [String]
        switch logLevelFilter {
        case "Error":
            patterns = ["\\bERROR\\b", "\\bFATAL\\b", "\\bCRITICAL\\b"]
        case "Warning":
            patterns = ["\\bWARN\\b", "\\bWARNING\\b"]
        case "Info":
            patterns = ["\\bINFO\\b"]
        case "Debug":
            patterns = ["\\bDEBUG\\b", "\\bTRACE\\b"]
        default:
            return dockerService.logs
        }
        
        guard let regex = try? NSRegularExpression(pattern: patterns.joined(separator: "|"), options: .caseInsensitive) else {
            return dockerService.logs
        }
        
        return dockerService.logs.filter { line in
            let range = NSRange(line.startIndex..., in: line)
            return regex.firstMatch(in: line, options: [], range: range) != nil
        }
    }
    
    private func scrollToBottom() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            if let last = filteredLogs.indices.last {
                scrollProxy?.scrollTo(last, anchor: .bottom)
            }
        }
    }
    
    private func performSearch() {
        guard !searchText.isEmpty else {
            matchingLines = []
            return
        }
        
        var matches: [Int] = []
        for (index, line) in filteredLogs.enumerated() {
            if line.localizedCaseInsensitiveContains(searchText) {
                matches.append(index)
            }
        }
        
        matchingLines = matches
        if !matches.isEmpty {
            currentMatchIndex = matches.count - 1
        } else {
            currentMatchIndex = 0
        }
    }
    
    private func navigatePrevious() {
        guard !matchingLines.isEmpty else { return }
        currentMatchIndex = (currentMatchIndex - 1 + matchingLines.count) % matchingLines.count
    }
    
    private func navigateNext() {
        guard !matchingLines.isEmpty else { return }
        currentMatchIndex = (currentMatchIndex + 1) % matchingLines.count
    }
}

struct LogLineView: View {
    let line: String
    let index: Int
    let isMatched: Bool
    let isCurrentMatch: Bool
    let wrapEnabled: Bool
    let showTimestamps: Bool
    let viewportWidth: CGFloat
    
    var body: some View {
        Text(displayLine)
            .font(.system(size: 11, design: .monospaced))
            .foregroundColor(.primary)
            .textSelection(.enabled)
            .lineLimit(wrapEnabled ? nil : 1)
            .fixedSize(horizontal: !wrapEnabled, vertical: true)
            .frame(maxWidth: wrapEnabled ? max(0, viewportWidth - 24) : nil, alignment: .leading)
            .padding(.vertical, 1)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(backgroundColor)
    }
    
    private var displayLine: String {
        if showTimestamps {
            return line
        } else {
            return stripTimestamp()
        }
    }
    
    private func stripTimestamp() -> String {
        let pattern = #"\[?\d{4}-\d{2}-\d{2}[T ]\d{2}:\d{2}:\d{2}(?:[.,]\d+)?(?:Z|[+-]\d{2}:?\d{2})?\]?(?:\s+(?:UTC|GMT)(?:\s+\[\d+\])?)?(?:\s+\[\d+\])?\s*"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return line
        }
        let range = NSRange(line.startIndex..., in: line)
        return regex.stringByReplacingMatches(in: line, range: range, withTemplate: "")
    }
    
    private var backgroundColor: Color {
        if isCurrentMatch {
            return Color.yellow.opacity(0.4)
        } else if isMatched {
            return Color.yellow.opacity(0.2)
        }
        return Color.clear
    }
}

struct SearchIndicatorView: View {
    let totalLines: Int
    let matchingLines: [Int]
    let currentMatch: Int
    let height: CGFloat
    
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .top) {
                Rectangle()
                    .fill(Color.secondary.opacity(0.1))
                
                ForEach(matchingLines, id: \.self) { lineIndex in
                    let position = CGFloat(lineIndex) / CGFloat(max(totalLines, 1)) * geo.size.height
                    Rectangle()
                        .fill(matchingLines[currentMatch] == lineIndex ? Color.yellow : Color.yellow.opacity(0.6))
                        .frame(height: 3)
                        .offset(y: position)
                }
            }
        }
    }
}
