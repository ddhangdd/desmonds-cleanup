import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var showingQuitAlert = false

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard MoveGuard.shared.active else { return .terminateNow }
        if !showingQuitAlert {
            showingQuitAlert = true
            let alert = NSAlert()
            alert.alertStyle = .informational
            alert.messageText = "Finishing Trash Move"
            alert.informativeText = "Desmond’s Cleanup is moving selected items to the Trash and saving history. Wait a moment for it to finish before quitting."
            alert.addButton(withTitle: "OK")
            alert.window.appearance = NSAppearance(named: .aqua)
            if let window = sender.keyWindow ?? sender.mainWindow ?? sender.windows.first(where: { $0.isVisible }) {
                alert.beginSheetModal(for: window) { [weak self] _ in
                    self?.showingQuitAlert = false
                }
            } else {
                alert.runModal()
                showingQuitAlert = false
            }
        }
        return .terminateCancel
    }
}

@main
struct DesmondCleanupApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var store = Store()
    var body: some Scene {
        Window("Desmond’s Cleanup",id:"main") {
            RootView(store:store).ignoresSafeArea(.container,edges:.top)
        }
        .defaultSize(width:1100,height:720)
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing:.appInfo) {
                Button("About Desmond’s Cleanup") { store.panel = .about }.disabled(store.busy || store.panel != nil)
            }
            CommandGroup(replacing:.appSettings) {
                Button("Scan Settings…") { store.panel = .settings }.keyboardShortcut(",").disabled(store.busy || store.panel != nil)
            }
            CommandGroup(after:.newItem) {
                Button("Scan this Mac") { store.scan() }.keyboardShortcut("r").disabled(store.busy || store.panel != nil)
                Button("Review Selection…") { store.panel = .review }
                    .disabled(store.busy || !store.cleanupAvailable || store.chosen.isEmpty || store.panel != nil)
                Button("History") { store.panel = .history }.keyboardShortcut("y").disabled(store.busy || store.panel != nil)
            }
        }
    }
}
