import SwiftUI
import DraftCore

/// Compact bubble shown next to the selection. It never activates Draft, so the source app keeps its selection.
struct OverlayView: View {
    @Bindable var state: AppState
    let onHeight: (CGFloat) -> Void
    @State private var resultHeight: CGFloat = 0
    @FocusState private var instructionFocused: Bool

    var body: some View {
        content
            .padding(14)
            .frame(width: OverlayController.width, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .modifier(OverlayGlassSurface())
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { onHeight($0) }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder private var content: some View {
        if state.showingUndo { undoRow }
        else if state.source.isEmpty { unavailable }
        else if state.busy { working }
        else if let result = state.result, result.text != state.resultSource { resultView(result) }
        else if state.pendingChoice == .tone { toneRow }
        else if state.pendingChoice == .rewrite { rewriteRow }
        else { actions }
    }

    private var actions: some View {
        VStack(alignment: .leading, spacing: 10) {
            if needsModel { modelRow }
            HStack(spacing: 6) {
                ForEach(Array(WritingAction.allCases.enumerated()), id: \.element) { index, action in
                    Button(Self.label(action)) { state.choose(action) }
                        .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: [])
                        .help("\(action.rawValue) (\(index + 1))")
                }
                .disabled(needsModel)
                Spacer(minLength: 0)
                optionsMenu
            }
            .buttonStyle(.bordered).buttonBorderShape(.capsule)
            message
        }
    }

    private var toneRow: some View {
        HStack(spacing: 6) {
            backButton
            ForEach(Array(AppState.tones.enumerated()), id: \.element) { index, tone in
                Button(tone) { state.run(tone: tone) }
                    .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: [])
            }
            Spacer(minLength: 0)
        }
        .buttonStyle(.bordered).buttonBorderShape(.capsule)
    }

    private var rewriteRow: some View {
        HStack(spacing: 8) {
            backButton.buttonStyle(.bordered).buttonBorderShape(.capsule)
            TextField("How should it change? Optional", text: $state.detail)
                .textFieldStyle(.roundedBorder).focused($instructionFocused)
                .onSubmit { state.runRewrite() }
            Button("Rewrite") { state.runRewrite() }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
        }
        // Focus is ignored until the panel has become key and laid out the field.
        .task { try? await Task.sleep(for: .milliseconds(80)); instructionFocused = true }
    }

    private var working: some View {
        HStack(spacing: 8) {
            Text(Self.progress(state.action)).foregroundStyle(.secondary)
            Spacer()
            Text(engineLabel).font(.caption).foregroundStyle(.tertiary)
            Button("Cancel") { state.cancel() }.keyboardShortcut(.cancelAction)
        }
    }

    private func resultView(_ result: WritingResult) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView {
                changeText(original: state.resultSource, revised: result.text)
                    .font(.system(size: 14)).lineSpacing(3).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { resultHeight = $0 }
            }
            .frame(height: min(max(resultHeight, 18), 240))
            if !result.explanation.isEmpty {
                Text(result.explanation).font(.caption).foregroundStyle(.secondary).lineLimit(4).textSelection(.enabled)
            }
            message
            HStack(spacing: 8) {
                backButton.buttonStyle(.bordered).buttonBorderShape(.capsule)
                Menu {
                    Button("Remember as my style") { state.rememberResult() }
                    Button("Open full editor") { state.openFullEditor() }
                } label: { Image(systemName: "ellipsis") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                Spacer()
                Button("Copy") { state.copyResult() }
                Button("Replace") { state.replace() }
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(!state.canReplace)
                    .help(state.canReplace ? "Paste into the original selection (Return)" : "Use Copy when the original selection is unavailable or has changed")
            }
        }
    }

    private var undoRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle").foregroundStyle(.secondary)
            Text("Replaced")
            Spacer()
            Button("Undo") { state.undoReplacement() }
            Button { state.dismissOverlay() } label: { Image(systemName: "xmark") }.buttonStyle(.plain).foregroundStyle(.secondary)
        }
    }

    private var unavailable: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(state.error ?? "Select text in any app, then press \(state.preferences.shortcutLabel).").font(.callout)
            HStack {
                Spacer()
                if !state.selectionService.trusted { Button("Allow Accessibility") { state.selectionService.requestAccess() } }
                Button("Open full editor") { state.openFullEditor() }
            }
        }
    }

    private var modelRow: some View {
        HStack(spacing: 8) {
            if state.preferences.localModelPath.isEmpty {
                Text("Download the offline model in Settings.").font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("Settings…") { state.openSettings?() }
            } else {
                Text(state.local.state == .loading ? "Loading the offline model…" : "The offline model is not loaded.").font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("Load model") { state.loadLocal() }.disabled(state.local.state != .off || state.preferences.paused)
            }
        }
    }

    private var optionsMenu: some View {
        Menu {
            Picker("Engine", selection: Binding(get: { state.preferences.provider }, set: { state.setProvider($0) })) {
                ForEach(Provider.allCases) { Text($0.rawValue).tag($0) }
            }
            Divider()
            Button("Open full editor") { state.openFullEditor() }
            Button("Settings…") { state.openSettings?() }
        } label: {
            Image(systemName: state.preferences.provider == .local ? "laptopcomputer" : "cloud")
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .help("Engine: \(engineLabel)")
    }

    private var backButton: some View {
        Button { state.backToActions() } label: { Image(systemName: "chevron.left") }.help("Other actions")
    }

    @ViewBuilder private var message: some View {
        if let error = state.error {
            Label(error, systemImage: "exclamationmark.circle").font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
        } else if let notice = state.notice {
            Text(notice).font(.caption).foregroundStyle(.secondary)
        }
    }

    private var needsModel: Bool { state.preferences.provider == .local && state.local.state != .ready }
    private var engineLabel: String { state.preferences.provider.rawValue }

    private static func label(_ action: WritingAction) -> String {
        switch action {
        case .grammar: return "Fix grammar"
        case .natural: return "Natural"
        case .tone: return "Tone…"
        case .rewrite: return "Rewrite…"
        }
    }

    private static func progress(_ action: WritingAction) -> String {
        switch action {
        case .grammar: return "Checking grammar…"
        case .natural: return "Making it natural…"
        case .tone: return "Adjusting the tone…"
        case .rewrite: return "Rewriting…"
        }
    }
}

private struct OverlayGlassSurface: ViewModifier {
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 18, style: .continuous) }

    @ViewBuilder func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content.glassEffect(.regular.tint(.black.opacity(0.45)), in: shape)
        } else {
            content
                .background(.regularMaterial, in: shape)
                .overlay(shape.strokeBorder(Color.primary.opacity(0.1)))
        }
    }
}
