# Draft

A native macOS menu bar writing assistant for English and Italian. Select text in another app, invoke Draft, review the revision, then copy or replace it. Choose Codex, Cursor or an offline model.

## Features

| Feature | What it does |
| --- | --- |
| Fix grammar | Corrects spelling, punctuation and grammar while preserving the text's language. Cloud engines can also explain the changes. |
| Natural | Revises phrasing to sound more natural. |
| Tone | Adjusts the text to a tone you choose. |
| Rewrite | Revises the text with an optional instruction. |
| Selection bubble | Opens under the selection with a global shortcut. The source app stays in front. |
| Review and replace | Shows an inline diff, then validates the source selection before pasting. Copy is also available. |
| Instant grammar mode | Optional immediate replacement with a short Undo window. Review is the default. |
| Personal style | Includes enabled preferences and explicitly approved examples in requests. |
| Full editor | Lets you paste text and work with longer passages. |
| macOS integration | Configurable shortcut, text Services, optional launch at login, pause and explicit model load/unload. |

These are model-assisted edits. Review suggestions, especially when using the experimental offline engine.

## Download and install

[Download Draft 0.1.0 for Apple Silicon](https://github.com/Zer0codestuff/Draft/releases/download/v0.1.0/Draft-0.1.0-arm64.dmg) · [Release notes and checksum](https://github.com/Zer0codestuff/Draft/releases/tag/v0.1.0)

Open the DMG, drag **Draft.app** to **Applications**, eject the image, then open Draft. It lives in the menu bar.

The binary release is for **Apple Silicon** and targets **macOS 14 or newer**. It was tested on an Apple M4 with 16 GB RAM running macOS 27. Earlier macOS versions and other Apple Silicon chips have not been tested. Intel binaries are not included.

This preview is **ad-hoc signed and not notarized**. If macOS blocks the first launch, try opening the app, then use System Settings → Privacy & Security → Open Anyway for a copy you trust from this repository. See [Apple's opening instructions](https://support.apple.com/en-us/102445) and the [installation guide](docs/installation.md).

The DMG includes the offline runtime. Model weights and cloud clients are downloaded or installed separately. A checksum file is attached to the release.

## Use

Open Draft from Applications. Source builds place the app in `dist/Draft.app`. Draft does not keep a Dock icon.

1. Open Settings. Allow Accessibility to use selected text across apps. You can paste text into Draft without this permission.
2. For cloud editing, choose Models → Codex → Connect ChatGPT, or Models → Cursor. Cursor uses the installed Cursor CLI and its own login. Codex can use Cursor automatically when it reports a usage limit; turn this off in Models if you prefer. Codex's Fast mode switch is in the same tab, beside Model and Reasoning.
3. For offline editing, choose Models → Offline. Download a model or choose a GGUF file, then select Load model. The recommended download is approximately 1.6 GB and requires internet access once.
4. Select text in another app and press Control + Option + D. A small bubble appears under the selection (near the pointer when the app does not report the selection's position). The app you are writing in stays in front.
5. Choose Fix grammar, Natural, Tone… or Rewrite… (or press 1 to 4). Tone asks for a tone; Rewrite takes an optional instruction.
6. Review the diff in the bubble. Return replaces the original selection after checking that it has not changed. Copy is always available. Escape goes back one step or closes the bubble; clicking elsewhere also closes it.

Settings → General → Replace can make Fix grammar replace at once, with an Undo button shown for 5 seconds. Other actions always wait for review. Undo is offered only when Draft could confirm the paste, or when the app does not report its text; if Accessibility shows the field unchanged, Draft reports an error instead, so Undo never reverts one of your own edits.

The full editor is still available from the menu bar (Open full editor) or the bubble's menu, for pasting text or longer edits. It uses a glass window with separate reading areas for the original and suggestion. Replace there is Command-Return.

Draft reads the selection through Accessibility. When an app does not expose it, as many web views do, Draft sends Command-C to that app, reads the text and restores your clipboard. Before replacing such a selection, Draft copies it again and compares it. Draft never switches apps to copy.

The same actions are registered under macOS Services (right-click → Services → Draft) and open the same bubble. macOS does not let other apps add items directly to another app's context menu, so Services is the supported right-click path. Availability depends on the host app and enabled Services in Keyboard settings. The shortcut is configurable. Closing a window leaves Draft in the menu bar. Pause stops requests and unloads the local model; Quit ends the app.

## Models and memory

- Cloud: Codex App Server, GPT-6 Luna, low reasoning by default. Fast mode is optional, off by default and uses more credits. Draft requests Fast for each turn when enabled. Requires an installed [Codex CLI](https://developers.openai.com/codex/cli) and Draft's own ChatGPT sign-in. The executable, model and reasoning can be selected in Settings. Model availability and usage depend on your account.
- Cloud: Cursor CLI with Grok 4.7 Low Fast. Draft runs it in Ask mode in a separate empty workspace. A `preToolUse` hook denies every tool call, and CLI permissions also deny file access, shell, writes, web fetches and MCP calls. Cursor's CLI login is separate from Draft's Codex sign-in.
- Offline: bundled llama.cpp v0.5.0, with Metal, an 8K context, a zero reasoning budget and the prompt cache disabled. Recommended weights: LiquidAI LFM2.5-2.6B QAD Q4_0, approximately 1.6 GB on disk. Downloads are checked against the published SHA-256.
- If Draft crashes with the model loaded, the next launch stops the leftover model process.
- The model never loads at app launch or after a download. Load and Unload are explicit menu commands. Automatic unload defaults to five minutes of inactivity and can be changed.
- Offline mode never falls back to a cloud provider. Its server listens on loopback with a per-process random API token.

Local editing is experimental, particularly in Italian. The small model was sensitive to prompt format in testing and tends to answer questions or requests instead of correcting them. Draft rejects those outputs with a message rather than offering them as a revision. Draft bans the model's tool-call and reasoning tokens, looked up in the loaded model's vocabulary, because the model otherwise emitted tool calls for most Tone and Rewrite requests. Offline Natural, Tone and Rewrite use a plain first-person request with the detected language. Grammar explanations are available with cloud models only because the local model produced incorrect explanations. A small evaluation (see verification notes) does not establish general language quality.

## Your style and data

Preferences and approved examples live in `~/Library/Application Support/Draft/style.json`. You can edit or delete them in Settings → Your style. Remember as my style saves a suggestion only when you select that action. Accepting a correction does not silently change the profile or train the model.

Cloud requests include enabled preferences and up to eight approved examples. Offline style edits include up to three shortened examples. Offline Fix grammar uses only the selected text. Inspect last request shows the prompt actually sent to the chosen engine.

Activity contains only timing and outcome metadata in memory. The latest request and current editor text also remain in memory until cleared or the app quits. Codex authentication and its runtime files are kept in Draft's dedicated `Codex` data directory. Draft does not import the user's Codex projects, skills or conversations. Codex requests use ephemeral threads, a read-only sandbox and disabled shell/code tools. Cursor CLI uses its existing account login and creates its own sessions. Draft gives Cursor a separate empty workspace with deny rules and a tool-blocking hook. Cursor may still apply account-level settings or global rules from its own installation.

## Build and run

Requires an Apple Silicon Mac, Xcode with a macOS SDK, Swift 5.10 or newer, and CMake for the offline runtime. The release was built with Swift 6.4 on macOS 27. Both the app and the portable runtime declare a macOS 14 deployment target.

The shortcut bubble and full editor use system Liquid Glass on macOS 26 or newer. Older macOS versions use system material backgrounds.

```sh
./script/setup_runtime.sh
./script/build_and_run.sh
```

The runtime setup downloads official llama.cpp sources. Its default build is optimized for the current Mac. It builds a static runtime without Homebrew library dependencies. The build script stages and ad-hoc signs `dist/Draft.app`. Codex's Run action uses this script. Cloud-only source builds can skip runtime setup.

Supported flags: `--build-only`, `--verify`, `--debug`, `--logs`, `--telemetry`, and `--configuration debug|release`.

```sh
swift test --disable-sandbox
```

Real offline inference is opt-in for tests:

```sh
DRAFT_TEST_MODEL="$HOME/Library/Application Support/Draft/Models/LFM2.5-2.6B-QAD-Q4_0.gguf" \
DRAFT_TEST_RUNTIME="$PWD/.runtime/build/bin/llama-server" \
swift test --disable-sandbox
```

Metal and loopback access must be available to the test process. See [verification notes](docs/verification.md) for measured results and pending checks.

## Package a release

```sh
./script/package_release.sh
```

Run on an arm64 Mac. This builds a separate portable runtime in `.runtime/release-build` with host-specific CPU instructions disabled and a macOS 14 deployment target, then builds Draft in release mode. It checks architectures, deployment targets, dynamic dependencies and code signatures before creating `dist/Draft-0.1.0-arm64.dmg` and its SHA-256 file. The DMG includes an Applications shortcut, installation instructions and license notices. Its version comes from `Resources/Info.plist`.

Packaging stops the running Draft app to rebuild it and leaves it closed. It does not publish anything, notarize the app or bundle models and account data. Existing DMGs are preserved; move the previous image before packaging the same version again. The regular local runtime stays separate in `.runtime/build`.

See [release notes](docs/releases/v0.1.0.md) for the initial public preview.

## Current limits

- Browser editors, Teams and ChatGPT still need hands-on checks. The bubble, Replace, Undo and the Command-C fallback were verified in TextEdit and in a test editor.
- Replacement sends a paste command after validating focus, selection range and available source text. The host editor controls paste and undo behavior. Synthetic shortcuts use the standard key positions of C and V.
- A synthetic GPT-6 Luna correction with Low reasoning and Fast requested completed in the full editor. The App Server response did not separately report which service tier served the turn.
- Cursor editing was verified in the full editor and compact bubble. The automatic Codex-to-Cursor switch is covered by focused limit-error checks, but a real quota-triggered switch has not been observed since Codex usage is currently available.
- The public preview is not notarized and has no automatic updater. The build script signs with a stable identifier requirement, so Accessibility normally survives rebuilds. Grant it again if macOS still lists an older Draft entry.
- API-key and Claude integrations are not included.

## Upstream components

- [Codex App Server](https://learn.chatgpt.com/docs/app-server)
- [Codex Fast mode](https://learn.chatgpt.com/docs/agent-configuration/speed)
- [Cursor CLI](https://cursor.com/docs/cli/overview) and [Grok 4.7](https://cursor.com/docs/models/grok-4-7).
- [llama.cpp](https://github.com/ggml-org/llama.cpp), MIT license included beside the bundled runtime.
- [Liquid model and license](https://huggingface.co/LiquidAI/LFM2.5-2.6B-GGUF), downloaded separately from the official repository at revision `e7caca5d835a3901a8e0d63e94009429bafafdfc`.

## License

Draft's source code is licensed under [MIT](LICENSE), copyright Gabriele Monni. Bundled dependencies keep their own licenses; see [third-party notices](THIRD_PARTY_NOTICES.md). Model weights and external cloud clients are not covered by Draft's license.
