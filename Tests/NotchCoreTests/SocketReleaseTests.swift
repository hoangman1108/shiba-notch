import Darwin
import Foundation
import Testing

@testable import NotchCore

@Suite struct SocketReleaseTests {
    private static func uniqueDirectory() -> URL {
        URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("sr-" + UUID().uuidString.prefix(8))
    }

    private static func server(in directory: URL) -> HookServer {
        HookServer(
            socketURL: directory.appendingPathComponent("n.sock"),
            broker: ApprovalBroker(),
            approvalWindow: .seconds(30),
            onEvent: { _ in },
            snapshot: { Data() }
        )
    }

    @Test func missingSocketIsFreeAtOnce() async {
        let path = Self.uniqueDirectory().appendingPathComponent("n.sock").path
        #expect(await SocketRelease.waitUntilFree(path: path, timeout: .zero))
    }

    @Test func liveSocketTimesOut() async throws {
        let directory = Self.uniqueDirectory()
        let server = Self.server(in: directory)
        try server.start()
        defer {
            server.stop()
            try? FileManager.default.removeItem(at: directory)
        }
        let path = directory.appendingPathComponent("n.sock").path

        let freed = await SocketRelease.waitUntilFree(path: path, timeout: .milliseconds(200))

        #expect(!freed)
    }

    @Test func socketFreedWhileWaitingIsSeen() async throws {
        let directory = Self.uniqueDirectory()
        let server = Self.server(in: directory)
        try server.start()
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = directory.appendingPathComponent("n.sock").path
        Task {
            try await Task.sleep(for: .milliseconds(150))
            server.stop()
        }

        let freed = await SocketRelease.waitUntilFree(
            path: path, timeout: .seconds(5), poll: .milliseconds(20))

        #expect(freed)
    }

    @Test func stoppedServerDoesNotRemoveItsSuccessorsSocket() async throws {
        let directory = Self.uniqueDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let old = Self.server(in: directory)
        try old.start()
        old.stop()
        let new = Self.server(in: directory)
        try new.start()
        defer { new.stop() }

        try await Task.sleep(for: .milliseconds(500))

        #expect(try UnixSocketFile.isLive(path: directory.appendingPathComponent("n.sock").path))
    }

    @Test func staleSocketFileCountsAsFree() async throws {
        let directory = Self.uniqueDirectory()
        let server = Self.server(in: directory)
        try server.start()
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = directory.appendingPathComponent("n.sock").path
        server.stop()
        // Recreate the file with nothing behind it, as a SIGKILLed copy leaves it.
        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        defer { close(descriptor) }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path.utf8) }
        let size = socklen_t(MemoryLayout<sockaddr_un>.size)
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(descriptor, $0, size) }
        }
        try #require(bound == 0)

        #expect(await SocketRelease.waitUntilFree(path: path, timeout: .zero))
    }
}
