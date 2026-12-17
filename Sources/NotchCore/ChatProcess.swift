import Darwin
import Foundation
import Synchronization

public enum ChatProcessError: LocalizedError, Equatable {
    case spawnFailed(executable: String, code: Int32)
    case pipeFailed(code: Int32)

    public var errorDescription: String? {
        switch self {
        case .spawnFailed(let executable, let code):
            "Could not start \(executable): \(String(cString: strerror(code)))"
        case .pipeFailed(let code):
            "Could not open a pipe for the chat: \(String(cString: strerror(code)))"
        }
    }
}

public struct ChatProcessExit: Equatable, Sendable {
    /// Exit code, or 128 + signal when a signal ended it (143 for SIGTERM), as a shell reports.
    public let status: Int32
    /// The tail of stderr, kept only to recognise a few CLI messages; never shown as is.
    public let stderr: String
}

/// One CLI run. The child leads its own process group, so Stop reaches anything it started.
/// stdout arrives line by line; stderr is drained so a chatty CLI never blocks on a full pipe.
public final class ChatProcess: Sendable {
    public let pid: pid_t
    public let lines: AsyncStream<String>
    private let exitTask: Task<ChatProcessExit, Never>

    static let stderrLimit = 16 * 1024
    static let killGrace: DispatchTimeInterval = .seconds(2)
    static let killGraceDuration: Duration = .seconds(2)

    public static func launch(
        executable: String, arguments: [String], directory: URL,
        environment: [String: String], input: Data
    ) throws -> ChatProcess {
        let stdin = try FDPipe.open()
        let stdout = try FDPipe.open()
        let stderr = try FDPipe.open()
        let pid: pid_t
        do {
            pid = try spawn(
                executable: executable, arguments: arguments, directory: directory,
                environment: environment, stdio: (stdin.read, stdout.write, stderr.write))
        } catch {
            [stdin.read, stdin.write, stdout.read, stdout.write, stderr.read, stderr.write]
                .forEach { close($0) }
            throw error
        }
        [stdin.read, stdout.write, stderr.write].forEach { close($0) }
        return ChatProcess(
            pid: pid, stdin: stdin.write, stdout: stdout.read, stderr: stderr.read,
            input: input)
    }

    private init(pid: pid_t, stdin: Int32, stdout: Int32, stderr: Int32, input: Data) {
        self.pid = pid
        let (lines, continuation) = AsyncStream.makeStream(of: String.self)
        self.lines = lines
        // Blocking reads and waitpid get their own threads, so they can never use up the GCD
        // pool that the rest of the app runs on.
        Thread.detachNewThread { Self.writeAll(input, to: stdin) }
        Thread.detachNewThread { Self.readLines(stdout, into: continuation) }
        let stderrText = Mutex("")
        let stderrDone = DispatchGroup()
        stderrDone.enter()
        Thread.detachNewThread {
            stderrText.withLock { $0 = Self.readTail(stderr) }
            stderrDone.leave()
        }
        exitTask = Task.detached {
            await withCheckedContinuation { continuation in
                Thread.detachNewThread {
                    var raw: Int32 = 0
                    while waitpid(pid, &raw, 0) == -1, errno == EINTR {}
                    stderrDone.wait()
                    let status = Self.shellStatus(raw)
                    continuation.resume(
                        returning: ChatProcessExit(
                            status: status, stderr: stderrText.withLock { $0 }))
                }
            }
        }
    }

    public func exit() async -> ChatProcessExit {
        await exitTask.value
    }

    /// Like `terminate`, but returns once the CLI has exited, sending SIGKILL itself at the end
    /// of the grace period: a timer would not outlive a quitting app.
    public func terminateAndWait() async {
        kill(-pid, SIGTERM)
        await withTaskGroup(of: Bool.self) { group in
            group.addTask {
                _ = await self.exit()
                return true
            }
            group.addTask {
                try? await Task.sleep(for: Self.killGraceDuration)
                return false
            }
            if await group.next() == false { kill(-self.pid, SIGKILL) }
        }
    }

    /// SIGTERM to the whole group, then SIGKILL to whatever is left after the grace period.
    public func terminate() {
        let group = -pid
        kill(group, SIGTERM)
        DispatchQueue.global().asyncAfter(deadline: .now() + Self.killGrace) {
            if kill(group, 0) == 0 { kill(group, SIGKILL) }
        }
    }

