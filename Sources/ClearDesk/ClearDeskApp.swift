import SwiftUI

@main
struct ClearDeskApp: App {
    @State private var desk = DeskModel()
    @State private var showHistory = false

    var body: some Scene {
        Window("Clear Desk", id: "desk") {
            DeskView(desk: desk, showHistory: $showHistory)
                .frame(minWidth: 860, minHeight: 620)
        }
        .defaultSize(width: 1100, height: 750)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Choose Folder…", action: desk.chooseFolder)
                    .keyboardShortcut("o")
                    .disabled(desk.work != nil)
                Button("Try Demo") { Task { await desk.tryDemo() } }
                    .disabled(desk.work != nil)
                Button("Rescan Folder") { Task { await desk.rescan() } }
                    .keyboardShortcut("r")
                    .disabled(desk.root == nil || desk.work != nil)
            }
            CommandMenu("Cleanup") {
                Button("Action History") { showHistory = true }
                    .keyboardShortcut("h", modifiers: [.command, .shift])
            }
        }
    }
}
