import Darwin
import Foundation
import Testing

@testable import NotchCore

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
            throw SocketFixtureError(description: "realpath \(url.path) failed")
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

    @Test func wireLineKeepsTheSpikeTestedKeyOrder() {
        let line = SessionMessenger.wireLine(for: "say \"hi\"\nthen stop")

        let expected = #"{"type":"user","message":{"role":"user","content":"#
            + #""say \"hi\"\nthen stop"}}"# + "\n"
        #expect(line == Data(expected.utf8))
    }

    @Test func sendsTheLineToARealSocket() async throws {
        let directory = try SocketDirectory()
        defer { directory.cleanUp() }
        let server = try OneShotSocketServer(path: directory.path("1.sock"))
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
        let server = try OneShotSocketServer(path: directory.path("dead.sock"))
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
        let server = try OneShotSocketServer(path: directory.path("1.sock"))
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
        let server = try OneShotSocketServer(path: directory.path("1.sock"))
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
