import Darwin
import Foundation

public enum SessionMessengerError: Error, Equatable, Sendable {
    case emptyMessage
    case messageTooLong(bytes: Int)
    /// The session never reported `CLAUDE_CODE_MESSAGING_SOCKET` (old hook script or old CLI).
    case noSocket
    /// The socket file is missing or nothing listens on it: the session ended or restarted.
    case sessionGone(path: String)
    case untrustedSocket(path: String, reason: String)
    case system(operation: String, path: String, errno: Int32)
}

extension SessionMessengerError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .emptyMessage:
            "The message is empty."
        case let .messageTooLong(bytes):
            "The message is \(bytes) bytes; the session accepts at most "
                + "\(SessionMessenger.maxMessageBytes)."
        case .noSocket:
            "This session has not reported a messaging socket. Update hooks/notch-hook.sh "
                + "and send one prompt in the session, then try again."
        case let .sessionGone(path):
            "The session is no longer listening at \(path). It ended or restarted."
        case let .untrustedSocket(path, reason):
            "Refused to send to \(path): \(reason)."
        case let .system(operation, path, code):
            "\(operation) on \(path) failed: \(String(cString: strerror(code)))."
        }
    }
}

/// Sends text into a running Claude Code session through its cross-session inbox socket.
/// Wire format and failure modes: docs/reply-from-notch-spike.md, route 1.
public actor SessionMessenger {
    /// The CLI refuses messages over about a million characters.
    public static let maxMessageBytes = 1_000_000
    /// Where Claude Code binds inbox sockets (`/tmp/cc-socks/<pid>.sock`), after `/tmp` resolves.
    public static let defaultSocketRoot = "/private/tmp/cc-socks"
    private static let sendTimeoutSeconds = 2
    private static let maxSocketPathBytes = MemoryLayout.size(ofValue: sockaddr_un().sun_path)

    private let socketRoot: String
    private let ownerUID: uid_t

    /// - Parameters:
    ///   - socketRoot: A resolved path prefix every socket must live under. Any directory whose
    ///     path starts with it qualifies, so `/private/tmp/cc-socks-501/` passes the default.
    ///   - ownerUID: The user the socket file must belong to.
    public init(
        socketRoot: String = SessionMessenger.defaultSocketRoot, ownerUID: uid_t = getuid()
    ) {
        self.socketRoot = socketRoot
        self.ownerUID = ownerUID
    }

    /// One newline-terminated JSON line. No auth line: the token would make the CLI treat the
    /// notch as the session's own child and drop the peer-message framing.
    public static func wireLine(for text: String) -> Data {
        let line = WireMessage(type: "user", message: .init(role: "user", content: text))
        // JSONEncoder's key order varies between runs; sorted keys keep the bytes stable.
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        // Encoding a struct of strings cannot fail.
        var data = (try? encoder.encode(line)) ?? Data()
        data.append(UInt8(ascii: "\n"))
        return data
    }

    /// Returns once the socket accepted the whole line; Claude Code may still queue it.
    public func send(_ text: String, to socketPath: String) throws(SessionMessengerError) {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw .emptyMessage
        }
        let bytes = text.utf8.count
        guard bytes <= Self.maxMessageBytes else { throw .messageTooLong(bytes: bytes) }
        let resolved = try validatedPath(socketPath)
        let descriptor = try connectSocket(resolved)
        defer { close(descriptor) }
        try writeAll(Self.wireLine(for: text), to: descriptor, path: resolved)
    }

    private func validatedPath(_ path: String) throws(SessionMessengerError) -> String {
        guard let pointer = realpath(path, nil) else {
            if errno == ENOENT { throw .sessionGone(path: path) }
            throw .system(operation: "realpath", path: path, errno: errno)
        }
        let resolved = String(cString: pointer)
        free(pointer)
        guard resolved.hasPrefix(socketRoot) else {
            throw .untrustedSocket(path: path, reason: "it is not under \(socketRoot)")
        }
        var info = stat()
        guard lstat(resolved, &info) == 0 else {
            if errno == ENOENT { throw .sessionGone(path: path) }
            throw .system(operation: "lstat", path: resolved, errno: errno)
        }
        guard info.st_mode & S_IFMT == S_IFSOCK else {
            throw .untrustedSocket(path: path, reason: "it is not a socket")
        }
        guard info.st_uid == ownerUID else {
            throw .untrustedSocket(path: path, reason: "it belongs to uid \(info.st_uid)")
        }
        guard resolved.utf8.count < Self.maxSocketPathBytes else {
            throw .untrustedSocket(path: path, reason: "the path is too long for a Unix socket")
        }
        return resolved
    }

    private func connectSocket(_ path: String) throws(SessionMessengerError) -> Int32 {
        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else {
            throw .system(operation: "socket", path: path, errno: errno)
        }
        var noSigPipe: Int32 = 1
        let intSize = socklen_t(MemoryLayout<Int32>.size)
        setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, intSize)
        // A session that stops reading must not hang the caller.
        var timeout = timeval(tv_sec: Self.sendTimeoutSeconds, tv_usec: 0)
        let timevalSize = socklen_t(MemoryLayout<timeval>.size)
        setsockopt(descriptor, SOL_SOCKET, SO_SNDTIMEO, &timeout, timevalSize)

        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path.utf8) }
        let result = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(descriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard result == 0 else {
            let code = errno
            close(descriptor)
            if code == ECONNREFUSED || code == ENOENT { throw .sessionGone(path: path) }
            throw .system(operation: "connect", path: path, errno: code)
        }
        return descriptor
    }

    private func writeAll(
        _ data: Data, to descriptor: Int32, path: String
    ) throws(SessionMessengerError) {
        var offset = 0
        while offset < data.count {
            let written = data[offset...].withUnsafeBytes {
                Darwin.write(descriptor, $0.baseAddress, $0.count)
            }
            if written < 0, errno == EINTR { continue }
            guard written > 0 else {
                let code = errno
                if code == EPIPE || code == ECONNRESET { throw .sessionGone(path: path) }
                throw .system(operation: "write", path: path, errno: code)
            }
            offset += written
        }
    }
}

private struct WireMessage: Encodable {
    struct Body: Encodable {
        let role: String
        let content: String
    }

    let type: String
    let message: Body
}
