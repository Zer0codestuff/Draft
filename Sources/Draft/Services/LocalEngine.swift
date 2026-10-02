import Foundation
import Observation
import Darwin
import DraftCore

@MainActor @Observable final class LocalEngine {
    enum State: String { case off = "Off", loading = "Loading", ready = "Ready" }
    var state: State = .off
    var memoryMB: Int = 0
    var error: String?
    private var process: Process?
    private var baseURL: URL?
    private var token = ""
    private var monitor: Task<Void, Never>?
    private var lastUse = Date()
    private var inFlight = false
    var processID: Int32? { process?.processIdentifier }
    private var generationID = UUID()
    private var bannedTokens: [Int] = []
    var idleMinutes = 5

    func load(modelPath: String, runtimePath: String = "") async throws {
        guard state == .off else { return }
        guard let executable = AppPaths.executable("llama-server", configured: runtimePath) else { throw WritingError.message("The offline runtime is missing. Run script/setup_runtime.sh and rebuild Draft.") }
        guard FileManager.default.fileExists(atPath: modelPath) else { throw WritingError.message("Download or choose a GGUF model in Settings → Models first.") }
        let id = UUID(); generationID = id
        let port = Int.random(in: 49152...64000)
        let url = URL(string: "http://127.0.0.1:\(port)")!
        let p = Process()
        token = UUID().uuidString
        p.executableURL = executable
        // The server's prompt cache defaults to 8 GiB of RAM. Draft sends short, unrelated requests, so it is disabled.
        p.arguments = ["--model", modelPath, "--host", "127.0.0.1", "--port", String(port), "--api-key", token, "--ctx-size", "8192", "--parallel", "1", "--n-gpu-layers", "99", "--threads", "4", "--no-webui", "--reasoning-budget", "0", "--cache-ram", "0"]
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        p.terminationHandler = { [weak self] ended in
            Task { @MainActor [weak self] in
                guard let self, self.process === ended else { return }
                self.error = "The offline engine stopped. Check the model file and try loading it again."
                self.unload()
            }
        }
        state = .loading; error = nil; process = p; baseURL = url
        do {
            try p.run()
            try? String(p.processIdentifier).write(to: Self.pidFile, atomically: true, encoding: .utf8)
            for _ in 0..<120 {
                try Task.checkCancellation()
                guard generationID == id, p.isRunning else { throw CancellationError() }
                var request = URLRequest(url: url.appendingPathComponent("health")); request.timeoutInterval = 1
                request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
                if let (_, response) = try? await URLSession.shared.data(for: request), (response as? HTTPURLResponse)?.statusCode == 200 {
                    bannedTokens = await specialTokenIDs(url: url, pieces: ["<|tool_call_start|>", "<think>"])
                    guard generationID == id else { throw CancellationError() }
                    state = .ready; lastUse = Date(); startMonitoring(); return
                }
                try await Task.sleep(for: .milliseconds(500))
            }
            throw WritingError.message("The local model did not load within a minute. Try again or choose a smaller model.")
        } catch {
            if generationID == id { unload() }
            throw error
        }
    }

    func unload() {
        generationID = UUID(); monitor?.cancel(); monitor = nil
        let p = process; process = nil
        if p != nil { try? FileManager.default.removeItem(at: Self.pidFile) }
        if let p, p.isRunning {
            p.terminate()
            Task {
                try? await Task.sleep(for: .seconds(2))
                if p.isRunning { kill(p.processIdentifier, SIGKILL) }
            }
        }
        state = .off; memoryMB = 0; baseURL = nil; token = ""; inFlight = false; bannedTokens = []
    }

