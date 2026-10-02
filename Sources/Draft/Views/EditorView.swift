import SwiftUI
import DraftCore

struct EditorView: View {
    @Bindable var state: AppState
    @State private var inspect = false
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: "pencil.line").font(.system(size: 22, weight: .light))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Draft").font(.system(size: 20, weight: .semibold, design: .rounded))
                    Text(state.selection?.app.localizedName.map { "Selected in \($0)" } ?? "A little help with your words.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Menu {
                    Picker("Writing engine", selection: Binding(get: { state.preferences.provider }, set: { state.setProvider($0) })) {
                        ForEach(Provider.allCases) { Text($0.rawValue).tag($0) }
                    }
                } label: {
                    Label(state.preferences.provider.rawValue, systemImage: state.preferences.provider == .local ? "laptopcomputer" : "cloud")
                }.menuStyle(.borderlessButton).fixedSize()
                Button { state.openSettings?() } label: { Image(systemName: "gearshape") }
                    .buttonStyle(.plain).help("Settings")
            }
            Picker("Action", selection: $state.action) {
                ForEach(WritingAction.allCases) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented).labelsHidden().disabled(state.busy)

            if state.action == .tone {
                Picker("Tone", selection: $state.tone) {
                    ForEach(AppState.tones, id: \.self) { Text($0) }
                }.pickerStyle(.segmented)
            } else if state.action == .rewrite {
                TextField("Optional instruction, for example: make it shorter", text: $state.detail).textFieldStyle(.roundedBorder)
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("YOUR TEXT").font(.system(size: 10, weight: .semibold)).tracking(1.2).foregroundStyle(.secondary)
                    Spacer()
                    Text("\(state.source.count) / 12,000").font(.caption2).monospacedDigit().foregroundStyle(.tertiary)
                }
                ZStack(alignment: .topLeading) {
                    if state.source.isEmpty { Text("Select text in any app and press \(state.preferences.shortcutLabel), or paste it here.").foregroundStyle(.tertiary).padding(.horizontal, 5).padding(.top, 8).allowsHitTesting(false) }
                    TextEditor(text: $state.source).font(.system(size: 14)).scrollContentBackground(.hidden)
                        .accessibilityLabel("Original text").disabled(state.busy)
                }.frame(minHeight: 72, maxHeight: 100)
            }.modifier(EditorReadingPane())
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("SUGGESTION").font(.system(size: 10, weight: .semibold)).tracking(1.2).foregroundStyle(.secondary)
                    Spacer()
                    if state.result != nil {
                        Toggle("Show changes", isOn: $state.showChanges).toggleStyle(.checkbox).font(.caption)
                    }
                }
                ScrollView {
                    Group {
                        if let result = state.result {
                            if state.showChanges { changeText(original: state.resultSource, revised: result.text) }
                            else { Text(result.text) }
                        } else {
                            Text(state.busy ? "Working on your text…" : "Your revision will appear here.").foregroundStyle(.tertiary)
                        }
                    }.font(.system(size: 15)).lineSpacing(5).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                }.frame(minHeight: 90, maxHeight: .infinity)
                if let result = state.result, !result.explanation.isEmpty {
                    DisclosureGroup("Why these changes?") {
                        ScrollView { Text(result.explanation).font(.callout).foregroundStyle(.secondary).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }.frame(maxHeight: 80)
                    }.font(.caption)
                }
            }.frame(maxHeight: .infinity).modifier(EditorReadingPane())
            if let error = state.error {
                HStack(alignment: .top) {
                    Image(systemName: "exclamationmark.circle")
                    Text(error).textSelection(.enabled)
                    Spacer(minLength: 0)
                    Button { state.error = nil } label: { Image(systemName: "xmark") }.buttonStyle(.plain)
                }.font(.caption).foregroundStyle(.secondary).padding(10).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
            } else if let notice = state.notice {
                Text(notice).font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                if state.result != nil {
                    Menu {
                        Button("Remember as my style") { state.rememberResult() }
                        Button("Inspect last request") { inspect = true }
                    } label: { Image(systemName: "ellipsis.circle") }.menuStyle(.borderlessButton).fixedSize()
                }
                Toggle("Explain changes", isOn: $state.preferences.explain).toggleStyle(.checkbox).font(.caption)
                    .disabled(state.preferences.provider == .local).help("Available with Codex and Cursor. The local model's grammar explanations are not reliable enough yet.")
                Spacer()
                if state.busy {
                    Button("Cancel") { state.cancel() }.keyboardShortcut(.cancelAction)
                } else if state.result != nil {
                    Button("Try again") { state.generate() }.disabled(!state.canGenerate)
                    Button("Copy") { state.copyResult() }
                        .keyboardShortcut(state.canReplace ? nil : KeyboardShortcut(.return, modifiers: .command))
                    Button("Replace") { state.replace() }.buttonStyle(.borderedProminent).tint(.primary).disabled(!state.canReplace)
                        .keyboardShortcut(state.canReplace ? KeyboardShortcut(.return, modifiers: .command) : nil)
                        .help(state.canReplace ? "Paste into the original selection (⌘↩)" : "Use Copy when the original selection is unavailable or has changed")
                } else if state.preferences.provider == .local && state.local.state != .ready {
                    Button(state.local.state == .loading ? "Loading model…" : "Load model") { state.loadLocal() }
                        .buttonStyle(.borderedProminent).tint(.primary)
                        .disabled(state.local.state != .off || state.preferences.paused || state.preferences.localModelPath.isEmpty)
                } else {
                    Button("Improve text") { state.generate() }.buttonStyle(.borderedProminent).tint(.primary)
                        .disabled(!state.canGenerate).keyboardShortcut(.return, modifiers: .command)
                }
            }
            HStack {
                Text(state.preferences.paused ? "Paused" : state.preferences.provider == .local ? "On your Mac · \(state.local.state.rawValue)" : "Sent to \(cloudDestination) only when you ask")
                Spacer()
                if state.preferences.provider == .local && state.action == .grammar { Text("Grammar only") }
                else if state.preferences.style.enabled { Text("Your style is on") }
            }.font(.system(size: 10)).foregroundStyle(.tertiary)
        }
        .padding(20).frame(minWidth: 600, minHeight: 530)
        .modifier(EditorGlassSurface())
        .onExitCommand { if !state.busy { state.closeEditor?() } }
        .sheet(isPresented: $inspect) { RequestInspector(text: state.requestPreview) }
    }

    private var cloudDestination: String {
        state.preferences.provider == .codex && state.preferences.cursorFallback ? "Codex or Cursor" : state.preferences.provider.rawValue
    }
}

