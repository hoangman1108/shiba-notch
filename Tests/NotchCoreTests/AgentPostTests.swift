import Foundation
import Testing

@testable import NotchCore

@Suite struct AgentPostParserTests {
    func parse(_ route: String, _ json: String) throws(AgentPostError) -> AgentPost {
        try AgentPostParser.parse(route: route, body: Data(json.utf8))
    }

    @Test func proofWithBothImagesTitleAndURL() throws {
        let post = try parse("/proof", """
            {"session_id":"s1","cwd":"/p","before":"/p/a.png","after":"/p/b.png",
             "title":"  Dark mode  ","url":"http://localhost:3000/settings"}
            """)
        #expect(post == .proof(
            origin: AgentOrigin(sessionId: "s1", cwd: "/p"), before: "/p/a.png",
            after: "/p/b.png", title: "Dark mode",
            url: URL(string: "http://localhost:3000/settings")))
        #expect(post.paths == ["/p/a.png", "/p/b.png"])
    }

    @Test func afterOnlyProofHasNoBefore() throws {
        let post = try parse("/proof", #"{"cwd":"/p","after":"/p/b.png","session_id":""}"#)
        #expect(post == .proof(
            origin: AgentOrigin(sessionId: nil, cwd: "/p"), before: nil, after: "/p/b.png",
            title: nil, url: nil))
        #expect(post.paths == ["/p/b.png"])
    }

    @Test func notifyAndFiles() throws {
        let notice = try parse("/notify", #"{"cwd":"/p","title":"Done","body":"3 tests"}"#)
        #expect(notice == .notify(
            origin: AgentOrigin(sessionId: nil, cwd: "/p"), title: "Done", body: "3 tests",
            project: nil))
        #expect(notice.paths.isEmpty)
        let files = try parse("/files", #"{"cwd":"/p","files":["/p/a.pdf","","/p/b.png"]}"#)
        #expect(files.paths == ["/p/a.pdf", "/p/b.png"])
    }

    @Test(arguments: [
        ("/proof", #"{"after":"/a.png"}"#, "cwd must be an absolute path"),
        ("/proof", #"{"cwd":"rel","after":"/a.png"}"#, "cwd must be an absolute path"),
        ("/proof", #"{"cwd":"/p"}"#, "a proof needs an after image"),
        ("/proof", #"{"cwd":"/p","after":"/a.png","url":"file:///etc"}"#, "url must be http"),
        ("/notify", #"{"cwd":"/p","title":"   "}"#, "notify needs a title"),
        ("/files", #"{"cwd":"/p","files":[]}"#, "no files given"),
        ("/files", #"{"cwd":"/p"}"#, "no files given"),
        ("/nope", #"{"cwd":"/p"}"#, "no agent route"),
        ("/proof", "not json", "invalid JSON"),
    ])
    func rejects(route: String, json: String, message: String) {
        #expect {
            try parse(route, json)
        } throws: { error in
            (error as? AgentPostError)?.description.contains(message) == true
        }
    }

    @Test func limitsTextAndFileCount() {
        let long = String(repeating: "x", count: AgentPostParser.maxTitleLength + 1)
        #expect(throws: AgentPostError.self) {
            try parse("/notify", #"{"cwd":"/p","title":"\#(long)"}"#)
        }
        let paths = (0...AgentFileStore.maxFiles).map { "\"/p/\($0).png\"" }
        #expect(throws: AgentPostError.self) {
            try parse("/files", #"{"cwd":"/p","files":[\#(paths.joined(separator: ","))]}"#)
        }
    }
}

@Suite struct AgentSessionMatcherTests {
    let now = Date(timeIntervalSince1970: 1_000_000)

    func session(_ id: String, _ cwd: String, ago: TimeInterval = 0, phase: AgentPhase = .idle)
        -> AgentSession
    {
        AgentSession(id: id, cwd: cwd, phase: phase, lastEventAt: now.addingTimeInterval(-ago))
    }

    @Test func exactSessionIdWinsOverCwd() {
        let sessions = [session("a", "/repo"), session("b", "/other")]
        let match = AgentSessionMatcher.match(
            AgentOrigin(sessionId: "b", cwd: "/repo"), sessions: sessions)
        #expect(match?.id == "b")
    }

    @Test func unknownIdFallsBackToTheDeepestContainingCwd() {
        let sessions = [session("root", "/repo"), session("app", "/repo/apps/web")]
        let match = AgentSessionMatcher.match(
            AgentOrigin(sessionId: "gone", cwd: "/repo/apps/web/src"), sessions: sessions)
        #expect(match?.id == "app")
    }

    @Test func tieGoesToTheMostRecentlyActive() {
        let sessions = [session("old", "/repo", ago: 60), session("new", "/repo/", ago: 1)]
        let match = AgentSessionMatcher.match(
            AgentOrigin(sessionId: nil, cwd: "/repo"), sessions: sessions)
        #expect(match?.id == "new")
    }

    @Test func worktreeRootCountsAsTheSessionsFolder() {
        let sessions = [session("wt", "/repo/.claude/worktrees/x/sub")]
        let match = AgentSessionMatcher.match(
            AgentOrigin(sessionId: nil, cwd: "/repo/.claude/worktrees/x/other"),
            sessions: sessions,
            worktreeRoots: ["/repo/.claude/worktrees/x/sub": "/repo/.claude/worktrees/x"])
        #expect(match?.id == "wt")
    }

    @Test func siblingFolderWithACommonPrefixDoesNotMatch() {
        let sessions = [session("a", "/repo/app")]
        let match = AgentSessionMatcher.match(
            AgentOrigin(sessionId: nil, cwd: "/repo/application"), sessions: sessions)
        #expect(match == nil)
    }

    @Test func endedSessionsNeverMatch() {
        let sessions = [session("a", "/repo", phase: .ended)]
        #expect(AgentSessionMatcher.match(
            AgentOrigin(sessionId: "a", cwd: "/repo"), sessions: sessions) == nil)
    }
}

@Suite struct AgentNoticeTests {
    let now = Date(timeIntervalSince1970: 1_000_000)

    @Test func noticeInASessionTakesItsSlotAndOpensIt() {
        var live = AgentSession(id: "s1", cwd: "/work/acme", phase: .working, lastEventAt: now)
        live.turn = 4
        live.focus = FocusTarget(termProgram: "ghostty")
        let notice = AgentNotice.completion(
            title: "Deployed", body: "staging is green", project: nil, session: live,
            cwd: "/work/acme/sub", now: now)
        #expect(notice.sessionId == "s1")
        #expect(notice.turn == 4)
        #expect(notice.project == "acme")
        #expect(notice.summary == "Deployed: staging is green")
        #expect(notice.duration == nil)
        #expect(notice.canOpen)
        #expect(notice.focus.termProgram == "ghostty")
    }

    @Test func noticeOutsideASessionHasItsOwnIdAndNoOpen() {
        let first = AgentNotice.completion(
            title: "Nightly done", body: nil, project: nil, session: nil, cwd: "/srv/jobs",
            now: now)
        let second = AgentNotice.completion(
            title: "Nightly done", body: nil, project: "jobs", session: nil, cwd: "/srv/jobs",
            now: now)
        #expect(first.sessionId != second.sessionId)
        #expect(!first.canOpen)
        #expect(first.project == "jobs")
        #expect(first.summary == "Nightly done")
        var inbox = InboxCompletions()
        inbox.add(first)
        inbox.add(second)
        #expect(inbox.entries.count == 2)
    }
}

@Suite struct AgentFilesCardsTests {
    func card(_ kinds: [AgentFileKind]) -> AgentFilesCard {
        let files = kinds.enumerated().map { index, kind in
            StoredAgentFile(
                file: URL(fileURLWithPath: "/store/x/\(index).\(kind.rawValue)"),
                originalName: "f\(index)", kind: kind, byteCount: 1)
        }
        return AgentFilesCard(
            sessionId: nil, project: "p", title: nil, files: files, receivedAt: Date())
    }

    @Test func headingSaysPhotosOnlyWhenEveryFileIsAnImage() {
        #expect(card([.png, .heic]).heading == "Photos")
        #expect(card([.png, .pdf]).heading == "Files")
    }

    @Test func oldestCardLeavesPastCapacityAndCloseReturnsTheCard() {
        var cards = AgentFilesCards()
        let first = card([.png])
        #expect(cards.add(first) == nil)
        for _ in 1..<AgentFilesCards.capacity { _ = cards.add(card([.png])) }
        #expect(cards.add(card([.png]))?.id == first.id)
        let last = cards.entries.last!
        #expect(cards.remove(id: last.id) == last)
        #expect(cards.remove(id: last.id) == nil)
    }

    @Test func inboxListsFilesCardsByDate() {
        let older = AgentFilesCard(
            sessionId: nil, project: "p", title: nil, files: [],
            receivedAt: Date(timeIntervalSince1970: 1))
        let newer = AgentFilesCard(
            sessionId: nil, project: "p", title: nil, files: [],
            receivedAt: Date(timeIntervalSince1970: 2))
        let items = InboxFeed.items(
            approvals: [], completions: [], prs: [], files: [older, newer])
        #expect(items.map(\.id) == ["files-\(newer.id)", "files-\(older.id)"])
        #expect(items.allSatisfy { !$0.isBlocking })
    }
}