    /// Looks up special tokens in the loaded model's own vocabulary, so a different GGUF never gets the wrong IDs banned.
    private func specialTokenIDs(url: URL, pieces: [String]) async -> [Int] {
        var ids: [Int] = []
        for piece in pieces {
            var request = URLRequest(url: url.appendingPathComponent("tokenize"))
            request.httpMethod = "POST"; request.timeoutInterval = 2
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            request.httpBody = try? JSONSerialization.data(withJSONObject: ["content": piece, "parse_special": true, "with_pieces": true])
            guard let (data, _) = try? await URLSession.shared.data(for: request),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let tokens = object["tokens"] as? [[String: Any]], tokens.count == 1,
                  tokens[0]["piece"] as? String == piece, let id = tokens[0]["id"] as? Int else { continue }
            ids.append(id)
        }
        return ids
    }

    func generate(_ value: WritingRequest) async throws -> WritingResult {
        guard state == .ready else { throw WritingError.message("Load your offline model from the menu bar or Settings first.") }
        guard (value.localSystemPrompt + value.localUserPrompt).utf8.count < 18_000 else { throw WritingError.message("This selection and style context are too long for the offline model. Shorten the selection or your style examples.") }
        let id = generationID
        inFlight = true; lastUse = Date()
        defer { inFlight = false; lastUse = Date() }
        let raw = try await completion(system: value.localSystemPrompt, user: value.localUserPrompt, limit: 3000)
        let revised = try WritingRequest.cleanLocalText(raw, original: value.text, action: value.action)
        guard generationID == id else { throw CancellationError() }
        return WritingResult(text: revised, explanation: "")
    }

    private func completion(system: String, user: String, limit: Int) async throws -> String {
        guard let baseURL else { throw CancellationError() }
        var request = URLRequest(url: baseURL.appendingPathComponent("v1/chat/completions"))
        request.httpMethod = "POST"; request.timeoutInterval = 120
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        var messages = [["role": "user", "content": user]]
        if !system.isEmpty { messages.insert(["role": "system", "content": system], at: 0) }
        var body: [String: Any] = ["messages": messages, "temperature": 0.1, "max_tokens": limit, "stream": false]
        // The model sometimes starts a tool call or a reasoning block instead of the revision. Banning both tokens
        // removed those failures in testing without changing correct grammar output.
        if !bannedTokens.isEmpty { body["logit_bias"] = Dictionary(uniqueKeysWithValues: bannedTokens.map { (String($0), -100) }) }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: request)
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { throw WritingError.message("The local model could not complete this request. Try a shorter selection.") }
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = object["choices"] as? [[String: Any]], let first = choices.first,
              first["finish_reason"] as? String != "length",
              let message = first["message"] as? [String: Any], let text = message["content"] as? String else { throw WritingError.invalidResponse }
        return text
    }

    private static var pidFile: URL { AppPaths.support.appendingPathComponent("local-engine.pid") }

    /// Stops a model process left behind if Draft crashed or was force-quit, so it does not keep holding memory.
    static func stopOrphanedEngine() {
        guard let text = try? String(contentsOf: pidFile, encoding: .utf8), let pid = Int32(text.trimmingCharacters(in: .whitespacesAndNewlines)) else { return }
        try? FileManager.default.removeItem(at: pidFile)
        var buffer = [CChar](repeating: 0, count: 4096)
        // Verify the executable so a reused process ID never terminates an unrelated process.
        guard pid > 0, proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0, String(cString: buffer).hasSuffix("/llama-server") else { return }
        kill(pid, SIGTERM)
    }

    private func startMonitoring() {
        monitor?.cancel()
        monitor = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, let p = self.process, p.isRunning else { return }
                var info = proc_taskinfo()
                let count = proc_pidinfo(p.processIdentifier, PROC_PIDTASKINFO, 0, &info, Int32(MemoryLayout<proc_taskinfo>.size))
                if count > 0 { self.memoryMB = Int(info.pti_resident_size / 1_048_576) }
                if !self.inFlight, self.idleMinutes > 0, Date().timeIntervalSince(self.lastUse) >= Double(self.idleMinutes * 60) { self.unload(); return }
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }
}
