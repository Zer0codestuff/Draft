import SwiftUI
import AppKit
import UniformTypeIdentifiers
import ServiceManagement
import DraftCore

struct SettingsView: View {
    @Bindable var state: AppState
    @State private var message: String?
    @State private var connecting = false
    @State private var accessibility = AXIsProcessTrusted()
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var example = ""
    @State private var exampleLanguage = "Both"
    @State private var inspect = false
    var body: some View {
        TabView {
            general.tabItem { Label("General", systemImage: "slider.horizontal.3") }
            models.tabItem { Label("Models", systemImage: "cpu") }
            style.tabItem { Label("Your style", systemImage: "text.quote") }
            activity.tabItem { Label("Activity", systemImage: "clock") }
        }.padding(16).frame(width: 620, height: 560)
            .task { try? await state.cursor.refreshAccount(path: state.preferences.cursorPath) }
            .onChange(of: state.download.completedPath) { _, path in if let path { state.preferences.localModelPath = path } }
            .onChange(of: state.preferences.idleMinutes) { _, value in state.local.idleMinutes = value }
            .sheet(isPresented: $inspect) { RequestInspector(text: state.requestPreview) }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in accessibility = AXIsProcessTrusted() }
    }
    private var general: some View {
        Form {
            Section("On your terms") {
                LabeledContent("Activation", value: "Only on request")
                Picker("Global shortcut", selection: $state.preferences.shortcutKey) {
                    Text("Control + Option + D").tag(2)
                    Text("Control + Option + Space").tag(49)
                    Text("Control + Option + S").tag(1)
                }.onChange(of: state.preferences.shortcutKey) { _, key in state.shortcut.register(key: key) }
                if let error = state.shortcut.error { Text(error).font(.caption).foregroundStyle(.secondary) }
                Toggle("Open at login", isOn: $launchAtLogin).onChange(of: launchAtLogin) { _, enabled in
                    do { if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
                    catch { message = error.localizedDescription }
                }
                Toggle("Explain cloud changes in Italian", isOn: $state.preferences.explain)
            }
            Section("Replace") {
                Picker("Fix grammar", selection: $state.preferences.replaceMode) {
                    ForEach(ReplaceMode.allCases) { Text($0.rawValue).tag($0) }
                }
                Text("Applies to the bubble next to your selection. Undo stays available for 5 seconds; Command-Z in the app also works. Other actions always wait for review.").font(.caption).foregroundStyle(.secondary)
            }
            Section("Selected text") {
                LabeledContent("Accessibility", value: accessibility ? "Allowed" : "Not allowed")
                Text("Draft reads the selection only when you call it. Password fields are excluded. Some editors require copying and pasting instead.").font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button("Allow Accessibility") { state.selectionService.requestAccess() }
                    Button("Check again") { accessibility = AXIsProcessTrusted() }
                }
                Text("You can also use Services → Draft from an app's text menu. Enable the services in macOS Keyboard settings if needed.").font(.caption).foregroundStyle(.secondary)
            }
            if let message { Text(message).font(.caption).foregroundStyle(.secondary) }
        }.formStyle(.grouped)
    }
    private var models: some View {
        Form {
            Picker("Use", selection: Binding(get: { state.preferences.provider }, set: { state.setProvider($0) })) { ForEach(Provider.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
            if state.preferences.provider == .codex {
                Section("ChatGPT subscription") {
                    Text(state.codex.account).textSelection(.enabled)
                    HStack {
                        Button(connecting ? "Connecting…" : "Connect ChatGPT") {
                            connecting = true; message = nil
                            Task {
                                defer { connecting = false }
                                do { let url = try await state.codex.login(path: state.preferences.codexPath); NSWorkspace.shared.open(url) }
                                catch { message = error.localizedDescription }
                            }
                        }.disabled(connecting)
                        Button("Refresh") {
                            Task { do { try await state.codex.start(path: state.preferences.codexPath); try await state.codex.refreshAccount() } catch { message = error.localizedDescription } }
                        }
                        if state.codex.connected { Button("Disconnect") { Task { do { try await state.codex.logout() } catch { message = error.localizedDescription } } } }
                    }
                    Text("Uses your Codex allowance. Draft keeps its own sign-in and settings; it does not import your projects or conversations.").font(.caption).foregroundStyle(.secondary)
                    TextField("Model", text: $state.preferences.model)
                    Picker("Reasoning", selection: $state.preferences.effort) { Text("None").tag("none"); Text("Low").tag("low"); Text("Medium").tag("medium") }
                    Toggle("Fast mode", isOn: $state.preferences.codexFastMode)
                    Text("GPT-6 Luna supports Fast with Low reasoning. Fast uses Codex credits at 2.5x the Standard rate when available.")
                        .font(.caption).foregroundStyle(.secondary)
                    Toggle("Use Cursor when Codex reaches its usage limit", isOn: $state.preferences.cursorFallback)
                    DisclosureGroup("Codex executable") {
                        Text(AppPaths.executable("codex", configured: state.preferences.codexPath)?.path ?? "Not found").font(.caption).textSelection(.enabled)
                        Button("Choose executable…") { chooseFile { state.preferences.codexPath = $0; state.codex.stop() } }
                    }
                }
            } else if state.preferences.provider == .cursor {
                Section("Cursor account") {
                    Text(state.cursor.account).textSelection(.enabled)
                    HStack {
                        Button(connecting ? "Connecting…" : state.cursor.connected ? "Reconnect Cursor" : "Connect Cursor") {
                            connecting = true; message = nil
                            Task {
                                defer { connecting = false }
                                do { try await state.cursor.login(path: state.preferences.cursorPath) }
                                catch { message = error.localizedDescription }
                            }
                        }.disabled(connecting)
                        Button("Refresh") {
                            Task { do { try await state.cursor.refreshAccount(path: state.preferences.cursorPath) } catch { message = error.localizedDescription } }
                        }
                    }
                    Text("Uses Grok 4.7 with Low reasoning and Fast mode through your Cursor CLI login. Draft runs it in Ask mode in an empty workspace with tools denied.")
                        .font(.caption).foregroundStyle(.secondary)
                    DisclosureGroup("Cursor executable") {
                        Text(AppPaths.executable("cursor-agent", configured: state.preferences.cursorPath)?.path ?? "Not found").font(.caption).textSelection(.enabled)
                        Button("Choose executable…") { chooseFile { state.preferences.cursorPath = $0 } }
                    }
                }
            } else {
                Section("LFM2.5 · 2.6B · 4-bit") {
                    Text("Experimental local editing. Review suggestions carefully, especially in Italian. Grammar explanations are available with Codex only.").font(.caption).foregroundStyle(.secondary)
                    if state.download.running {
                        ProgressView(value: state.download.progress)
                        HStack { Text("Downloading \(Int(state.download.progress * 100))%").font(.caption); Spacer(); Button("Cancel download") { state.download.cancel() } }
                    } else {
                        HStack {
                            Button("Download model") { state.download.download() }
                            Button("Choose GGUF…") { chooseFile(extensions: ["gguf"]) { state.local.unload(); state.preferences.localModelPath = $0 } }
                        }
                    }
                    if !state.preferences.localModelPath.isEmpty { Text(URL(fileURLWithPath: state.preferences.localModelPath).lastPathComponent).font(.caption).textSelection(.enabled) }
                    if let error = state.download.error { Text(error).font(.caption).foregroundStyle(.secondary) }
                    LabeledContent("Status", value: state.local.state.rawValue)
                    if state.local.state == .ready { LabeledContent("Resident memory", value: "\(state.local.memoryMB) MB") }
                    HStack {
                        Button("Load model") { state.loadLocal() }.disabled(state.local.state != .off || state.preferences.localModelPath.isEmpty || state.preferences.paused)
                        Button("Unload model") { state.cancel(); state.local.unload() }.disabled(state.local.state == .off)
                    }
                    Picker("Unload after inactivity", selection: $state.preferences.idleMinutes) {
                        Text("1 minute").tag(1); Text("5 minutes").tag(5); Text("15 minutes").tag(15); Text("Keep loaded").tag(0)
                    }
                    Text("Offline mode never falls back to the cloud.").font(.caption).foregroundStyle(.secondary)
                    Link("Model and license", destination: URL(string: "https://huggingface.co/LiquidAI/LFM2.5-2.6B-GGUF")!)
                }
            }
            if let error = state.error ?? state.local.error ?? message { Text(error).font(.caption).foregroundStyle(.secondary) }
        }.formStyle(.grouped)
    }
    private var style: some View {
        Form {
            Section {
                Toggle("Use my style", isOn: $state.preferences.style.enabled)
                Text("Stored on this Mac. Cloud requests include up to eight examples. Offline style edits use up to three shorter examples; offline grammar uses only the selected text.").font(.caption).foregroundStyle(.secondary)
                TextField("General preferences", text: $state.preferences.style.general, axis: .vertical).lineLimit(2...4)
                TextField("English", text: $state.preferences.style.english, axis: .vertical).lineLimit(1...3)
                TextField("Italian", text: $state.preferences.style.italian, axis: .vertical).lineLimit(1...3)
            }
            Section("Approved examples") {
                Text("Save writing that sounds like you. Accepting a correction does not automatically train or update your profile.").font(.caption).foregroundStyle(.secondary)
                ForEach(state.preferences.style.examples) { item in
                    HStack(alignment: .top) {
                        VStack(alignment: .leading) { Text(item.language).font(.caption2).foregroundStyle(.secondary); Text(item.text).font(.callout).lineLimit(3) }
                        Spacer()
                        Button { state.preferences.style.examples.removeAll { $0.id == item.id } } label: { Image(systemName: "trash") }.buttonStyle(.borderless).help("Remove example")
                    }
                }
                TextField("Add a writing sample", text: $example, axis: .vertical).lineLimit(2...4)
                HStack {
                    Picker("Language", selection: $exampleLanguage) { Text("Both").tag("Both"); Text("English").tag("English"); Text("Italian").tag("Italian") }
                    Button("Save example") {
                        state.preferences.style.examples.append(.init(text: String(example.prefix(2000)), language: exampleLanguage)); example = ""
                    }.disabled(example.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            if let error = state.preferences.persistenceError { Text(error).font(.caption) }
        }.formStyle(.grouped)
    }
    private var activity: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("This session").font(.title2)
            Text("Only timing and outcomes appear here. Activity is cleared when you quit. The latest request is available for inspection until you clear it.").font(.caption).foregroundStyle(.secondary)
            if state.activity.isEmpty { ContentUnavailableView("No requests yet", systemImage: "text.bubble", description: Text("Your requests will appear here.")) }
            else {
                List(state.activity) { item in
                    HStack {
                        VStack(alignment: .leading) { Text(item.action); Text("\(item.provider) · \(item.outcome)").font(.caption).foregroundStyle(.secondary) }
                        Spacer(); Text(String(format: "%.1f s", item.duration)).monospacedDigit().foregroundStyle(.secondary)
                    }
                }
            }
            HStack {
                Button("Inspect last request") { inspect = true }.disabled(state.requestPreview.isEmpty)
                Spacer()
                Button("Clear activity") { state.activity = []; state.requestPreview = "" }
            }
        }.padding(20)
    }
    private func chooseFile(extensions: [String] = [], completion: (String) -> Void) {
        let panel = NSOpenPanel(); panel.canChooseDirectories = false; panel.allowsMultipleSelection = false
        if !extensions.isEmpty { panel.allowedContentTypes = extensions.compactMap { UTType(filenameExtension: $0) } }
        if panel.runModal() == .OK, let url = panel.url { completion(url.path) }
    }
}
