import SwiftUI
import AppKit
import Darwin
import DraftCore

@main struct DraftApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    var body: some Scene {
        MenuBarExtra("Draft", systemImage: delegate.state.preferences.paused ? "pencil.slash" : "pencil.line") {
            Button("Use selected text (\(delegate.state.preferences.shortcutLabel))") { delegate.state.captureSelection() }
            Button("Open full editor") { delegate.state.openFullEditor() }
            Divider()
            Picker("Engine", selection: Binding(get: { delegate.state.preferences.provider }, set: { delegate.state.setProvider($0) })) {
                ForEach(Provider.allCases) { Text($0.rawValue).tag($0) }
            }
            if delegate.state.preferences.provider == .local {
                Text("Model: \(delegate.state.local.state.rawValue)")
                if delegate.state.local.state == .off { Button("Load model") { delegate.state.loadLocal() }.disabled(delegate.state.preferences.paused) }
                else { Button("Unload model") { delegate.state.cancel(); delegate.state.local.unload() } }
                if delegate.state.local.memoryMB > 0 { Text("Memory: \(delegate.state.local.memoryMB) MB") }
            }
            Divider()
            Button(delegate.state.preferences.paused ? "Resume Draft" : "Pause Draft") { delegate.state.pause() }
            Button("Settings…") { delegate.showSettings() }.keyboardShortcut(",")
            Button("Quit Draft") { NSApp.terminate(nil) }.keyboardShortcut("q")
        }
    }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let state = AppState()
    private lazy var overlay = OverlayController(state: state)
    private var editor: NSPanel?
    private var settings: NSWindow?
    private var terminationSignal: DispatchSourceSignal?
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        signal(SIGTERM, SIG_IGN)
        let signalSource = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        signalSource.setEventHandler { NSApp.terminate(nil) }
        signalSource.resume(); terminationSignal = signalSource
        NSApp.servicesProvider = self
        NSUpdateDynamicServices()
        state.openEditor = { [weak self] in self?.showEditor() }
        state.closeEditor = { [weak self] in self?.editor?.orderOut(nil) }
        state.openSettings = { [weak self] in self?.overlay.hide(); self?.showSettings() }
        state.showOverlay = { [weak self] in self?.overlay.show(selection: $0) }
        state.showUndoOverlay = { [weak self] in self?.overlay.showUndo() }
        state.hideOverlay = { [weak self] in self?.overlay.hide() }
        state.configure()
        if !UserDefaults.standard.bool(forKey: "hasOpenedDraft") || ProcessInfo.processInfo.arguments.contains("--show-editor") {
            showEditor(); UserDefaults.standard.set(true, forKey: "hasOpenedDraft")
        }
    }
    func showEditor() {
        state.surface = .editor
        overlay.hide(); settings?.orderOut(nil)
        if editor == nil {
            // macOS may refuse to activate Draft while another app is in front. A non-activating panel still
            // receives keyboard focus, so the editor is usable immediately from the bubble or the menu bar.
            let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 680, height: 590), styleMask: [.titled, .closable, .resizable, .fullSizeContentView, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.becomesKeyOnlyIfNeeded = false
            panel.title = "Draft"; panel.titleVisibility = .hidden; panel.titlebarAppearsTransparent = true
            panel.isOpaque = false; panel.backgroundColor = .clear; panel.isMovableByWindowBackground = true
            panel.isReleasedWhenClosed = false; panel.hidesOnDeactivate = false
            panel.level = .floating; panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
            panel.contentView = NSHostingView(rootView: EditorView(state: state))
            panel.contentMinSize = NSSize(width: 620, height: 570)
            panel.delegate = self
            editor = panel
        }
        if let editor, !editor.isVisible {
            let mouse = NSEvent.mouseLocation
            if let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main {
                let area = screen.visibleFrame, size = editor.frame.size
                editor.setFrameOrigin(NSPoint(x: area.midX - size.width / 2, y: area.midY - size.height / 2))
            }
        }
        NSApp.activate(ignoringOtherApps: true); editor?.makeKeyAndOrderFront(nil)
    }
    func showSettings() {
        if settings == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 652, height: 592), styleMask: [.titled, .closable], backing: .buffered, defer: false)
            window.title = "Draft Settings"; window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: SettingsView(state: state)); window.center(); settings = window
        }
        editor?.orderOut(nil)
        NSApp.activate(ignoringOtherApps: true); settings?.makeKeyAndOrderFront(nil)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func windowWillUseStandardFrame(_ window: NSWindow, defaultFrame newFrame: NSRect) -> NSRect {
        guard window === editor else { return newFrame }
        let width = min(newFrame.width, 980), height = min(newFrame.height, 760)
        return NSRect(x: newFrame.midX - width / 2, y: newFrame.midY - height / 2, width: width, height: height)
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { showEditor(); return true }
    func applicationWillTerminate(_ notification: Notification) { state.stopAll() }
    @objc func editText(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        guard let text = pasteboard.string(forType: .string), !text.isEmpty else { error.pointee = "Select some text first."; return }
        let action = WritingAction(rawValue: userData ?? "") ?? .grammar
        state.receiveService(text: text, action: action)
    }
}