private struct EditorReadingPane: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
    }
}

private struct EditorGlassSurface: ViewModifier {
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 20, style: .continuous) }

    @ViewBuilder func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content.background {
                Color.clear.glassEffect(.regular.tint(.black.opacity(0.45)), in: shape)
                    .ignoresSafeArea()
            }
        } else {
            content.background {
                shape.fill(.regularMaterial).ignoresSafeArea()
            }
        }
    }
}

/// Inline diff: removed words struck through, inserted words bold and underlined.
func changeText(original: String, revised: String) -> Text {
    let parts = TextDiff.parts(original: original, revised: revised)
    return parts.enumerated().reduce(Text("")) { text, pair in
        let (index, part) = pair
        let prefix = index > 0 && parts[index - 1].kind == .removed && part.kind == .inserted ? text + Text(" ") : text
        switch part.kind {
        case .unchanged: return prefix + Text(part.text)
        case .inserted: return prefix + Text(part.text).bold().underline()
        case .removed: return prefix + Text(part.text).strikethrough().foregroundColor(.secondary)
        }
    }
}

struct RequestInspector: View {
    let text: String
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Last request").font(.title2)
            Text("This is the instruction, selected text and style context sent to the chosen engine.").font(.caption).foregroundStyle(.secondary)
            ScrollView { Text(text.isEmpty ? "No requests yet." : text).font(.system(.caption, design: .monospaced)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
            HStack { Spacer(); Button("Done") { dismiss() }.keyboardShortcut(.defaultAction) }
        }.padding(24).frame(width: 600, height: 480)
    }
}
