import Foundation
import Testing
@testable import NotchCore

private func pr(
    repo: String = "acme/webapp", number: Int = 4799, head: String = "feat/x",
    ci: CIState = .failing, threads: Int? = 3
) -> PullRequest {
    PullRequest(
        repo: repo, number: number, title: "T",
        url: URL(string: "https://github.com/\(repo)/pull/\(number)")!,
        isDraft: false, role: .authored, ciState: ci, headRefName: head, unresolvedThreads: threads)
}

private func context(
    slug: String? = "acme/webapp", branch: String? = "feat/x"
) -> GitContext {
    GitContext(repoSlug: slug, branch: branch, worktreeRoot: "/w", isLinkedWorktree: true)
}

@Suite struct SessionPRMatcherTests {
    @Test func matchesRepoCaseInsensitivelyAndBranchExactly() {
        let prs = [pr(number: 1, head: "other"), pr(number: 2, head: "feat/x")]
        #expect(SessionPRMatcher.match(context(slug: "Acme/webapp"), in: prs)?.number == 2)
        #expect(SessionPRMatcher.match(context(branch: "Feat/X"), in: prs) == nil)
        #expect(SessionPRMatcher.match(context(slug: "other/repo"), in: prs) == nil)
    }

    @Test func detachedOrSlugless() {
        #expect(SessionPRMatcher.match(context(branch: nil), in: [pr()]) == nil)
        #expect(SessionPRMatcher.match(context(slug: nil), in: [pr()]) == nil)
    }

    @Test func unenrichedSearchHitNeverMatches() {
        #expect(SessionPRMatcher.match(context(), in: [pr(head: "")]) == nil)
    }

    @Test(arguments: ["main", "feat/notch-visual", "thuhoangle/x-a87ff8", "release/1.2"])
    func acceptsBranches(branch: String) {
        #expect(SessionPRMatcher.isValidBranch(branch))
    }

    @Test(arguments: [
        "", "-x", "--help", "a..b", "a b", "a~1", "x:y", "a\nb", "x.lock", "x/", "@{u}",
    ])
    func rejectsBranches(branch: String) {
        #expect(!SessionPRMatcher.isValidBranch(branch))
    }
}

@Suite struct SessionLinkTests {
    @Test func loadedPRWins() {
        let key = SessionLink.lookupKey(repo: "acme/webapp", branch: "feat/x")
        let lookups: [String: PRLinkState] = [key: .none]
        let link = SessionLink.make(git: context(), loaded: [pr()], lookups: lookups)
        let expected = SessionPR(
            number: 4799, url: URL(string: "https://github.com/acme/webapp/pull/4799")!,
            state: .open, ciState: .failing, unresolvedThreads: 3)
        #expect(link.pr == .linked(expected))
    }

    @Test func fallsBackToLookupThenPending() {
        let key = SessionLink.lookupKey(repo: "Acme/WebApp", branch: "feat/x")
        let git = context(slug: "acme/webapp")
        let fromLookup = SessionLink.make(git: git, loaded: [], lookups: [key: .none])
        #expect(fromLookup.pr == PRLinkState.none)
        #expect(SessionLink.make(git: git, loaded: [], lookups: [:]).pr == .pending)
    }

    @Test func nothingToLookUpOnDetachedHead() {
        #expect(SessionLink.make(git: context(branch: nil), loaded: [pr()], lookups: [:]).pr == nil)
    }
}

@Suite struct PRLookupTests {
    private static let merged = """
        [{"number":12,"title":"x","url":"https://github.com/o/r/pull/12","state":"MERGED",
          "isDraft":false,"headRefName":"feat/x","headRefOid":"c0ffee",
          "statusCheckRollup":[
            {"__typename":"CheckRun","status":"COMPLETED","conclusion":"SUCCESS"}]}]
        """

