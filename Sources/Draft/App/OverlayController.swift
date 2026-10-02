import AppKit
import SwiftUI

/// A borderless panel that can take keyboard focus without activating Draft, so the source app stays frontmost.
final class OverlayPanel: NSPanel {
    var onCancel: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func cancelOperation(_ sender: Any?) { onCancel?() }
}

@MainActor final class OverlayController {
    static let width: CGFloat = 420
    private let state: AppState
    private var panel: OverlayPanel?
    private var anchor = CGRect.zero
    private var height: CGFloat = 52
    private var clickMonitor: Any?
    private var appObserver: NSObjectProtocol?
    private var undoTimeout: Task<Void, Never>?

    init(state: AppState) { self.state = state }

    /// Shows the overlay under the selection. `selection` uses Accessibility coordinates (top-left origin).
    func show(selection: CGRect?) {
        anchor = selection.map(Self.cocoaRect) ?? Self.pointerAnchor()
        let panel = makePanel()
        place()
        panel.orderFrontRegardless()
        panel.makeKey()
        startDismissalMonitors()
    }

    /// Shows the Undo confirmation without taking keyboard focus from the source app.
    func showUndo() {
        let panel = makePanel()
        place()
        panel.orderFrontRegardless()
        startDismissalMonitors()
        undoTimeout?.cancel()
        undoTimeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled, let self, self.state.showingUndo else { return }
            self.state.showingUndo = false
            self.hide()
        }
    }

    func hide() {
        undoTimeout?.cancel(); undoTimeout = nil
        stopDismissalMonitors()
        panel?.orderOut(nil)
    }

    private func makePanel() -> OverlayPanel {
        if let panel { return panel }
        let panel = OverlayPanel(contentRect: NSRect(x: 0, y: 0, width: Self.width, height: height), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isFloatingPanel = true
        panel.level = .popUpMenu
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .utilityWindow
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.onCancel = { [weak self] in
            guard let state = self?.state else { return }
            if state.pendingChoice != nil && !state.busy { state.pendingChoice = nil } else { state.dismissOverlay() }
        }
        let hosting = NSHostingView(rootView: OverlayView(state: state) { [weak self] in self?.resize(to: $0) })
        hosting.sizingOptions = []
        panel.contentView = hosting
        self.panel = panel
        return panel
    }

    private func resize(to newHeight: CGFloat) {
        guard newHeight > 0, abs(newHeight - height) > 0.5 else { return }
        height = newHeight
        if panel?.isVisible == true { place() }
    }

    /// Below the selection when there is room, otherwise above it, always inside the visible screen area.
    private func place() {
        guard let panel else { return }
        let screen = NSScreen.screens.first { $0.frame.intersects(anchor.insetBy(dx: -2, dy: -2)) } ?? NSScreen.main
        let area = screen?.visibleFrame ?? panel.frame
        let gap: CGFloat = 8, margin: CGFloat = 8
        let x = min(max(anchor.minX, area.minX + margin), area.maxX - Self.width - margin)
        var y = anchor.minY - gap - height
        if y < area.minY + margin { y = anchor.maxY + gap }
        y = min(max(y, area.minY + margin), area.maxY - height - margin)
        panel.setFrame(NSRect(x: x, y: y, width: Self.width, height: height), display: true)
        panel.invalidateShadow()
    }

    private func startDismissalMonitors() {
        if clickMonitor == nil {
            // Global monitors only see clicks in other apps, so clicks inside the overlay keep it open.
            clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
                MainActor.assumeIsolated { self?.state.dismissOverlay() }
            }
        }
        if appObserver == nil {
            appObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] notification in
                let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                MainActor.assumeIsolated {
                    guard let self, !self.state.replacing, app?.processIdentifier != self.state.selection?.app.processIdentifier else { return }
                    self.state.dismissOverlay()
                }
            }
        }
    }

    private func stopDismissalMonitors() {
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        if let appObserver { NSWorkspace.shared.notificationCenter.removeObserver(appObserver) }
        clickMonitor = nil; appObserver = nil
    }

    private static func cocoaRect(_ rect: CGRect) -> CGRect {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        return CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    private static func pointerAnchor() -> CGRect {
        let mouse = NSEvent.mouseLocation
        return CGRect(x: mouse.x - 12, y: mouse.y - 10, width: 24, height: 20)
    }
}