    private static func shellStatus(_ raw: Int32) -> Int32 {
        let signal = raw & 0x7F
        return signal == 0 ? (raw >> 8) & 0xFF : 128 + signal
    }

    private static func writeAll(_ data: Data, to fd: Int32) {
        // A child that exits before reading would raise SIGPIPE on the whole app.
        _ = fcntl(fd, F_SETNOSIGPIPE, 1)
        data.withUnsafeBytes { buffer in
            var offset = 0
            while offset < buffer.count {
                let written = write(fd, buffer.baseAddress! + offset, buffer.count - offset)
                if written < 0, errno == EINTR { continue }
                if written <= 0 { break }
                offset += written
            }
        }
        close(fd)
    }

    private static func readLines(_ fd: Int32, into continuation: AsyncStream<String>.Continuation)
    {
        var pending = Data()
        var chunk = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            let count = read(fd, &chunk, chunk.count)
            if count < 0, errno == EINTR { continue }
            if count <= 0 { break }
            pending.append(contentsOf: chunk[0..<count])
            while let newline = pending.firstIndex(of: 0x0A) {
                continuation.yield(
                    String(decoding: pending[pending.startIndex..<newline], as: UTF8.self))
                pending.removeSubrange(pending.startIndex...newline)
            }
        }
        if !pending.isEmpty { continuation.yield(String(decoding: pending, as: UTF8.self)) }
        close(fd)
        continuation.finish()
    }

    private static func readTail(_ fd: Int32) -> String {
        var tail = Data()
        var chunk = [UInt8](repeating: 0, count: 16 * 1024)
        while true {
            let count = read(fd, &chunk, chunk.count)
            if count < 0, errno == EINTR { continue }
            if count <= 0 { break }
            tail.append(contentsOf: chunk[0..<count])
            if tail.count > stderrLimit { tail = tail.suffix(stderrLimit) }
        }
        close(fd)
        return String(decoding: tail, as: UTF8.self)
    }
}

private struct FDPipe {
    let read: Int32
    let write: Int32

    static func open() throws -> FDPipe {
        var fds: [Int32] = [0, 0]
        guard pipe(&fds) == 0 else { throw ChatProcessError.pipeFailed(code: errno) }
        // Another spawn in the app between pipe() and close() must not inherit a write end,
        // or this pipe never reaches EOF. The spawn's dup2 clears the flag on the child's copy.
        fds.forEach { _ = fcntl($0, F_SETFD, FD_CLOEXEC) }
        return FDPipe(read: fds[0], write: fds[1])
    }
}

extension ChatProcess {
    fileprivate static func spawn(
        executable: String, arguments: [String], directory: URL,
        environment: [String: String], stdio: (Int32, Int32, Int32)
    ) throws -> pid_t {
        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        posix_spawn_file_actions_adddup2(&actions, stdio.0, STDIN_FILENO)
        posix_spawn_file_actions_adddup2(&actions, stdio.1, STDOUT_FILENO)
        posix_spawn_file_actions_adddup2(&actions, stdio.2, STDERR_FILENO)
        posix_spawn_file_actions_addchdir(&actions, directory.path)

        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        // Own process group for Stop; close every other fd; default signal handling, since the
        // app may ignore SIGPIPE and a child would inherit that.
        let flags =
            POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGDEF
            | POSIX_SPAWN_SETSIGMASK
        posix_spawnattr_setflags(&attributes, Int16(flags))
        posix_spawnattr_setpgroup(&attributes, 0)
        var allSignals = sigset_t()
        sigfillset(&allSignals)
        posix_spawnattr_setsigdefault(&attributes, &allSignals)
        var noSignals = sigset_t()
        sigemptyset(&noSignals)
        posix_spawnattr_setsigmask(&attributes, &noSignals)

        let argv = ([executable] + arguments).map { strdup($0) } + [nil]
        let envp = environment.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer {
            argv.forEach { free($0) }
            envp.forEach { free($0) }
        }
        var pid: pid_t = 0
        let code = posix_spawn(&pid, executable, &actions, &attributes, argv, envp)
        guard code == 0 else {
            throw ChatProcessError.spawnFailed(executable: executable, code: code)
        }
        return pid
    }
}
