# Install Draft 0.1.0

Draft is a menu bar writing assistant for English and Italian.

## Requirements

- An Apple Silicon Mac. This DMG contains arm64 binaries and does not support Intel Macs.
- macOS 14 or newer is the build target. This release was tested on an Apple M4 with 16 GB RAM running macOS 27. Earlier macOS versions and other Apple Silicon chips have not been tested.
- Internet access and an installed Codex CLI or Cursor CLI for cloud editing. Offline editing needs an initial model download of approximately 1.6 GB, or a compatible model file you already have.

## Install

1. Download `Draft-0.1.0-arm64.dmg` from https://github.com/Zer0codestuff/Draft/releases/tag/v0.1.0.
2. Open the DMG and drag Draft.app to Applications.
3. Eject the DMG and open Draft from Applications. Its icon appears in the menu bar.

This preview release is ad-hoc signed and is not notarized by Apple. macOS may block the first launch. After trying to open Draft, go to System Settings > Privacy & Security > Open Anyway, then confirm Open. Follow this only for a copy downloaded from the official repository that you trust. Apple's instructions: https://support.apple.com/en-us/102445.

## First use

1. Open Draft's Settings from the menu bar. Enable Draft in System Settings > Privacy & Security > Accessibility to use selected text in other apps. You can paste text into the full editor without this permission.
2. Choose an engine in Settings > Models. Codex uses Connect ChatGPT; Cursor uses the installed CLI's login. For Offline, download or choose a GGUF file, then click Load model. The model stays unloaded until you ask to load it.
3. Select text in another app and press Control + Option + D.
4. Choose Fix grammar, Natural, Tone or Rewrite. Review the changes, then press Return to replace the selection or click Copy.

The offline runtime is included. Model weights, cloud clients, account credentials and style profiles are not included.

## Verify the download

Download `Draft-0.1.0-arm64.dmg.sha256` into the same folder as the DMG, then run:

```sh
shasum -a 256 -c Draft-0.1.0-arm64.dmg.sha256
```

## Uninstall

Quit Draft from its menu bar menu, then remove Draft.app from Applications. Settings and downloaded models remain in `~/Library/Application Support/Draft`; delete that folder if you also want to remove those files. Draft's preferences are stored by macOS under the `com.gabrielemonni.draft` domain. Cursor authentication and sessions belong to its external CLI and are not removed with Draft.

Features, privacy details and current limits: https://github.com/Zer0codestuff/Draft.