    @Test func passesArgvAndParsesMergedPR() async throws {
        let runner = ScriptedRunner { _ in Self.merged }
        let lookup = PRLookup(runner: runner, ghPath: "/gh", ttl: 180)
        let found = try await lookup.pullRequest(repo: "o/r", branch: "feat/x")
        #expect(found == SessionPR(
            number: 12, url: URL(string: "https://github.com/o/r/pull/12")!, state: .merged,
            ciState: .passing, unresolvedThreads: nil, headRefOid: "c0ffee"))
        let call = runner.calls.withLock { $0.first }
        #expect(call == [
            "/gh", "pr", "list", "-R", "o/r", "--head", "feat/x", "--state", "all", "--limit", "1",
            "--json", "number,title,url,state,isDraft,headRefName,headRefOid,statusCheckRollup",
        ])
    }

    @Test func cachesNoPRForTTL() async throws {
        let clock = TestClock()
        let runner = ScriptedRunner { _ in "[]" }
        let lookup = PRLookup(runner: runner, ghPath: "/gh", ttl: 180, now: { clock.now })
        #expect(try await lookup.pullRequest(repo: "o/r", branch: "b") == nil)
        clock.advance(179)
        _ = try await lookup.pullRequest(repo: "O/R", branch: "b")
        #expect(runner.callCount == 1)
        clock.advance(1)
        _ = try await lookup.pullRequest(repo: "o/r", branch: "b")
        #expect(runner.callCount == 2)
    }

    @Test func failuresAreReplayedDuringBackoff() async {
        let clock = TestClock()
        let runner = ScriptedRunner { _ in
            throw ProcessRunnerError.nonZeroExit(command: "gh", code: 1, stderr: "offline")
        }
        let lookup = PRLookup(runner: runner, ghPath: "/gh", ttl: 180, now: { clock.now })
        for _ in 0..<2 {
            await #expect(throws: ProcessRunnerError.self) {
                try await lookup.pullRequest(repo: "o/r", branch: "b")
            }
        }
        #expect(runner.callCount == 1)
        clock.advance(PRLookup.failureBackoff)
        _ = try? await lookup.pullRequest(repo: "o/r", branch: "b")
        #expect(runner.callCount == 2)
    }

    @Test func concurrentCallsShareOneGhProcess() async throws {
        let runner = ScriptedRunner { _ in
            Thread.sleep(forTimeInterval: 0.05)
            return "[]"
        }
        let lookup = PRLookup(runner: runner, ghPath: "/gh", ttl: 180)
        try await withThrowingTaskGroup(of: SessionPR?.self) { group in
            for _ in 0..<5 {
                group.addTask { try await lookup.pullRequest(repo: "o/r", branch: "b") }
            }
            try await group.waitForAll()
        }
        #expect(runner.callCount == 1)
    }

    @Test(arguments: [("o/r", "-b"), ("o/r", "a b"), ("-o/r", "b"), ("o", "b"), ("o/r/x", "b")])
    func rejectsUnsafeInputWithoutRunningGh(repo: String, branch: String) async {
        let runner = ScriptedRunner { _ in "[]" }
        let lookup = PRLookup(runner: runner, ghPath: "/gh", ttl: 180)
        await #expect(throws: PRLookupError.self) {
            try await lookup.pullRequest(repo: repo, branch: branch)
        }
        #expect(runner.callCount == 0)
    }

    @Test func closedAndOpenStates() throws {
        let json = #"[{"number":1,"url":"https://github.com/o/r/pull/1","state":"CLOSED"}]"#
        #expect(try PRLookup.parse(Data(json.utf8))?.state == .closed)
        let open = #"[{"number":1,"url":"https://github.com/o/r/pull/1","state":"OPEN"}]"#
        #expect(try PRLookup.parse(Data(open.utf8))?.ciState == CIState.none)
    }
}

@Suite struct PRServiceSessionFieldsTests {
    @Test func enrichmentQueryAsksForHeadAndThreads() {
        let query = PRService.enrichmentQuery(nodeIDs: ["N1"])
        #expect(query.contains("headRefName"))
        #expect(query.contains("viewerLatestReview { state }"))
        #expect(query.contains("reviewThreads(first: 100) { nodes { isResolved } }"))
        #expect(PRService.repoFields.split(separator: ",").contains("headRefName"))
    }

    @Test func parsesReviewInfo() throws {
        let json = """
            {"data":{"nodes":[
              {"id":"N1","headRefName":"feat/x","reviewThreads":{"nodes":[
                {"isResolved":false},{"isResolved":true},{"isResolved":false}]}},
              null,
              {"id":"N2","headRefName":"main","reviewThreads":{"nodes":[]}}]}}
            """
        let info = try PRService.parseReviewInfo(Data(json.utf8))
        #expect(info["N1"] == ReviewInfo(headRefName: "feat/x", unresolvedThreads: 2))
        #expect(info["N2"] == ReviewInfo(headRefName: "main", unresolvedThreads: 0))
    }

    @Test func fetchFillsHeadAndThreadsFromEnrichmentAndRepoList() async throws {
        let search = """
            [{"id":"N1","number":7,"title":"t","url":"https://github.com/me/app/pull/7",
              "repository":{"nameWithOwner":"me/app"},"isDraft":false}]
            """
        let graphql = """
            {"data":{"nodes":[{"id":"N1","reviewDecision":"","headRefName":"feat/a",
              "reviewThreads":{"nodes":[{"isResolved":false}]},"commits":{"nodes":[]}}]}}
            """
        let list = """
            [{"number":3,"title":"w","url":"https://github.com/o/w/pull/3","isDraft":false,
              "headRefName":"feat/w","statusCheckRollup":[]}]
            """
        let runner = ScriptedRunner { args in
            if args.contains("--author=@me") { return search }
            if args.contains("--review-requested=@me") { return "[]" }
            if args.contains("--reviewed-by=@me") { return "[]" }
            if args.starts(with: ["api", "graphql"]) { return graphql }
            return list
        }
        let prs = try await PRService(runner: runner, ghPath: "/gh").fetch(watchedRepos: ["o/w"])
        let mine = try #require(prs.first { $0.number == 7 })
        #expect(mine.headRefName == "feat/a")
        #expect(mine.unresolvedThreads == 1)
        let watched = try #require(prs.first { $0.number == 3 })
        #expect(watched.headRefName == "feat/w")
        #expect(watched.unresolvedThreads == nil)
    }
}
