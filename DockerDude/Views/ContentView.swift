import SwiftUI
import AppKit

struct ContentView: View {
    @EnvironmentObject var dockerService: DockerService
    @AppStorage("sidebarWidthPct") private var sidebarPct: Double = 0.25
    @AppStorage("windowFrame") private var savedWindowFrame: String = ""
    @State private var window: NSWindow?
    @State private var isDragging = false
    
    var body: some View {
        GeometryReader { geo in
            let sidebarWidth = max(200, min(600, geo.size.width * sidebarPct))
            
            HStack(spacing: 0) {
                ContainerListView()
                    .frame(width: sidebarWidth)
                
                Divider()
                
                Rectangle()
                    .fill(Color.clear)
                    .frame(width: 6)
                    .contentShape(Rectangle())
                    .onHover { hovering in
                        if hovering { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
                    }
                    .gesture(
                        DragGesture()
                            .onChanged { value in
                                isDragging = true
                                let newPct = value.location.x / geo.size.width
                                sidebarPct = max(200 / geo.size.width, min(600 / geo.size.width, newPct))
                            }
                            .onEnded { _ in isDragging = false }
                    )
                
                LogView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .background(WindowAccessor(window: $window))
        .onAppear { restoreWindowFrame() }
        .onDisappear { saveWindowFrame() }
    }
    
    private func saveWindowFrame() {
        guard let window = window else { return }
        savedWindowFrame = NSStringFromRect(window.frame)
    }
    
    private func restoreWindowFrame() {
        guard !savedWindowFrame.isEmpty else { return }
        let frame = NSRectFromString(savedWindowFrame)
        guard frame.width > 0, frame.height > 0 else { return }
        
        let isVisible = NSScreen.screens.contains { screen in
            screen.visibleFrame.intersects(frame)
        }
        guard isVisible else { return }
        
        window?.setFrame(frame, display: true)
    }
}

private struct WindowAccessor: NSViewRepresentable {
    @Binding var window: NSWindow?
    
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { self.window = view.window }
        return view
    }
    
    func updateNSView(_ nsView: NSView, context: Context) {
        if window == nil { window = nsView.window }
    }
}
