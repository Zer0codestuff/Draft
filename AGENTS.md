# Draft

Native macOS writing assistant for English and Italian. SwiftPM builds a SwiftUI menu bar app with small AppKit bridges for windows, text selection, Services and a global shortcut. Target hardware: Apple M4, 16 GB RAM. Minimum macOS 14.

## Structure

- `Sources/DraftCore`: prompts, validated model responses, style models, text diff.
- `Sources/Draft`: app, views, observable stores, Codex JSON-RPC client, Cursor CLI client, local engine and macOS integration.
- `Resources/Info.plist`: accessory app identity and four text Services.
- `script/build_and_run.sh`: build, stage and ad-hoc sign `dist/Draft.app` with an identifier-based designated requirement (keeps the Accessibility grant across rebuilds), then launch.
- `script/setup_runtime.sh`: build pinned llama.cpp v0.5.0 for offline inference. CMake is required.
- `script/package_release.sh`: build the optimized arm64 app and a separate portable runtime, validate them, and create a DMG plus SHA-256 in `dist`.

## Commands

- `./script/build_and_run.sh`: build and launch. Supports `--build-only`, `--verify`, `--debug`, `--logs`, `--telemetry`, and `--configuration debug|release`.
- `swift test --disable-sandbox`: focused core tests. Set `DRAFT_TEST_MODEL` and `DRAFT_TEST_RUNTIME` to also run real offline inference.
- `./script/setup_runtime.sh`: prepare the offline runtime, then rebuild the app.
- `./script/package_release.sh`: prepare a DMG without publishing. Requires an arm64 Mac and CMake. Uses `setup_runtime.sh --portable` and `.runtime/release-build`; preserves the native local runtime in `.runtime/build`. Stops Draft and leaves it closed.

## Status

Public repository: `https://github.com/Zer0codestuff/Draft`, MIT license. Version 0.1.0 is packaged as an arm64 preview DMG for GitHub Releases; models and cloud CLIs are separate. The preview is ad-hoc signed and not notarized. Declared deployment target is macOS 14; actual release checks used macOS 27 on M4.

The app builds and launches from `dist/Draft.app`. The shortcut and Services open a compact non-activating bubble (`App/OverlayController.swift`, `Views/OverlayView.swift`) under the selection: action row (keys 1-4), tone/instruction step, inline diff, Replace (Return)/Copy, optional instant grammar replace with Undo. The full editor remains available from the menu bar and bubble menu and now has a Liquid Glass window on macOS 26+. Features also include selected-text activation (Accessibility first, Command-C fallback), guarded replacement, independent Codex sign-in with optional Fast mode, Cursor CLI editing, local GGUF download/load/unload, editable style preferences and approved examples. Ten core tests and a real offline integration test pass. With Accessibility granted, the bubble flows, capture, offline correction, Replace, Undo, stale-selection rejection, edge whitespace and clipboard restoration were verified in TextEdit (capture fallback also in a test editor that hides its selection). Codex and Cursor editing were verified in the full editor with synthetic text; Cursor was also verified in the bubble. See `docs/verification.md` for evidence and limits.

## Recent changes

