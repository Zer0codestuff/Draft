# Verification

Recorded on September 24, 2026. Target machine: user's Apple M4 with 16 GB RAM. Swift 6.4, macOS 27.

## October 2 public release packaging

- Built Draft 0.1.0 in release mode and a separate portable llama.cpp runtime with `GGML_NATIVE=OFF` and no embedded or downloaded web UI. The native local runtime remains separate.
- Inspected the packaged binaries: both are arm64 and declare a macOS 14 deployment target. The previous native runtime required macOS 27. No Intel or earlier-macOS launch was tested.
- Both binaries link only to Apple system libraries/frameworks. Strict signature verification passed for each executable and for the app bundle copied from the mounted DMG. Signing is ad hoc; there is no Developer ID signature or notarization.
- Created the compressed DMG with Draft.app, an Applications shortcut, installation instructions, MIT license and third-party notices. Mounted it read-only, copied out the app and confirmed the copied app launches as a running Draft process. This local check does not simulate Gatekeeper on a quarantined internet download.
- DMG integrity verification and the accompanying SHA-256 check passed. The image contains the app bundle, Applications shortcut, installation guide and license notices. No model weights, authentication files, style profiles or development source trees are included.
- Ten core tests passed. The offline integration test passed using `llama-server` directly from the final mounted DMG: English and Italian corrections, a corrected question instead of an answer, and process termination after unload.
- In that warmed run, model load took 3.15 seconds; two short corrections took 0.66 and 0.74 seconds, with approximately 1,732 MiB runtime RSS. These examples are not a language-quality or cross-device benchmark.

These checks do not extend the editor compatibility, account-fallback or login-item evidence below.

## September 25 additions

- Codex Fast mode was added as a persistent setting, off by default. The installed App Server protocol supports a per-turn `serviceTierForTurn` override. With GPT-6 Luna, Low reasoning and Fast on, one full-editor correction of synthetic text completed in 3.5 seconds. The response did not expose the effective service tier, so this verifies that the request was accepted and completed, not which lane processed it. The setting and its 2.5x credit notice were inspected in the running app; Fast was turned back off after the check.
- SwiftPM build, signed app launch and ten focused core tests passed after adding Cursor routing, Liquid Glass and Codex Fast mode.
- The installed Cursor CLI is logged in and lists `grok-4.7-low-fast`. A direct CLI request and one full-editor request returned valid revisions of synthetic English text. A bubble request showed the correction and diff.
- A deliberate file-read request in a disposable workspace exposed a gap in CLI permissions: Glob could still list names. A project-level `preToolUse` hook then blocked Glob and Read before execution. Draft writes that hook into its separate Cursor workspace before each generation.
- The compact bubble's action, working and result states were inspected on macOS 27. The initial glass surface gave poor button contrast; a darker glass tint corrected it. The preview-only launch code was removed after inspection.
- The full editor was rebuilt and inspected on macOS 27 with an empty state, a working request and a completed Cursor correction of synthetic text. Its glass background covers the title area, the original text remains selectable, and the diff and footer controls remain visible. The first attempt left a clear strip above the content; extending the glass background into the safe area removed it. Zoom initially expanded across the full display and left excessive empty space; a second visual check confirmed its new 980 by 760 point frame limit.
- Codex-to-Cursor automatic fallback was not exercised live because Codex currently has remaining usage. The limit-error classifier passed focused positive and negative tests.

## Passed

- SwiftPM build without warnings and ad-hoc signed `.app` launch. The designated requirement is `identifier "com.gabrielemonni.draft"`; after one grant, Accessibility stayed valid across a rebuild.
- Nine core tests: malformed/truncated response rejection, Unicode and paragraph preservation, disabled-style privacy, bounded examples, local reasoning-marker filtering, local note stripping and answer rejection, local style-action chat-reply rejection and prompt language, edge whitespace preservation, and diff reconstruction.
- Real offline integration test through `LocalEngine`: English and Italian corrections, a question that must be corrected or rejected (it was rejected), process termination after unload.
- Codex App Server with Draft's own sign-in: a real request reached the service and returned the account's usage-limit error, which the editor displayed without changing the text.
- Runtime dynamic-link inspection: Apple system libraries/frameworks only, no Homebrew dylib dependency.

## End-to-end checks with Accessibility granted

Driven with system-level synthetic key events and Accessibility reads. Synthetic sample sentences only.

| Check | App | Result |
| --- | --- | --- |
| Global shortcut Control + Option + D | TextEdit | Opens the editor with the selection, "Selected in TextEdit" |
| Shortcut without permission | TextEdit | Editor opens with the Allow Accessibility message |
| Offline Load model from the editor, correction, diff | TextEdit | Passed |
| Replace | TextEdit | Text replaced, trailing newline kept, clipboard restored |
| Undo after Replace | TextEdit | Original text restored |
| Selection changed before Replace | TextEdit | Rejected with "The original selection changed", document untouched |
| Command-C fallback capture | Test editor hiding its selection from Accessibility | Captured, clipboard restored |
| Fallback Replace with re-copy validation | Same test editor | Text replaced, clipboard restored (traced change by change) |
| Escape closes the editor | Draft | Passed |
| Orphaned llama-server after a crash | Draft relaunch | Stopped about 3 seconds after launch; a non-llama process named in the PID file was left running |

### Compact bubble (overlay)

