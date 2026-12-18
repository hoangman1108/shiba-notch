import Darwin
import Foundation
import Testing

@testable import NotchCore

@Suite struct DevServerURLTests {
    let root = "/Users/dev/acme/webapp"

    func listener(_ port: Int, _ name: String = "node", cwd: String? = nil) -> Listener {
        Listener(port: port, pid: Int32(port), processName: name, cwd: cwd ?? root)
    }

    @Test func promptURLWinsWhenTheProjectListensOnIt() {
        let url = DevServerURL.choose(
            prompt: "fix the header on http://localhost:5173/settings please",
            remembered: nil, listeners: [listener(3000), listener(5173)], projectRoot: root)
        #expect(url?.absoluteString == "http://localhost:5173/settings")
    }

    @Test func promptURLUsesTheLastOneAndLocalhost() {
        let url = DevServerURL.choose(
            prompt: "was http://localhost:3000/ now see http://127.0.0.1:4321/a?b=1#top.",
            remembered: nil, listeners: [listener(3000), listener(4321)], projectRoot: root)
        #expect(url?.absoluteString == "http://localhost:4321/a?b=1#top")
    }

    @Test func promptURLOfAnotherProjectFallsThroughToTheRule() {
        let url = DevServerURL.choose(
            prompt: "compare with http://localhost:8000/",
            remembered: nil,
            listeners: [listener(3000), listener(8000, cwd: "/Users/dev/other")],
            projectRoot: root)
        #expect(url?.absoluteString == "http://localhost:3000/")
    }

    @Test func promptURLOnAPortAnEarlierTurnUsedIsKept() {
        let url = DevServerURL.choose(
            prompt: "is http://localhost:8000/login up yet?",
            remembered: URL(string: "http://localhost:3000/"), usedPorts: [3000, 8000],
            listeners: [listener(3000)], projectRoot: root)
        #expect(url?.absoluteString == "http://localhost:8000/login")
    }

    @Test func promptURLOnAPortNobodyListensOnIsIgnored() {
        #expect(DevServerURL.choose(
            prompt: "open http://localhost:9999/", remembered: nil, listeners: [],
            projectRoot: root) == nil)
    }

    @Test(arguments: [
        ("see http://[::1]:8080", "http://localhost:8080/"),
        ("(http://localhost:3000/a/b?q=1&r=2)", "http://localhost:3000/a/b?q=1&r=2"),
        ("[docs](http://LOCALHOST:3000/docs).", "http://localhost:3000/docs"),
        ("[http://localhost:3000/x](http://localhost:3000/y)", "http://localhost:3000/y"),
        ("HTTPS://127.0.0.1:8443/x", "https://localhost:8443/x"),
        ("first http://localhost:3000/ then http://localhost/", "http://localhost:3000/"),
    ])
    func loopbackURLsAreNormalized(text: String, expected: String) {
        #expect(DevServerURL.named(in: text)?.absoluteString == expected)
    }

    @Test(arguments: [
        "open http://localhost/ please",
        "https://acme.dev:3000/",
        "http://0.0.0.0:3000/",
        "http://localhost:3000@example.com/",
        "http://user:pw@localhost:3000/",
        "http://localhost.example.com:3000/",
        "http://localhost:0/",
        "http://localhost:65536/",
        "http://localhost:123456/",
        "http://localhost:abc/",
        "http://localhost:/",
        "ftp://localhost:21/",
        "localhost:3000",
        "",
    ])
    func nonLoopbackOrMalformedURLsAreIgnored(text: String) {
        #expect(DevServerURL.named(in: text) == nil)
    }

    @Test func loopbackCheckAcceptsOnlyLocalHosts() {
        let local = ["http://localhost:3000/", "http://127.0.0.1:1/", "http://[::1]:8080/"]
        for text in local {
            #expect(DevServerURL.isLoopback(URL(string: text)!), "\(text)")
        }
        let remote = ["https://example.com/login", "http://localhost.example.com/", "about:blank"]
        for text in remote {
            #expect(!DevServerURL.isLoopback(URL(string: text)!), "\(text)")
        }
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

    @Test func aServerInAWorktreeUnderTheCheckoutIsNotTheCheckouts() {
        let worktree = root + "/.claude/worktrees/qa-1234"
        let repos: Set<String> = [root, worktree]
        let listeners = [listener(3115, cwd: worktree + "/apps/www")]
        let fromCheckout = DevServerURL.choose(
            prompt: nil, remembered: nil, listeners: listeners, projectRoot: root,
            isSeparateRepo: repos.contains)
        #expect(fromCheckout == nil)
        let fromWorktree = DevServerURL.choose(
            prompt: nil, remembered: nil, listeners: listeners, projectRoot: worktree,
            isSeparateRepo: repos.contains)
        #expect(fromWorktree?.port == 3115)
    }

    @Test func aSessionInHomeOwnsNoRepoServers() {
        let url = DevServerURL.choose(
            prompt: "fill the form", remembered: nil,
            listeners: [listener(3115, cwd: root + "/apps/www")],
            projectRoot: "/Users/dev", isSeparateRepo: { $0 == root })
        #expect(url == nil)
    }

    @Test func aServerInAPlainSubfolderStillCounts() {
        let url = DevServerURL.choose(
            prompt: nil, remembered: nil, listeners: [listener(5173, cwd: root + "/apps/www")],
            projectRoot: root, isSeparateRepo: { $0 == root })
        #expect(url?.port == 5173)
    }

    @Test func aSubmoduleCountsButAWorktreeOrCloneDoesNot() throws {
        let files = FileManager.default
        let top = files.temporaryDirectory.appending(path: UUID().uuidString).path
        try files.createDirectory(atPath: top + "/repo/.git", withIntermediateDirectories: true)
        defer { try? files.removeItem(atPath: top) }
        let gitFiles = [
            "submodule": "gitdir: ../.git/modules/web\n",
            "worktree": "gitdir: /src/repo/.git/worktrees/qa-1234\n",
        ]
        for (name, pointer) in gitFiles {
            try files.createDirectory(atPath: "\(top)/\(name)", withIntermediateDirectories: true)
            try pointer.write(toFile: "\(top)/\(name)/.git", atomically: true, encoding: .utf8)
        }
        try files.createDirectory(atPath: top + "/plain", withIntermediateDirectories: true)

        #expect(DevServerURL.isSeparateRepo(top + "/repo"))
        #expect(DevServerURL.isSeparateRepo(top + "/worktree"))
        #expect(!DevServerURL.isSeparateRepo(top + "/submodule"))
        #expect(!DevServerURL.isSeparateRepo(top + "/plain"))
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
