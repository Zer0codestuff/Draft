# Third-party components

Draft's own source code is licensed under the MIT license in `LICENSE`. The components below retain their own licenses.

## Bundled offline runtime

The DMG includes a static Metal build of [llama.cpp v0.5.0](https://github.com/ggml-org/llama.cpp/tree/v0.5.0). It uses Apple system libraries and does not require Homebrew on the receiving Mac.

The original notices are included in `Draft.app/Contents/Resources/Runtime`:

| Component | License | Bundled notice |
| --- | --- | --- |
| llama.cpp and ggml | MIT | `LICENSE-llama.cpp` |
| nlohmann/json | MIT | `LICENSE-jsonhpp` |
| cpp-httplib | MIT | `LICENSE-cpp-httplib` |
| xxHash | BSD 2-Clause | `LICENSE-xxhash` |
| rotate-bits | MIT | `LICENSE-rotate-bits` |
| SHA-256 implementation by Igor Pavlov | Public domain | `LICENSE-sha256` |

`script/setup_runtime.sh` obtains the sources and original notices from the upstream release. `script/build_and_run.sh` copies them into the app before signing.

## Model weights

Model weights are not included in the repository or the DMG. The recommended LFM2.5-2.6B QAD Q4_0 model is downloaded separately from [LiquidAI's official repository](https://huggingface.co/LiquidAI/LFM2.5-2.6B-GGUF/tree/e7caca5d835a3901a8e0d63e94009429bafafdfc), at the pinned revision shown in `ModelDownload.swift`. Consult that repository for the model's license and use terms. Draft's MIT license does not apply to model weights.

## External clients

Codex CLI and Cursor CLI are optional external programs. They are not redistributed with Draft. Their accounts, service terms and usage limits are managed by their respective providers.
