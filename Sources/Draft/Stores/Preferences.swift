import Foundation
import Observation
import DraftCore

enum Provider: String, CaseIterable, Identifiable { case codex = "Codex", cursor = "Cursor", local = "Offline"; var id: String { rawValue } }
enum ReplaceMode: String, CaseIterable, Identifiable {
    case review = "Review before replacing"
    case instantGrammar = "Replace grammar fixes at once, with Undo"
    var id: String { rawValue }
}

@MainActor @Observable final class Preferences {
    var provider: Provider { didSet { defaults.set(provider.rawValue, forKey: "provider") } }
    var model: String { didSet { defaults.set(model, forKey: "model") } }
    var effort: String { didSet { defaults.set(effort, forKey: "effort") } }
    var codexFastMode: Bool { didSet { defaults.set(codexFastMode, forKey: "codexFastMode") } }
    var codexPath: String { didSet { defaults.set(codexPath, forKey: "codexPath") } }
    var cursorPath: String { didSet { defaults.set(cursorPath, forKey: "cursorPath") } }
    var cursorFallback: Bool { didSet { defaults.set(cursorFallback, forKey: "cursorFallback") } }
    var localModelPath: String { didSet { defaults.set(localModelPath, forKey: "localModelPath") } }
    var idleMinutes: Int { didSet { defaults.set(idleMinutes, forKey: "idleMinutes") } }
    var shortcutKey: Int { didSet { defaults.set(shortcutKey, forKey: "shortcutKey") } }
    var explain: Bool { didSet { defaults.set(explain, forKey: "explain") } }
    var replaceMode: ReplaceMode { didSet { defaults.set(replaceMode.rawValue, forKey: "replaceMode") } }
    var paused: Bool = false
    var style: StyleProfile { didSet { saveStyle() } }
    var persistenceError: String?
    private let defaults = UserDefaults.standard
    init() {
        let d = UserDefaults.standard
        provider = Provider(rawValue: d.string(forKey: "provider") ?? "") ?? .codex
        model = d.string(forKey: "model") ?? "gpt-6-luna"
        effort = d.string(forKey: "effort") ?? "low"
        codexFastMode = d.bool(forKey: "codexFastMode")
        codexPath = d.string(forKey: "codexPath") ?? ""
        cursorPath = d.string(forKey: "cursorPath") ?? ""
        cursorFallback = d.object(forKey: "cursorFallback") == nil ? true : d.bool(forKey: "cursorFallback")
        let installedModel = AppPaths.directory("Models").appendingPathComponent(ModelDownload.filename)
        localModelPath = d.string(forKey: "localModelPath") ?? (FileManager.default.fileExists(atPath: installedModel.path) ? installedModel.path : "")
        idleMinutes = d.object(forKey: "idleMinutes") == nil ? 5 : d.integer(forKey: "idleMinutes")
        shortcutKey = d.object(forKey: "shortcutKey") == nil ? 2 : d.integer(forKey: "shortcutKey")
        explain = d.bool(forKey: "explain")
        replaceMode = ReplaceMode(rawValue: d.string(forKey: "replaceMode") ?? "") ?? .review
        if let data = try? Data(contentsOf: AppPaths.support.appendingPathComponent("style.json")), let profile = try? JSONDecoder().decode(StyleProfile.self, from: data) { style = profile }
        else { style = StyleProfile() }
    }
    func saveStyle() {
        do {
            let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(style).write(to: AppPaths.support.appendingPathComponent("style.json"), options: .atomic)
            persistenceError = nil
        } catch { persistenceError = "Could not save your style profile: \(error.localizedDescription)" }
    }
    var shortcutLabel: String { "⌃⌥" + ([2: "D", 49: "Space", 1: "S"][shortcutKey] ?? "D") }
}
