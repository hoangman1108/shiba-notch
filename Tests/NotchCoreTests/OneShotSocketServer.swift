import Darwin
import Foundation

struct SocketFixtureError: Error, CustomStringConvertible {
    let description: String
}

/// A Unix socket server that accepts one connection and records the raw bytes it receives.
/// Stands in for a Claude Code session's inbox, or for the notch app when a test needs the
/// hook script's exact request.
final class OneShotSocketServer: Sendable {
    let path: String
    private let descriptor: Int32

    init(path: String) throws {
        self.path = path
        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw SocketFixtureError(description: "socket() failed") }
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
            throw SocketFixtureError(description: "bind/listen \(path) failed: errno \(errno)")
        }
        // accept() ignores task cancellation; without a timeout a send that throws before
        // connecting would hang the test instead of failing it.
        var timeout = timeval(tv_sec: 5, tv_usec: 0)
        setsockopt(
            descriptor, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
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
