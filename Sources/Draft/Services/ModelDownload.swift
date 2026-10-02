import Foundation
import Observation
import CryptoKit

@MainActor @Observable final class ModelDownload: NSObject, URLSessionDownloadDelegate {
    var progress: Double = 0
    var running = false
    var error: String?
    var completedPath: String?
    private var session: URLSession?
    private var task: URLSessionDownloadTask?
    nonisolated static let filename = "LFM2.5-2.6B-QAD-Q4_0.gguf"
    nonisolated static let address = "https://huggingface.co/LiquidAI/LFM2.5-2.6B-GGUF/resolve/e7caca5d835a3901a8e0d63e94009429bafafdfc/\(filename)"
    /// LFS object ID published by Hugging Face for the pinned revision.
    nonisolated static let sha256 = "a247afd6414918eac8e520a9e6137dc271235461ecbe1180462221d5b8d40b03"
    private var destination: URL { AppPaths.directory("Models").appendingPathComponent(Self.filename) }
    func download() {
        guard !running else { return }
        if FileManager.default.fileExists(atPath: destination.path) { completedPath = destination.path; return }
        running = true; progress = 0; error = nil
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForResource = 7200
        let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
        self.session = session
        let task = session.downloadTask(with: URL(string: Self.address)!); self.task = task; task.resume()
    }
    func cancel() { task?.cancel(); session?.invalidateAndCancel(); task = nil; session = nil; running = false }
    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        let fraction = totalBytesExpectedToWrite > 0 ? Double(totalBytesWritten) / Double(totalBytesExpectedToWrite) : 0
        Task { @MainActor in self.progress = fraction }
    }
    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        // Move the temporary file before returning from the delegate callback.
        let staged = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".gguf")
        do {
            guard (downloadTask.response as? HTTPURLResponse)?.statusCode == 200 else { throw NSError(domain: "Download", code: 1, userInfo: [NSLocalizedDescriptionKey: "The model download failed. Try again."]) }
            guard try Self.digest(of: location) == Self.sha256 else { throw NSError(domain: "Download", code: 2, userInfo: [NSLocalizedDescriptionKey: "The downloaded model did not match the published checksum. Try again."]) }
            try FileManager.default.moveItem(at: location, to: staged)
            Task { @MainActor in
                do {
                    if FileManager.default.fileExists(atPath: self.destination.path) { try FileManager.default.removeItem(at: self.destination) }
                    try FileManager.default.moveItem(at: staged, to: self.destination)
                    self.completedPath = self.destination.path; self.progress = 1; self.running = false
                } catch { self.error = error.localizedDescription; self.running = false }
                session.finishTasksAndInvalidate()
            }
        } catch { Task { @MainActor in self.error = error.localizedDescription; self.running = false }; session.finishTasksAndInvalidate() }
    }
    nonisolated static func digest(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url); defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 8 << 20), !chunk.isEmpty { hasher.update(data: chunk) }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error else { return }
        Task { @MainActor in
            self.running = false
            if (error as NSError).code != NSURLErrorCancelled { self.error = error.localizedDescription }
        }
        session.finishTasksAndInvalidate()
    }
}