- Prepared public MIT distribution with a feature guide, installation instructions, release notes, and third-party notices. Release packaging includes all offline runtime license notices, an Applications shortcut and a checksum. Models, credentials, personal profiles, build artifacts and downloaded runtime sources stay outside Git.
- Distribution runtime targets macOS 14 with `GGML_NATIVE=OFF`; the previous local binary required macOS 27. Native development builds remain separate. Packaged executables must be arm64, require no non-system dylibs and pass signature verification. No Developer ID identity is available; release signing remains ad hoc and the app is not notarized.
- Release checks passed on the M4: DMG integrity/checksum, strict signatures, copied-app launch, ten core tests and offline inference/unload using the final runtime from the mounted DMG. Web UI asset download/embedding is disabled. Gatekeeper behavior on a quarantined download and actual macOS 14 execution remain untested.
- Codex Fast mode is a persistent Models setting, off by default. Draft requests `fast` or `default` for each new turn through the App Server without changing global Codex settings. A GPT-6 Luna, Low reasoning request with Fast on returned a correction in 3.5 seconds; the response did not disclose the effective tier. The UI explains the 2.5x Codex credit rate.
- Full editor uses a dark system glass window on macOS 26+, with the title area covered and separate reading areas for the source and suggestion. Zoom is capped at 980 by 760 points to avoid excessive empty space. Older macOS versions use a system material. Empty, working and completed states, text selection, and visible controls were checked on macOS 27.
- Cursor is a third engine. It uses the installed CLI and existing Cursor login with `grok-4.7-low-fast`. Codex automatically retries through Cursor only for usage-limit errors when the setting is on; offline never falls back. Draft shows which engine supplied a fallback result.
- Cursor runs in Ask mode in a separate empty workspace. CLI permissions deny file access, shell, writes, web fetches and MCP calls. A `preToolUse` hook blocks every tool call, including Glob, which CLI permissions alone did not stop in a focused test.
- The shortcut bubble uses system Liquid Glass on macOS 26 and newer with a dark tint for readable controls. Older supported macOS versions keep the original material. The action, working and result states were visually checked on macOS 27.
- Compact bubble replaces the large window as the default surface. User choices: action row first; below the selection, or near the pointer when bounds are unavailable; full editor kept as "Open full editor"; Replace behavior is a setting (Settings → General → Replace), default review before replacing.
- Replace confirms the paste through Accessibility; an unchanged field value is an error and no Undo is offered, so Undo never reverts a user edit. Fixed instant mode, which checked `canReplace` while still busy and never replaced.
- The full editor is a non-activating panel: macOS refused to activate Draft while another app was frontmost, even after a real click.
- Offline: tool-call and `<think>` tokens are banned via `logit_bias`, with IDs looked up through `/tokenize` after load. Natural/Tone/Rewrite use a plain first-person user message with the detected language and no system prompt; the old prompt produced tool calls for 45 of 48 Tone/Rewrite requests. The sanitizer rejects chat openers ("Sure,", "You're welcome").

- Selection capture falls back to a synthetic Command-C when an app does not expose its selection through Accessibility (common in Chromium web views such as Teams). The fallback runs only when the source app is frontmost and restores the clipboard. Clipboard-captured selections are revalidated by copying again before Replace.
- Replace hides the editor, waits for the source app to become frontmost, posts Command-V through the HID event tap, restores the clipboard and marks Draft's paste content as transient. Accessibility replacements accept a recreated web-view element only when range and full value still match.
- Results keep the selection's leading and trailing whitespace so Replace does not join words or paragraphs. Replace is disabled when the model suggests no changes.
- Offline prompt now labels the input ("Text to correct:") with a trailing newline. Output sanitizer drops reasoning, heading lines and trailing "(Corrected...)" notes, and rejects tool-call tokens or much longer output (the model answering the text). Evaluation on 14 sentences x3: 36/42 correct, 0 junk outputs, 6 explicit rejections. The previous prompt answered questions such as "Can you send me the files...?" instead of correcting them.
- An empty `<think></think>` assistant prefill was tested and rejected: it produced tool calls and loops (8-9/32).
- llama-server runs with `--cache-ram 0` (default prompt cache allowed up to 8 GiB). Draft writes `local-engine.pid` and stops an orphaned llama-server on the next launch after verifying its executable path.
- Model download verifies the SHA-256 published for the pinned revision.
- Full editor: Load model button when offline is unloaded, Command-Return for Replace (or Copy), Escape closes the panel, panel opens on the screen with the pointer. Settings refresh the Accessibility status when Draft becomes active.
- Fixed the signing script: the default ad-hoc cdhash requirement made macOS drop the Accessibility grant on every rebuild.

