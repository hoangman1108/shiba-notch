import Darwin
import Foundation
import Testing

@testable import NotchCore

@Suite struct DevServerURLTests {
    let root = "/Users/dev/acme/webapp"

    func listener(_ port: Int, _ name: String = "node", cwd: String? = nil) -> Listener {
        Listener(port: port, pid: Int32(port), processName: name, cwd: cwd ?? root)
    }

    @Test func promptURLWinsOverListeners() {
        let url = DevServerURL.choose(
            prompt: "fix the header on http://localhost:5173/settings please",
            remembered: nil, listeners: [listener(3000)], projectRoot: root)
        #expect(url?.absoluteString == "http://localhost:5173/settings")
    }

    @Test func promptURLUsesTheLastOneAndLocalhost() {
        let url = DevServerURL.choose(
            prompt: "was http://localhost:3000/ now see http://127.0.0.1:4321/a?b=1.",
            remembered: nil, listeners: [], projectRoot: root)
        #expect(url?.absoluteString == "http://localhost:4321/a?b=1")
    }

    @Test func promptWithoutPortOrNonLocalHostIsIgnored() {
        #expect(DevServerURL.named(in: "open http://localhost/ and https://acme.dev:3000/") == nil)
        #expect(DevServerURL.named(in: "see http://[::1]:8080") ==
            URL(string: "http://localhost:8080/"))
    }

    @Test func rememberedURLKeptWhileItsPortListens() {
        let remembered = URL(string: "http://localhost:5173/dash")
        let kept = DevServerURL.choose(
            prompt: "tweak it", remembered: remembered,
            listeners: [listener(3000), listener(5173, cwd: "/elsewhere")], projectRoot: root)
        #expect(kept == remembered)
        let dropped = DevServerURL.choose(
            prompt: nil, remembered: remembered, listeners: [listener(3000)], projectRoot: root)
        #expect(dropped?.absoluteString == "http://localhost:3000/")
    }

    @Test func picksLowestPortUnderTheProjectAndSkipsClaude() {
        let url = DevServerURL.choose(
            prompt: nil, remembered: nil,
            listeners: [
                listener(51_000, "claude"),
                listener(8080, cwd: root + "/apps/api"),
                listener(5173, cwd: root + "/apps/www"),
                listener(3000, cwd: "/Users/dev/acme/webapp-old"),
                listener(4000, cwd: "/"),
            ],
            projectRoot: root)
        #expect(url?.absoluteString == "http://localhost:5173/")
    }

    @Test func aSharedPortStillCountsForTheProject() {
        let url = DevServerURL.choose(
            prompt: nil, remembered: nil,
            listeners: [listener(5000, "ControlCenter", cwd: "/"), listener(5000)],
            projectRoot: root)
        #expect(url?.port == 5000)
    }

    @Test func noServerMeansNoURL() {
        #expect(DevServerURL.choose(
            prompt: "hi", remembered: nil, listeners: [listener(51_000, "claude")],
            projectRoot: root) == nil)
        #expect(DevServerURL.choose(
            prompt: nil, remembered: nil, listeners: [listener(4000, cwd: "/")],
            projectRoot: "/") == nil)
        #expect(DevServerURL.choose(
            prompt: nil, remembered: nil, listeners: [listener(4000, cwd: "")],
            projectRoot: root) == nil)
    }

    @Test func varAndPrivateVarMatch() {
        let url = DevServerURL.choose(
            prompt: nil, remembered: nil,
            listeners: [listener(5000, cwd: "/private/var/folders/x/app")],
            projectRoot: "/var/folders/x/app")
        #expect(url?.port == 5000)
    }

    @Test func scannerFindsThisProcessListening() throws {
        let fd = socket(AF_INET6, SOCK_STREAM, 0)
        try #require(fd >= 0)
        defer { close(fd) }
        var address = sockaddr_in6()
        address.sin6_family = sa_family_t(AF_INET6)
        address.sin6_addr = in6addr_loopback
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in6>.size))
            }
        }
        try #require(bound == 0)
        try #require(listen(fd, 1) == 0)
        var length = socklen_t(MemoryLayout<sockaddr_in6>.size)
        _ = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                getsockname(fd, $0, &length)
            }
        }
        let port = Int(UInt16(bigEndian: address.sin6_port))

        let mine = ListeningPorts().listeners().first { $0.port == port }
        #expect(mine?.pid == getpid())
        let cwd = try #require(realpath(FileManager.default.currentDirectoryPath, nil))
        defer { free(cwd) }
        #expect(mine?.cwd == String(cString: cwd))
    }
}