| Check | App | Result |
| --- | --- | --- |
| Shortcut opens the bubble under the selection; TextEdit stays frontmost | TextEdit | Passed |
| Key 1 runs Fix grammar; Codex usage-limit error shown inside the bubble | TextEdit | Passed |
| Load model from the bubble, offline Fix grammar, diff in the bubble | TextEdit | Passed |
| Return replaces, clipboard preserved, bubble closes | TextEdit | Passed |
| Instant grammar mode: replaced at once; Undo restored the original | TextEdit | Replaced in 6 runs (1 after adding paste confirmation), Undo passed 3 of 3; 2 earlier runs in one app session reported "Replaced" while the text was unchanged and did not reproduce |
| Tone row (key 3), Escape back to actions, Rewrite row (key 4) with typed instruction and Return | TextEdit | Passed after a focus fix |
| Offline Rewrite "make it polite and short" | TextEdit | Real rewrite shown with diff |
| Bubble options menu opens without closing the bubble; Open full editor | Draft | Passed; editor receives keys (Escape closes it) while TextEdit stays frontmost |

Findings: `canReplace` was checked while the request was still busy, so instant grammar mode could never replace; fixed. The two unexplained "Replaced" results led to paste confirmation: after pasting, Draft reads the field through Accessibility and treats an unchanged value as an error, so Undo cannot revert an earlier user edit. The Rewrite field ignored focus requested on appear; focus is now requested after the panel becomes key. macOS refused to activate Draft from the bubble even after a real mouse click, so the full editor is now a non-activating panel that still takes keyboard focus.

Not checked: real browser social editors, Teams and ChatGPT (avoided sending messages), macOS Services menu entries, login item, the failure path of paste confirmation (no app refused the paste during testing).

## Offline measurements

LFM2.5-2.6B QAD Q4_0, current labeled prompt, `--cache-ram 0`:

| Measurement | Observed |
| --- | --- |
| Model load with disk/cache warmed | 1.58 seconds |
| English request | 0.32 seconds (previous prompt: 2 to 3 seconds, with visible reasoning) |
| Italian request | 0.38 seconds |
| Model process resident memory | about 1,709 to 1,717 MiB (unchanged by `--cache-ram 0` for short requests; it bounds long sessions) |
| Unload | Owned process exited; subsequent generation rejected |

These are functional examples, not a language-quality benchmark. RSS is the model process's resident memory and does not represent all macOS file cache or the full system memory footprint.

## Local prompt evaluation

14 sentences (English and Italian grammar errors, plus questions and requests), 3 samples each at temperature 0.1:

| Variant | Correct | Junk that would be pasted |
| --- | --- | --- |
| Previous prompt, raw text | 30/32 on a smaller set, but outputs included reasoning and notes | several |
| Raw text plus trailing newline | 28/42 | 12 |
| Stricter "proofreader" system prompt | 20/42 | 17 |
| Text in `<text>` tags | 12/42 | 15 |
| Empty `<think></think>` prefill | 8 to 9/32 (tool calls, loops) | many |
| **"Text to correct:" label plus sanitizer (shipped)** | **36/42** | **0**, 6 explicit rejections |

### Offline Natural, Tone and Rewrite

8 messages (6 English, 2 Italian; mostly requests and questions typical of chat), temperature 0.1, one sample each:

| Variant | Outcome |
| --- | --- |
| Previous "writing editor" system prompt plus "Text to edit:" | 45 of 48 Tone/Rewrite outputs were tool calls (`<|tool_call_start|>`), rejected by the sanitizer |
| Same prompt, tool-call and `<think>` tokens banned | No tool calls; many outputs unchanged, 2 answers ("Sure, I'll...", "I don't see a table") |
| One example pair in the prompt | Leaked example content into answers; rejected |
| **Plain first-person request, detected language, "Do not answer it", tokens banned (shipped)** | Real tone and rewrite changes in most cases; language kept in all cases; remaining issues: a "Sure, here is:" preamble (stripped), "You're welcome" replies to a thank-you message (now rejected), some Italian meaning shifts |

The token ban on the unchanged grammar prompt (8 sentences, 2 samples each) removed one tool-call rejection and otherwise matched or improved the output. Token IDs are resolved through the server's tokenizer after load, so another GGUF never gets wrong IDs banned.

The previous prompt answered questions such as "Can you send me the files that I have ask you?" with an assistant reply. The shipped version rejects them with an explicit message. A single retry never recovered a rejected case, so it is not used. Temperature 0 did not improve accuracy.

## Findings that changed the implementation

- The combined local correction/explanation JSON sometimes returned the uncorrected sentence and made incorrect claims about Italian auxiliaries. Explanations are cloud-only.
- The model's chat template always opens a `<think>` block; `--reasoning-budget 0` does not reliably close it. The sanitizer keeps only text after the last `</think>`.
- The default ad-hoc signature requirement (cdhash) made macOS drop Accessibility after each rebuild.
- Models trim output, so replacing a selection that ended with a newline joined paragraphs. Edge whitespace is now restored.

## Pending user-dependent checks

- Codex cancellation during a real request.
- A real Codex usage-limit event to verify the automatic Cursor fallback and its notice.
- Capture and Replace in the user's browser social editors, Teams and ChatGPT.
- Login-item behavior after enabling Open at login.

No universal application compatibility is claimed. The successful cloud editing checks described above used synthetic text.
