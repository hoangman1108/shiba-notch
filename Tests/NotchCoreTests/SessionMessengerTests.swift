import Darwin
import Foundation
import Testing

@testable import NotchCore

private struct ServerError: Error, CustomStringConvertible {
    let description: String
}

/// A one-shot Unix socket server standing in for a Claude Code session's inbox.
private final class InboxServer: Sendable {
    let path: String
    private let descriptor: Int32

    init(path: String) throws {
        self.path = path
        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw ServerError(description: "socket() failed") }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path.utf8) }
        let bound = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bound == 0, listen(descriptor, 1) == 0 else {
            close(descriptor)
            throw ServerError(description: "bind/listen \(path) failed: errno \(errno)")
        }
        self.descriptor = descriptor
    }

    /// Accepts one connection and returns everything it wrote before closing.
    func receiveOne() async -> Data {
        let descriptor = descriptor
        return await Task.detached {
            let client = accept(descriptor, nil, nil)
            guard client >= 0 else { return Data() }
            defer { close(client) }
            var result = Data()
            var chunk = [UInt8](repeating: 0, count: 4096)
            while true {
                let count = read(client, &chunk, chunk.count)
                guard count > 0 else { return result }
                result.append(contentsOf: chunk[0 ..< count])
            }
        }.value
    }

    /// Leaves the socket file behind with no listener, as a crashed session does.
    func closeListener() {
        close(descriptor)
    }
}

private struct SocketDirectory {
    let url: URL
    /// Resolved, as the messenger compares resolved paths.
    let root: String

    init() throws {
        // Short name: sockaddr_un.sun_path holds 104 bytes.
        url = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("m-" + UUID().uuidString.prefix(6))
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        guard let pointer = realpath(url.path, nil) else {
            throw ServerError(description: "realpath \(url.path) failed")
        }
        root = String(cString: pointer)
        free(pointer)
    }

    func path(_ name: String) -> String { url.appendingPathComponent(name).path }

    func cleanUp() { try? FileManager.default.removeItem(at: url) }
}

@Suite struct SessionMessengerTests {
    @Test func wireLineIsOneUserMessageWithNoAuth() throws {
        let line = SessionMessenger.wireLine(for: "say \"hi\"\nthen stop")

        #expect(line.last == UInt8(ascii: "\n"))
        #expect(line.dropLast().contains(UInt8(ascii: "\n")) == false)
        let json = try #require(
            try JSONSerialization.jsonObject(with: line.dropLast()) as? [String: Any])
        #expect(json.keys.sorted() == ["message", "type"])
        #expect(json["type"] as? String == "user")
        let message = try #require(json["message"] as? [String: String])
        #expect(message == ["role": "user", "content": "say \"hi\"\nthen stop"])
    }

    @Test func sendsTheLineToARealSocket() async throws {
        let directory = try SocketDirectory()
        defer { directory.cleanUp() }
        let server = try InboxServer(path: directory.path("1.sock"))
        defer { server.closeListener() }
        let messenger = SessionMessenger(socketRoot: directory.root)

        async let received = server.receiveOne()
        try await messenger.send("make the button purple", to: server.path)

        #expect(await received == SessionMessenger.wireLine(for: "make the button purple"))
    }

    @Test func missingSocketMeansTheSessionIsGone() async throws {
        let directory = try SocketDirectory()
        defer { directory.cleanUp() }
        let messenger = SessionMessenger(socketRoot: directory.root)
        let path = directory.path("gone.sock")

        await #expect(throws: SessionMessengerError.sessionGone(path: path)) {
            try await messenger.send("hi", to: path)
        }
    }

    @Test func socketWithNoListenerMeansTheSessionIsGone() async throws {
        let directory = try SocketDirectory()
        defer { directory.cleanUp() }
        let server = try InboxServer(path: directory.path("dead.sock"))
        server.closeListener()
        let messenger = SessionMessenger(socketRoot: directory.root)

        await #expect(throws: SessionMessengerError.sessionGone(
            path: directory.root + "/dead.sock")) {
            try await messenger.send("hi", to: server.path)
        }
    }

    @Test func socketOutsideTheRootIsRefused() async throws {
        let directory = try SocketDirectory()
        defer { directory.cleanUp() }
        let server = try InboxServer(path: directory.path("1.sock"))
        defer { server.closeListener() }
        let messenger = SessionMessenger()

        await #expect(throws: SessionMessengerError.untrustedSocket(
            path: server.path, reason: "it is not under \(SessionMessenger.defaultSocketRoot)")) {
            try await messenger.send("hi", to: server.path)
        }
    }

    @Test func regularFileIsRefused() async throws {
        let directory = try SocketDirectory()
        defer { directory.cleanUp() }
        let path = directory.path("plain")
        FileManager.default.createFile(atPath: path, contents: Data())
        let messenger = SessionMessenger(socketRoot: directory.root)

        await #expect(throws: SessionMessengerError.untrustedSocket(
            path: path, reason: "it is not a socket")) {
            try await messenger.send("hi", to: path)
        }
    }

    @Test func socketOwnedBySomeoneElseIsRefused() async throws {
        let directory = try SocketDirectory()
        defer { directory.cleanUp() }
        let server = try InboxServer(path: directory.path("1.sock"))
        defer { server.closeListener() }
        let messenger = SessionMessenger(socketRoot: directory.root, ownerUID: getuid() + 1)

        await #expect(throws: SessionMessengerError.untrustedSocket(
            path: server.path, reason: "it belongs to uid \(getuid())")) {
            try await messenger.send("hi", to: server.path)
        }
    }

    @Test func blankAndOversizedMessagesAreRefusedBeforeConnecting() async throws {
        let messenger = SessionMessenger()
        await #expect(throws: SessionMessengerError.emptyMessage) {
            try await messenger.send(" \n", to: "/nonexistent")
        }
        let huge = String(repeating: "a", count: SessionMessenger.maxMessageBytes + 1)
        await #expect(throws: SessionMessengerError.messageTooLong(
            bytes: SessionMessenger.maxMessageBytes + 1)) {
            try await messenger.send(huge, to: "/nonexistent")
        }
    }

    @Test func errorsNameTheProblem() {
        let gone = SessionMessengerError.sessionGone(path: "/tmp/cc-socks/1.sock")
        #expect(gone.localizedDescription.contains("ended or restarted"))
        #expect(SessionMessengerError.noSocket.localizedDescription.contains("notch-hook.sh"))
    }
}