- Built a static Metal llama.cpp runtime without Homebrew dylib dependencies. Local model is installed in `~/Library/Application Support/Draft/Models` and stays unloaded until requested.
- Replaced the local combined JSON correction/explanation flow with direct revision output. The small model confused output fields and gave incorrect grammar explanations. Explanations are cloud-only; local grammar bypasses style examples.
- Verified approximately 1.7 GB process RSS, 1.6-second warmed model load, and 0.5–3-second corrections on two short examples. Unload termination is tested.
- Added a Codex Run action, build/runtime scripts, focused tests, README and verification notes.
- Verified real offline generation and load/unload through the native UI. Fixed a shortcut conflict in the menu and improved the diff display for contractions. SIGTERM now performs normal app cleanup during rebuilds.

## Preferences and constraints

- All project artifacts and UI copy in English. Conversation with the user in Italian.
- No em dashes in generated text or project prose. Apply the unslop skill.
- On-demand assistance only. Menu bar residence with no Dock icon is intentional.
- Default shortcut Control + Option + D, configurable in Settings.
- The bubble must never activate Draft or steal focus from the source app. Keep it minimal: no header, no spinner.
- Direct items in other apps' context menus are not possible on macOS; Services is the right-click path.
- Use GPT-6 Luna with low reasoning for Codex. Fast mode is optional and defaults off because it consumes more credits. Preferred local model is LFM2.5-2.6B QAD Q4_0.
- Use Grok 4.7 Low Fast for Cursor. Its CLI login is separate from Draft's Codex sign-in. Keep Cursor's tool-blocking hook in its isolated workspace.
- Read selected text only on explicit invocation. Validate the source selection before pasting. Preserve the clipboard unless it changed externally.
- User primarily writes in browser social editors, Teams and ChatGPT.
- Profile is stored locally. Enabled preferences/examples are included in cloud requests. Remember examples only on explicit action.
- Keep Zer0codestuff as the sole GitHub commit author. Never add agent signatures or Co-authored-by trailers.
- Public releases target `Zer0codestuff/Draft` and use MIT for Draft's code. Do not apply this license to model weights or upstream dependencies.

## Do not

- Do not monitor typing, auto-correct, or send text continuously.
- Do not silently switch from offline to cloud.
- Do not load the local model at launch or after downloading it.
- Do not re-enable local grammar explanations without evaluating their factual accuracy. Do not claim that unchanged model output proves the original text is correct.
- Do not send raw selected text to the local model without the input label, and do not relax the local output sanitizer without re-running a prompt evaluation that includes questions and requests.
- Do not reintroduce an "editor" system prompt for offline Natural/Tone/Rewrite or drop the token ban without re-evaluating (tool calls return).
- Do not bring back the large window as the default surface, and do not activate Draft from the bubble.
- Do not put an opaque title strip above the full editor's glass background.
- Do not offer Undo after a paste that Accessibility shows did not land.
- Do not use the empty-think assistant prefill for the local model.
- Do not send synthetic Command-C to an app that is not frontmost, and do not steal focus to copy.
- Do not execute tools requested by the writing model or import user Codex projects/configuration.
- Do not run Cursor in the user's project directory, remove its `preToolUse` deny hook, or route offline requests to Cursor.
- Do not claim universal compatibility with every text editor.
- Do not add dashboards, decorative colors, raster assets or a chat interface without a concrete need.
- Do not publish, create a remote repository or push this new project without an explicit target.
- Do not call the DMG notarized, claim testing on Intel/older macOS/other chips, or overwrite an existing release asset without explicit authorization.

## Next checks

Draft's Codex sign-in and one GPT-6 Luna Low correction with Fast requested are verified, but the server did not report the effective tier. Codex currently has usage available, so the automatic Cursor fallback has not been exercised live. Codex cancellation and the bubble, capture and Replace still need checks in the user's real apps (Safari/browser social editors, Teams, ChatGPT) and via Services, without sending messages. The paste-confirmation failure path is untested. Local language quality remains experimental; offline Tone/Rewrite shows Italian meaning shifts and occasional answers, and questions are often rejected offline. Synthetic shortcuts use ANSI key codes for C and V. Login-item behavior is unverified. This is an ad-hoc signed development build, not a notarized distribution. API-key and Claude integrations remain future work.
