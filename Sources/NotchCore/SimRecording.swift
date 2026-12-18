import Foundation
import Synchronization

/// A running `simctl io recordVideo`. It records until SIGINT and finalizes the movie on the
/// way out, so it cannot go through `ProcessRunner`, which stops children with SIGTERM.
@MainActor
public final class SimRecording {
    public let file: URL
    private let process: Process
    private let exitCode: AsyncStream<Int32>
    private let errorOutput = ErrorOutput()
    /// simctl keeps processing in-flight frames after SIGINT; a stuck one is stopped after this.
    static let finishTimeout: Duration = .seconds(15)

    /// `command` is the executable and the arguments before `io`; tests pass a fake script.
    public init(
        udid: String, file: URL, command: [String] = [Simctl.xcrun, "simctl"]
    ) throws {
        self.file = file
        process = Process()
        process.executableURL = URL(fileURLWithPath: command[0])
        process.arguments =
            Array(command.dropFirst())
            + ["io", udid, "recordVideo", "--codec=h264", "--force", file.path]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        let stderr = Pipe()
        process.standardError = stderr
        // Drained as it arrives: reading to EOF would wait on any helper that inherited it.
        stderr.fileHandleForReading.readabilityHandler = { [errorOutput] handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil }
            errorOutput.data.withLock { $0.append(data) }
        }
        let (stream, continuation) = AsyncStream<Int32>.makeStream()
        exitCode = stream
        process.terminationHandler = { finished in
            continuation.yield(finished.terminationStatus)
            continuation.finish()
        }
        do {
            try process.run()
        } catch {
            throw SimctlError.xcodeMissing
        }
    }

    /// Stops the recording and returns the finished movie.
    public func stop() async throws -> URL {
        if process.isRunning { process.interrupt() }
        let process = process
        let watchdog = Task {
            try await Task.sleep(for: Self.finishTimeout)
            process.terminate()
        }
        defer { watchdog.cancel() }
        var code: Int32 = -1
        for await status in exitCode { code = status }
        try? await Task.sleep(for: .milliseconds(50))
        let message = String(decoding: errorOutput.data.withLock { $0 }, as: UTF8.self)
        guard code == 0, FileManager.default.fileExists(atPath: file.path) else {
            let line = message.split(separator: "\n").last.map(String.init)
            throw SimctlError.failed(line ?? "Recording stopped with code \(code)")
        }
        return file
    }
}

private final class ErrorOutput: Sendable {
    let data = Mutex(Data())
}
