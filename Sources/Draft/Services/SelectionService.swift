import AppKit
import ApplicationServices
import DraftCore

struct TextSelection {
    enum Method { case accessibility, clipboard }
    let app: NSRunningApplication
    let text: String
    let method: Method
    let element: AXUIElement?
    let range: CFRange?
    let wholeValue: String?
    /// Screen rectangle of the selection in Accessibility coordinates (top-left origin), when the app reports it.
    var bounds: CGRect? = nil
}

@MainActor final class SelectionService {
    private var lastExternalApp: NSRunningApplication?
    private var activationObserver: NSObjectProtocol?
    private let ownPID = ProcessInfo.processInfo.processIdentifier
    private static let keyC: CGKeyCode = 8, keyV: CGKeyCode = 9, keyZ: CGKeyCode = 6
    private static let transientType = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")

    func observeAppFocus() {
        lastExternalApp = NSWorkspace.shared.frontmostApplication
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] notification in
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
            MainActor.assumeIsolated { self?.lastExternalApp = app }
        }
    }
    var trusted: Bool { AXIsProcessTrusted() }
    func requestAccess() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    private func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value
    }
    private func focused(_ app: NSRunningApplication) -> AXUIElement? {
        guard let value = attribute(AXUIElementCreateApplication(app.processIdentifier), kAXFocusedUIElementAttribute), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }
    private func selectedRange(_ element: AXUIElement) -> CFRange? {
        guard let value = attribute(element, kAXSelectedTextRangeAttribute), CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var range = CFRange()
        guard AXValueGetValue(value as! AXValue, .cfRange, &range) else { return nil }
        return range
    }
    private func bounds(of range: CFRange, in element: AXUIElement) -> CGRect? {
        var range = range
        guard let parameter = AXValueCreate(.cfRange, &range) else { return nil }
        var value: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(element, kAXBoundsForRangeParameterizedAttribute as CFString, parameter, &value) == .success,
              let value, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var rect = CGRect.zero
        guard AXValueGetValue(value as! AXValue, .cgRect, &rect), rect.width > 0 || rect.height > 0 else { return nil }
        return rect
    }
    private func isFrontmost(_ app: NSRunningApplication) -> Bool {
        NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier
    }

    /// Reads the selection in the frontmost app, or in the last external app when Draft itself is in front.
    /// The clipboard fallback runs only when the source app is already frontmost, so Draft never steals focus to copy.
    func capture(allowClipboard: Bool = true) async throws -> TextSelection {
        guard trusted else { throw WritingError.message("Allow Accessibility in Settings to read selected text. You can also paste text here.") }
        let frontmost = NSWorkspace.shared.frontmostApplication
        let hostIsFrontmost = frontmost.map { $0.processIdentifier != ownPID } ?? false
        guard let app = hostIsFrontmost ? frontmost : lastExternalApp, app.processIdentifier != ownPID, !app.isTerminated else {
            throw WritingError.message("Select text in another app, then press the shortcut. You can also paste text here.")
        }
        // Electron apps build their accessibility tree only after an assistive client asks for it. Other apps ignore this attribute.
        AXUIElementSetAttributeValue(AXUIElementCreateApplication(app.processIdentifier), "AXManualAccessibility" as CFString, kCFBooleanTrue)
        let element = focused(app)
        if let element, attribute(element, kAXSubroleAttribute) as? String == kAXSecureTextFieldSubrole {
            throw WritingError.message("Draft does not read password fields.")
        }
        if let element, let text = attribute(element, kAXSelectedTextAttribute) as? String, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let range = selectedRange(element)
            return TextSelection(app: app, text: text, method: .accessibility, element: element, range: range, wholeValue: attribute(element, kAXValueAttribute) as? String, bounds: range.flatMap { bounds(of: $0, in: element) })
        }
        guard allowClipboard, hostIsFrontmost else {
            throw WritingError.message("This app did not share a text selection. Copy the text and paste it into Draft.")
        }
        guard let text = try await copySelection(from: app), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw WritingError.message("No selected text was found. Select text and try again, or paste it into Draft.")
        }
        return TextSelection(app: app, text: text, method: .clipboard, element: nil, range: nil, wholeValue: nil)
    }

    /// Wraps text received through macOS Services so Replace can validate it later by copying the selection again.
    func serviceSelection(text: String) -> TextSelection? {
        guard trusted, let app = NSWorkspace.shared.frontmostApplication ?? lastExternalApp, app.processIdentifier != ownPID else { return nil }
        return TextSelection(app: app, text: text, method: .clipboard, element: nil, range: nil, wholeValue: nil)
    }

    /// Returns false when Accessibility shows the field unchanged after pasting, and nil when the app does not report its value.
    @discardableResult
    func replace(_ selection: TextSelection, with text: String) async throws -> Bool? {
        guard trusted, !selection.app.isTerminated else { throw WritingError.message("The source app is unavailable. Copy the result instead.") }
        NSApp.yieldActivation(to: selection.app)
        selection.app.activate()
        var attempts = 0
        while !isFrontmost(selection.app), attempts < 40 { try await Task.sleep(for: .milliseconds(25)); attempts += 1 }
        guard isFrontmost(selection.app) else {
            throw WritingError.message("Draft could not return to \(selection.app.localizedName ?? "the source app"). Copy the result instead.")
        }
        // Give the host editor time to restore focus and selection after activation.
        try await Task.sleep(for: .milliseconds(120))
        await waitForModifierRelease()
        switch selection.method {
        case .accessibility: try validateAccessibilitySelection(selection)
        case .clipboard:
            guard try await copySelection(from: selection.app) == selection.text else {
                throw WritingError.message("The original selection changed. Select it again or copy the result.")
            }
        }
        // Paste preserves the target editor's undo stack and rich-text behavior.
        let pasteboard = NSPasteboard.general
        let saved = snapshot(pasteboard)
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        pasteboard.setData(Data(), forType: Self.transientType)
        let changeCount = pasteboard.changeCount
        guard isFrontmost(selection.app), postCommand(Self.keyV) else {
            restore(saved, to: pasteboard)
            throw WritingError.message("Could not paste the result. Use Copy instead.")
        }
        var confirmed: Bool?
        for _ in 0..<6 {
            try? await Task.sleep(for: .milliseconds(100))
            confirmed = pasteApplied(selection, text: text)
            if confirmed != false { break }
        }
        if confirmed == nil { try? await Task.sleep(for: .milliseconds(300)) }
        if pasteboard.changeCount == changeCount { restore(saved, to: pasteboard) }
        return confirmed
    }

    private func pasteApplied(_ selection: TextSelection, text: String) -> Bool? {
        guard selection.method == .accessibility, let before = selection.wholeValue,
              let element = focused(selection.app), let now = attribute(element, kAXValueAttribute) as? String else { return nil }
        return now != before && now.contains(text.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// Undoes Draft's paste with the host editor's own Undo command.
    func undo(in app: NSRunningApplication) async throws {
        guard trusted, !app.isTerminated else { throw WritingError.message("The source app is unavailable.") }
        if !isFrontmost(app) {
            NSApp.yieldActivation(to: app); app.activate()
            var attempts = 0
            while !isFrontmost(app), attempts < 40 { try await Task.sleep(for: .milliseconds(25)); attempts += 1 }
        }
        try await Task.sleep(for: .milliseconds(80))
        await waitForModifierRelease()
        guard isFrontmost(app), postCommand(Self.keyZ) else { throw WritingError.message("Could not undo. Press Command-Z in \(app.localizedName ?? "the app").") }
    }

    private func validateAccessibilitySelection(_ selection: TextSelection) throws {
        guard let current = focused(selection.app), attribute(current, kAXSelectedTextAttribute) as? String == selection.text else {
            throw WritingError.message("The original selection changed. Select it again or copy the result.")
        }
        if let previous = selection.range {
            guard let now = selectedRange(current), previous.location == now.location, previous.length == now.length else {
                throw WritingError.message("The selection moved. Select it again before replacing.")
            }
        }
        let valueNow = attribute(current, kAXValueAttribute) as? String
        if let previous = selection.wholeValue, let valueNow, previous != valueNow {
            throw WritingError.message("The source text changed while Draft was working. Copy the result or start again.")
        }
        let sameElement = selection.element.map { CFEqual(current, $0) } ?? false
        // Web views can recreate accessibility elements after refocusing. A different element is accepted
        // only when the selected text, its range and the complete field value all still match.
        guard sameElement || (selection.range != nil && selection.wholeValue != nil && valueNow != nil) else {
            throw WritingError.message("The original selection changed. Select it again or copy the result.")
        }
    }

    /// Sends Command-C to the frontmost app, reads the copied text, then restores the previous clipboard.
    private func copySelection(from app: NSRunningApplication) async throws -> String? {
        await waitForModifierRelease()
        // Lets a closing menu bar menu finish tracking before the shortcut is sent.
        try await Task.sleep(for: .milliseconds(60))
        guard isFrontmost(app) else { return nil }
        let pasteboard = NSPasteboard.general
        let saved = snapshot(pasteboard)
        let before = pasteboard.changeCount
        guard postCommand(Self.keyC) else { throw WritingError.message("Could not read the selection. Copy the text and paste it into Draft.") }
        var copied: String?
        for _ in 0..<24 {
            try await Task.sleep(for: .milliseconds(25))
            if pasteboard.changeCount != before {
                // Some apps clear the pasteboard before writing its contents.
                try await Task.sleep(for: .milliseconds(40))
                copied = pasteboard.string(forType: .string)
                break
            }
        }
        if pasteboard.changeCount != before { restore(saved, to: pasteboard) }
        return copied
    }

    /// Waits briefly for the user to release shortcut modifiers so synthetic Command shortcuts are not combined with them.
    private func waitForModifierRelease() async {
        let modifiers: CGEventFlags = [.maskControl, .maskAlternate, .maskShift, .maskCommand]
        for _ in 0..<40 {
            if CGEventSource.flagsState(.combinedSessionState).intersection(modifiers).isEmpty { return }
            try? await Task.sleep(for: .milliseconds(25))
        }
    }

    private func postCommand(_ key: CGKeyCode) -> Bool {
        guard let source = CGEventSource(stateID: .combinedSessionState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false) else { return false }
        down.flags = .maskCommand; up.flags = .maskCommand
        down.post(tap: .cghidEventTap); up.post(tap: .cghidEventTap)
        return true
    }

    private func snapshot(_ pasteboard: NSPasteboard) -> [NSPasteboardItem] {
        pasteboard.pasteboardItems?.map { item in
            let copy = NSPasteboardItem()
            for type in item.types { if let data = item.data(forType: type) { copy.setData(data, forType: type) } }
            return copy
        } ?? []
    }
    private func restore(_ items: [NSPasteboardItem], to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        if !items.isEmpty { pasteboard.writeObjects(items) }
    }
}
