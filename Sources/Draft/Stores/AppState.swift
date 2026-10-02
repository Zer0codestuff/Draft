import AppKit
import Observation
import DraftCore

struct ActivityEntry: Identifiable {
    let id = UUID()
    let date = Date()
    let provider: String
    let action: String
    let duration: TimeInterval
    let outcome: String
}

@MainActor @Observable final class AppState {
    static let tones = ["Professional", "Casual", "Direct", "Warm"]
    var preferences = Preferences()
    let codex = CodexClient()
    let cursor = CursorClient()
    let local = LocalEngine()
    let download = ModelDownload()
    let selectionService = SelectionService()
    let shortcut = GlobalShortcut()
    var source = ""
    var result: WritingResult?
    var action: WritingAction = .grammar
    var detail = ""
    var tone = "Professional"
    var busy = false
    var error: String?
    var notice: String?
    var showChanges = true
    var activity: [ActivityEntry] = []
    var requestPreview = ""
    var resultSource = ""
    var resultProvider = ""
    var selection: TextSelection?
    enum Surface { case overlay, editor }
    var surface: Surface = .overlay
    /// True while the overlay shows the "Replaced · Undo" confirmation.
    var showingUndo = false
    /// Tone and Rewrite need one more choice (tone or instruction) before they run.
    var pendingChoice: WritingAction?
    private var lastReplacedApp: NSRunningApplication?
    var openEditor: (() -> Void)?
    var openSettings: (() -> Void)?
    var closeEditor: (() -> Void)?
    var showOverlay: ((CGRect?) -> Void)?
    var showUndoOverlay: (() -> Void)?
    var hideOverlay: (() -> Void)?
    var replacing = false
    private var capturing = false
    private var task: Task<Void, Never>?
    private var requestID = UUID()
    var canReplace: Bool {
        guard let result, !busy, !replacing else { return false }
        return result.text != resultSource && selection?.text == resultSource && source == resultSource
    }
    var canGenerate: Bool { !busy && !replacing && !preferences.paused && !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    func configure() {
        LocalEngine.stopOrphanedEngine()
        selectionService.observeAppFocus()
        shortcut.onInvoke = { [weak self] in self?.captureSelection() }
        shortcut.register(key: preferences.shortcutKey)
    }
    private func beginSession() {
        cancel(); result = nil; error = nil; notice = nil; showingUndo = false; pendingChoice = nil; detail = ""
        surface = .overlay
        closeEditor?()
    }
    func captureSelection() {
        guard !preferences.paused, !capturing, !replacing else { return }
        // The overlay can hold keyboard focus. Hide it so the Command-C fallback reaches the source app.
        hideOverlay?()
        beginSession()
        capturing = true
        Task {
            defer { capturing = false }
            try? await Task.sleep(for: .milliseconds(30))
            do { let value = try await selectionService.capture(); selection = value; source = value.text }
            catch { selection = nil; source = ""; self.error = error.localizedDescription }
            showOverlay?(selection?.bounds)
        }
    }
    func receiveService(text: String, action: WritingAction) {
        guard !preferences.paused, !replacing else { return }
        hideOverlay?()
        beginSession()
        source = text; self.action = action; selection = nil
        Task {
            let captured = try? await selectionService.capture(allowClipboard: false)
            selection = captured?.text == text ? captured : selectionService.serviceSelection(text: text)
            showOverlay?(selection?.bounds)
            // The action was already chosen in the Services menu.
            if action == .grammar || action == .natural { generate() } else { pendingChoice = action }
        }
    }
    /// Overlay entry point: Fix grammar and Make it natural run at once; Tone and Rewrite ask for one more choice.
    func choose(_ value: WritingAction) {
        guard !busy else { return }
        action = value; result = nil; error = nil; notice = nil
        if value == .tone || value == .rewrite { pendingChoice = value } else { pendingChoice = nil; generate() }
    }
    func run(tone value: String) { tone = value; pendingChoice = nil; generate() }
    func runRewrite() { pendingChoice = nil; generate() }
    func backToActions() { cancel(); result = nil; error = nil; notice = nil; pendingChoice = nil }
    func setProvider(_ value: Provider) {
        guard value != preferences.provider else { return }
        cancel(); result = nil; preferences.provider = value
        if value != .local { local.unload() }
    }
    func openFullEditor() {
        surface = .editor; showingUndo = false; pendingChoice = nil
        hideOverlay?(); openEditor?()
    }
    func dismissOverlay() {
        if busy { cancel() }
        showingUndo = false
        hideOverlay?()
    }
    func generate() {
        guard canGenerate else { return }
        if source.count > 12_000 { error = "Select up to 12,000 characters per request."; return }
        let value = WritingRequest(text: source, action: action, detail: action == .tone ? tone : detail, explain: preferences.explain && preferences.provider != .local, style: preferences.style)
        requestPreview = preferences.provider != .local ? value.systemPrompt + "\n\n" + value.userPrompt : (value.localSystemPrompt + "\n\n" + value.localUserPrompt).trimmingCharacters(in: .whitespacesAndNewlines)
        let provider = preferences.provider, started = Date(), id = UUID()
        let codexFastMode = preferences.codexFastMode
        requestID = id; busy = true; error = nil; notice = nil; result = nil
        task = Task {
            var usedProvider = provider
            do {
                let raw: WritingResult
                var fallbackNotice: String?
                switch provider {
                case .codex:
                    do { raw = try await codex.generate(value, path: preferences.codexPath, model: preferences.model, effort: preferences.effort, fastMode: codexFastMode) }
                    catch {
                        guard preferences.cursorFallback, CodexUsageLimit.matches(error.localizedDescription) else { throw error }
                        try Task.checkCancellation()
                        usedProvider = .cursor
                        do { raw = try await cursor.generate(value, path: preferences.cursorPath) }
                        catch {
                            if error is CancellationError { throw error }
                            throw WritingError.message("Codex reached its usage limit. Cursor could not complete the request: \(error.localizedDescription)")
                        }
                        fallbackNotice = "Codex limit reached. Used Cursor Grok 4.7 Low Fast."
                    }
                case .cursor: raw = try await cursor.generate(value, path: preferences.cursorPath)
                case .local: raw = try await local.generate(value)
                }
                let response = raw.preservingEdgeWhitespace(of: value.text)
                try Task.checkCancellation()
                guard requestID == id else { return }
                result = response; resultSource = value.text; resultProvider = usedProvider.rawValue
                record(usedProvider, value.action, started, "Completed")
                if response.text == value.text { notice = "No changes suggested." }
                else {
                    notice = fallbackNotice
                    if surface == .overlay, value.action == .grammar, preferences.replaceMode == .instantGrammar {
                        // canReplace requires busy to be false, so clear it before checking.
                        busy = false; task = nil
                        if canReplace { replace(offerUndo: true) }
                        return
                    }
                }
            } catch {
                guard requestID == id else { return }
                if !(error is CancellationError) { self.error = error.localizedDescription; record(usedProvider, value.action, started, "Failed") }
            }
            if requestID == id { busy = false; task = nil }
        }
    }
    func cancel() { requestID = UUID(); task?.cancel(); task = nil; busy = false }
    func pause() { preferences.paused.toggle(); if preferences.paused { cancel(); local.unload(); codex.stop(); cursor.stop() } }
    func copyResult() {
        guard let result else { return }
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(result.text, forType: .string)
        notice = "Copied."
    }
    func replace(offerUndo: Bool = false) {
        guard canReplace, let selection, let result else { return }
        replacing = true; error = nil; notice = nil
        let fromOverlay = surface == .overlay
        closeEditor?(); hideOverlay?()
        Task {
            defer { replacing = false }
            do {
                let confirmed = try await selectionService.replace(selection, with: result.text)
                // Undoing a paste that never landed would undo the user's own previous edit instead.
                if confirmed == false {
                    throw WritingError.message("\(selection.app.localizedName ?? "The app") did not accept the paste. Copy the result instead.")
                }
                self.selection = nil
                if fromOverlay && offerUndo { lastReplacedApp = selection.app; showingUndo = true; showUndoOverlay?() }
            } catch {
                self.error = error.localizedDescription
                if fromOverlay { showOverlay?(selection.bounds) } else { openEditor?() }
            }
        }
    }
    func undoReplacement() {
        guard let app = lastReplacedApp else { return }
        showingUndo = false; lastReplacedApp = nil
        hideOverlay?()
        Task {
            do { try await selectionService.undo(in: app) }
            catch { self.error = error.localizedDescription; showOverlay?(nil) }
        }
    }
    func rememberResult() {
        guard let result else { return }
        guard !preferences.style.examples.contains(where: { $0.text == result.text }) else { notice = "This example is already in your style profile."; return }
        preferences.style.examples.append(StyleExample(text: String(result.text.prefix(2000))))
        notice = "Saved to your style examples. Review or remove it in Settings."
    }
    func loadLocal() {
        guard !preferences.paused else { return }
        local.idleMinutes = preferences.idleMinutes
        Task {
            do { try await local.load(modelPath: preferences.localModelPath) }
            catch {
                guard !(error is CancellationError) else { return }
                self.error = error.localizedDescription
                if surface == .editor { openSettings?() }
            }
        }
    }
    func stopAll() { cancel(); codex.stop(); cursor.stop(); local.unload(); download.cancel() }
    private func record(_ provider: Provider, _ action: WritingAction, _ start: Date, _ outcome: String) {
        activity.insert(.init(provider: provider.rawValue, action: action.rawValue, duration: Date().timeIntervalSince(start), outcome: outcome), at: 0)
        activity = Array(activity.prefix(30))
    }
}
