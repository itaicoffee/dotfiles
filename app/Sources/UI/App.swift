import AppKit
import SwiftUI

struct DotfilesApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @StateObject private var store = Store()

    var body: some Scene {
        Window("Dotfiles", id: "main") {
            RootView().environmentObject(store).onAppear { delegate.store = store }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1020, height: 740)
        .commands { AppCommands(store: store) }
    }
}

struct AppCommands: Commands {
    @ObservedObject var store: Store

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button(store.pane.addLabel ?? "New") { store.addItem() }.keyboardShortcut("n").disabled(store.pane.addLabel == nil)
        }
        CommandGroup(replacing: .saveItem) {
            Button("Save") {
                if store.showingSource { NotificationCenter.default.post(name: .saveSource, object: nil) } else { store.closeEditor() }
            }.keyboardShortcut("s")
        }
        // Text being typed has its own undo; otherwise undo the last change to a file.
        CommandGroup(replacing: .undoRedo) {
            Button("Undo") { if let u = typingUndo, u.canUndo { u.undo() } else { store.undo() } }.keyboardShortcut("z")
            Button("Redo") { if let u = typingUndo, u.canRedo { u.redo() } else { store.redo() } }.keyboardShortcut("z", modifiers: [.command, .shift])
        }
        CommandGroup(after: .textEditing) {
            Button("Quick Find") { store.findSeed = ""; store.finding.toggle() }.keyboardShortcut("f")
        }
        CommandGroup(before: .sidebar) {
            Button(store.showingSource ? "Show Settings" : "Show Source") { store.toggleSource() }.keyboardShortcut("e").disabled(store.pane.file == nil)
            Divider()
            ForEach(Array(Pane.allCases.enumerated()), id: \.element) { i, p in
                Button(p.title) { store.go(p) }.keyboardShortcut(KeyEquivalent(Character("\((i + 1) % 10)")))
            }
            Divider()
        }
        CommandGroup(after: .appSettings) {
            Button("Choose Dotfiles Folder…") { store.chooseRepo() }
            Button("Show in Finder") { if let r = store.root { NSWorkspace.shared.open(r) } }
        }
        CommandGroup(replacing: .help) {}
    }

    private var typingUndo: UndoManager? { (NSApp.keyWindow?.firstResponder as? NSTextView)?.undoManager }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var store: Store?
    private var monitor: Any?

    func applicationWillFinishLaunching(_ n: Notification) {
        // Commands are typed here, so macOS must not turn quotes and dashes into typography.
        for key in ["NSAutomaticQuoteSubstitutionEnabled", "NSAutomaticDashSubstitutionEnabled", "NSAutomaticTextReplacementEnabled",
                    "NSAutomaticSpellingCorrectionEnabled", "NSAutomaticPeriodSubstitutionEnabled", "NSAutomaticCapitalizationEnabled"] {
            UserDefaults.standard.set(false, forKey: key)
        }
        NSWindow.allowsAutomaticWindowTabbing = false
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in self?.handle(e) == true ? nil : e }
    }

    func applicationDidBecomeActive(_ n: Notification) { store?.refresh() }
    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { true }
    func applicationShouldTerminate(_ app: NSApplication) -> NSApplication.TerminateReply {
        store?.closeEditor(discardingInvalid: true)
        return .terminateNow
    }

    /// Keys that work when nothing is being typed.
    private func handle(_ e: NSEvent) -> Bool {
        guard let store, store.root != nil, !store.finding, !Recorder.isActive, NSApp.keyWindow?.isSheet == false,
              NSApp.keyWindow?.styleMask.contains(.titled) == true else { return false }
        let mods = e.modifierFlags.intersection([.command, .option, .control])
        let typing = NSApp.keyWindow?.firstResponder is NSTextView
        if e.keyCode == 53, mods.isEmpty, store.openItem != nil { store.closeEditor(discardingInvalid: true); return true }
        guard !typing, mods.isEmpty else { return false }
        switch e.keyCode {
        case 125: store.moveHighlight(1); return true
        case 126: store.moveHighlight(-1); return true
        case 36, 49:
            guard let h = store.highlighted, store.openItem == nil, store.rows.contains(h), store.pane != .changes else { return false }
            store.open(h); return true
        case 51, 117:
            guard let h = store.highlighted, store.openItem == nil, store.rows.contains(h) else { return false }
            store.delete(h); return true
        default:
            guard let c = e.characters, c.count == 1, c.first!.isLetter || c.first!.isNumber, store.openItem == nil else { return false }
            store.findSeed = c
            store.finding = true
            return true
        }
    }
}
