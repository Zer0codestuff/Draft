import XCTest
import Darwin
import DraftCore
@testable import Draft

final class OfflineTests: XCTestCase {
    @MainActor func testRealLocalCorrectionsAndUnload() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let model = environment["DRAFT_TEST_MODEL"], let runtime = environment["DRAFT_TEST_RUNTIME"] else {
            throw XCTSkip("Set DRAFT_TEST_MODEL and DRAFT_TEST_RUNTIME to run real offline inference.")
        }
        let engine = LocalEngine()
        defer { engine.unload() }
        let start = Date()
        try await engine.load(modelPath: model, runtimePath: runtime)
        print("Offline load: \(Date().timeIntervalSince(start)) seconds")
        XCTAssertEqual(engine.state, .ready)
        for source in ["She don't have time today.", "Ieri ho andato al supermercato."] {
            let request = WritingRequest(text: source, action: .grammar)
            let started = Date()
            let result = try await engine.generate(request)
            print("Offline correction: \(source) => \(result.text); explanation: \(result.explanation); \(Date().timeIntervalSince(started)) seconds; RSS \(engine.memoryMB) MB")
            XCTAssertNotEqual(result.text, source)
            if source.hasPrefix("She") { XCTAssertTrue(result.text.contains("doesn't") || result.text.contains("does not")) }
            else { XCTAssertTrue(result.text.contains("sono andat")) }
        }
        // Questions must be corrected or rejected, never answered and offered as a revision.
        do {
            let result = try await engine.generate(WritingRequest(text: "Can you send me the files that I have ask you?", action: .grammar))
            print("Offline question: \(result.text)")
            XCTAssertTrue(result.text.hasPrefix("Can you send me the files"))
        } catch WritingError.localRejected { print("Offline question: rejected") }
        let pid = try XCTUnwrap(engine.processID)
        engine.unload()
        for _ in 0..<30 {
            if kill(pid, 0) != 0 { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertNotEqual(kill(pid, 0), 0, "Unload must terminate the model process and release its allocations.")
        XCTAssertEqual(engine.state, .off)
        do {
            _ = try await engine.generate(.init(text: "Text", action: .grammar))
            XCTFail("An unloaded engine must reject requests.")
        } catch { XCTAssertTrue(error.localizedDescription.contains("Load your offline model")) }
    }
}
