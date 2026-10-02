import Foundation
import Observation
import DraftCore

@MainActor @Observable final class CodexClient {
    var account = "Not connected"
    var connected = false
    var loginURL: URL?
    var models: [String] = []
    private var process: Process?
    private var input: FileHandle?
    private var output: FileHandle?
    private var buffer = Data()
    private var nextID = 0
    private var pending: [Int: CheckedContinuation<[String: Any], Error>] = [:]
    private var activeThread: String?
    private var resultWaiter: CheckedContinuation<String, Error>?
    private var finalText = ""
    private var generationTimeout: Task<Void, Never>?
    private var starting: Task<Void, Error>?

    func start(path: String) async throws {
        if let starting { return try await starting.value }
        if process?.isRunning == true { return }
        let task = Task { @MainActor in try await self.launch(path: path) }
        starting = task
        defer { starting = nil }
        try await task.value
    }

    private func launch(path: String) async throws {
        guard let executable = AppPaths.executable("codex", configured: path) else {
            throw WritingError.message("Codex CLI was not found. Choose the Codex executable in Settings.")
        }
        let p = Process(), stdin = Pipe(), stdout = Pipe()
        p.executableURL = executable
        p.arguments = ["app-server", "--listen", "stdio://", "-c", "features.shell_tool=false", "-c", "features.code_mode=false", "-c", "web_search=\"disabled\""]
        var environment = ProcessInfo.processInfo.environment
        environment["CODEX_HOME"] = AppPaths.directory("Codex").path
        environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:" + (environment["PATH"] ?? "")
        environment.removeValue(forKey: "OPENAI_API_KEY")
        p.environment = environment
        p.currentDirectoryURL = AppPaths.directory("Session")
        p.standardInput = stdin; p.standardOutput = stdout; p.standardError = FileHandle.nullDevice
        process = p; input = stdin.fileHandleForWriting; output = stdout.fileHandleForReading
        stdout.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            Task { @MainActor [weak self] in self?.receive(data) }
        }
        p.terminationHandler = { [weak self] ended in
            Task { @MainActor [weak self] in
                guard let self, self.process === ended else { return }
                self.stop(error: WritingError.message("Codex stopped. Reconnect in Settings."))
            }
        }
        do {
            try p.run()
            _ = try await request("initialize", ["clientInfo": ["name": "draft", "title": "Draft", "version": "0.1.0"]])
            try send(["method": "initialized"])
            try await refreshAccount()
            if let response = try? await request("model/list", [:]), let data = response["data"] as? [[String: Any]] {
                models = data.compactMap { $0["id"] as? String }
            }
        } catch { stop(error: error); throw error }
    }

    func refreshAccount() async throws {
        let response = try await request("account/read", ["refreshToken": false])
        if let value = response["account"] as? [String: Any] {
            connected = true
            account = (value["email"] as? String) ?? "Connected to Codex"
            if let plan = value["planType"] as? String { account += " · " + plan.capitalized }
        } else { connected = false; account = "Not connected" }
    }

    func login(path: String) async throws -> URL {
        try await start(path: path)
        let result = try await request("account/login/start", ["type": "chatgpt"])
        guard let address = result["authUrl"] as? String, let url = URL(string: address) else {
            throw WritingError.message("Codex did not provide a sign-in link.")
        }
        loginURL = url
        return url
    }

    func logout() async throws {
        _ = try await request("account/logout", [:]); connected = false; account = "Not connected"; loginURL = nil
    }

    func generate(_ value: WritingRequest, path: String, model: String, effort: String, fastMode: Bool) async throws -> WritingResult {
        try await start(path: path)
        guard connected else { throw WritingError.message("Connect your ChatGPT account in Settings → Models, then try again.") }
        try Task.checkCancellation()
        let response = try await request("thread/start", [
            "model": model, "ephemeral": true, "sandbox": "read-only", "approvalPolicy": "never",
            "cwd": AppPaths.directory("Session").path,
            "baseInstructions": value.systemPrompt,
            "developerInstructions": "This is a text transformation task. Tools are prohibited. Return only the requested JSON.",
            "config": ["features.shell_tool": false, "features.code_mode": false, "web_search": "disabled"]
        ])
        guard let thread = response["thread"] as? [String: Any], let id = thread["id"] as? String else { throw WritingError.invalidResponse }
        try Task.checkCancellation()
        activeThread = id; finalText = ""
        let raw: String = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                resultWaiter = continuation
                generationTimeout = Task { [weak self] in
                    try? await Task.sleep(for: .seconds(120))
                    guard !Task.isCancelled else { return }
                    self?.stop(error: WritingError.message("Codex took too long. Try a shorter selection."))
                }
                Task { [weak self] in
                    guard let self else { return }
                    do {
                        _ = try await self.request("turn/start", [
                            "threadId": id,
                            "input": [["type": "text", "text": value.userPrompt]],
                            "effort": effort,
                            "serviceTierForTurn": fastMode ? "fast" : "default",
                            "outputSchema": WritingRequest.schema
                        ])
                    } catch { if self.activeThread == id { self.finish(.failure(error)) } }
                }
            }
        } onCancel: { Task { @MainActor [weak self] in self?.stop(error: CancellationError()) } }
        return try WritingResult.parse(raw)
    }

    func stop(error: Error = CancellationError()) {
        output?.readabilityHandler = nil; output = nil
        let p = process; process = nil; input = nil; buffer = Data()
        if p?.isRunning == true { p?.terminate() }
        let all = pending; pending.removeAll()
        all.values.forEach { $0.resume(throwing: error) }
        finish(.failure(error))
    }

    private func finish(_ result: Result<String, Error>) {
        generationTimeout?.cancel(); generationTimeout = nil
        let waiter = resultWaiter; resultWaiter = nil; activeThread = nil
        waiter?.resume(with: result)
    }

    private func request(_ method: String, _ params: [String: Any]) async throws -> [String: Any] {
        nextID += 1; let id = nextID
        return try await withCheckedThrowingContinuation { continuation in
            pending[id] = continuation
            do { try send(["id": id, "method": method, "params": params]) }
            catch { pending.removeValue(forKey: id)?.resume(throwing: error) }
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(30))
                self?.pending.removeValue(forKey: id)?.resume(throwing: WritingError.message("Codex did not respond to \(method). Reconnect and try again."))
            }
        }
    }

    private func send(_ message: [String: Any]) throws {
        guard let input else { throw WritingError.message("Codex is not running.") }
        var data = try JSONSerialization.data(withJSONObject: message); data.append(10)
        try input.write(contentsOf: data)
    }

    private func receive(_ data: Data) {
        guard !data.isEmpty else { return }
        buffer.append(data)
        while let end = buffer.firstIndex(of: 10) {
            let line = buffer[..<end]; buffer.removeSubrange(...end)
            guard let message = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { continue }
            if let id = message["id"] as? Int, message["method"] == nil {
                if let error = message["error"] as? [String: Any] { pending.removeValue(forKey: id)?.resume(throwing: WritingError.message(error["message"] as? String ?? "Codex request failed.")) }
                else { pending.removeValue(forKey: id)?.resume(returning: message["result"] as? [String: Any] ?? [:]) }
                continue
            }
            // Reject every server-initiated tool or approval request.
            if let id = message["id"], message["method"] != nil {
                try? send(["id": id, "error": ["code": -32601, "message": "Draft does not execute tools."]]); continue
            }
            let method = message["method"] as? String ?? ""
            let params = message["params"] as? [String: Any] ?? [:]
            if method == "account/login/completed" || method == "account/updated" {
                Task { try? await self.refreshAccount() }
                if params["success"] as? Bool == true { loginURL = nil }
            }
            guard let activeThread, params["threadId"] as? String == activeThread else { continue }
            if method == "item/completed", let item = params["item"] as? [String: Any], item["type"] as? String == "agentMessage" {
                finalText = item["text"] as? String ?? ""
            }
            if method == "turn/completed", let turn = params["turn"] as? [String: Any] {
                if turn["status"] as? String == "completed", !finalText.isEmpty { finish(.success(finalText)) }
                else {
                    let error = turn["error"] as? [String: Any]
                    finish(.failure(WritingError.message(error?["message"] as? String ?? "The request did not complete. Try again.")))
                }
            }
        }
    }
}
