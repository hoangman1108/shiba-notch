# Round 2 spec: Session↔PR and Cleaner

Status: decided, 2026-12-17. Shiba's answers to the open questions are recorded under Decisions.

## Goal

1. Each Claude Code session card shows the git branch and the PR it works on, with CI and unresolved
   review threads. One look answers "agent in worktree X is on PR Y and CI is red".
2. A Cleaner tab shows what takes disk space and frees it safely. The biggest item on this Mac is
   old webapp worktrees, so the cleaner is built on the same git/PR data as point 1.

## Measured on shiba's Mac (2026-12-17)

| Path | Size | Notes |
|---|---|---|
| `~/acme/webapp/.claude/worktrees` | **145 G** | 28 worktrees, 5–7.5 G each, several detached HEAD |
| `~/Library/Developer/CoreSimulator/Devices` | 21 G | 0 unavailable devices right now |
| `~/Library/Developer/Xcode/DerivedData` | 9.0 G | regenerated on next build |
| `~/Library/Android/sdk/system-images` | 7.5 G | emulator images |
| `~/Library/pnpm/store` (v11) | 7.2 G | shared by every worktree's `node_modules` |
| `~/.bun/install/cache` | 4.7 G | |
| `~/Library/Caches/ms-playwright` | 1.7 G | browser builds |
| `~/.cache/huggingface` | 1.5 G | holds the Whisper model used for video watching |
| `~/.expo` | 931 M | also holds the Expo login |
| `~/Library/Caches/Homebrew` | 223 M | |

Worktrees are about 6× all caches combined, so they come first in the Cleaner.

## Part 1: Session↔PR

### Data

New `GitContext` in NotchCore:

```swift
public struct GitContext: Sendable, Equatable {
    public let repoSlug: String?      // "acme/webapp", parsed from origin (https or ssh)
    public let branch: String?        // nil on detached HEAD
    public let worktreeRoot: String   // --show-toplevel
    public let isLinkedWorktree: Bool // --git-common-dir differs from <root>/.git
}
```

`GitContextResolver` (actor) builds it with two commands through the existing `CommandRunner`:

- `git -C <cwd> rev-parse --show-toplevel --git-common-dir --abbrev-ref HEAD`
- `git -C <cwd> remote get-url origin`

Cache per `cwd`. Refresh on `UserPromptSubmit` and `Stop` (branch can change between prompts),
at most once per 10 s per `cwd`. A `cwd` that is not a git repo caches `nil` and is not retried
until the next `UserPromptSubmit`.

`PullRequest` gains `headRefName: String` and `unresolvedThreads: Int?`. Both come from the
GraphQL enrichment query `PRService` already sends (add `headRefName` and
`reviewThreads(first: 100) { nodes { isResolved } }`), and `headRefName` is added to the
`gh pr list` fields for watched repos. No extra `gh` call for listed PRs.

### Matching

Session → PR by `(repoSlug, branch) == (pr.repo, pr.headRefName)` against the PRs already
loaded. A session whose branch has no match gets one on-demand lookup, cached for the PR refresh
interval:

```
gh pr list -R <slug> --head <branch> --state all --limit 1 \
  --json number,title,url,state,isDraft,headRefName
```

`--state all` so a session on a merged branch shows "merged" instead of "no PR".
Forks are out of scope (shiba's repos are org repos).

### UI

Session row, second line: branch chip (monospaced, truncated in the middle), then either
`#4799 · CI ✕ · 3 threads` (clickable, opens the PR) or a muted `no PR`. Detached HEAD shows the
short SHA. The colors come from the `Theme.swift` tokens the polish round adds (CI and phase colors
stay separate meanings).

## Part 2: Cleaner

### Rules (all items)

- Scan runs only when the Cleaner tab opens or shiba presses Rescan. No background watcher:
  idle CPU stays at 0. Sizes run as `du -sk` child processes at utility QoS, one result per row
  as it arrives, cached until Rescan.
- Nothing is removed without a confirmation that names the paths and the total size.
- Files are moved to the Trash (`FileManager.trashItem`), except worktree removal (permanent, by
  shiba's choice) and tool-owned stores (`pnpm store prune`, `brew cleanup`, `simctl delete
  unavailable`), which run only after a confirmation.
- Never touched: `~/.expo` (Expo login), `~/.cache/huggingface` (Whisper model in use),
  Xcode Archives, `simctl erase`.

### 2a. Worktrees (first section)

For each repo listed in `~/hconfig/repos.conf` (lines `name|clone_url|target_path`, `$HOME`
expanded, comments and blank lines skipped; a missing target is reported, not an error), parse
`git worktree list --porcelain` and build one row per linked worktree:

| Field | Source |
|---|---|
| size | `du -sk <path>` |
| branch / detached | porcelain output |
| last commit age | `git -C <path> log -1 --format=%ct` |
| dirty | `git -C <path> status --porcelain` is non-empty |
| unpushed | `git -C <path> rev-list --count @{u}..HEAD`, or "no upstream" |
| PR state | Part 1 lookup: open / merged / closed / none |
| in use | any live session has `GitContext.worktreeRoot == path` |
| node_modules size | `du -sk <path>/node_modules` |

A worktree is **safe to remove** only when all hold: PR merged or closed, clean, nothing
unpushed, no live session. Everything else is shown with the reason it is kept (for example
"dirty: 3 files", "PR open", "session active").

Two actions per row:

- **Remove worktree**: only on safe rows. Runs `git -C <repo> worktree remove <path>` (permanent,
  frees space at once). Never `--force`: git refuses a dirty worktree, and the app shows that
  refusal instead of retrying. The confirmation says the deletion is permanent.
- **Drop node_modules**: on any row without a live session. Moves `<path>/node_modules` to the
  Trash; `pnpm install` brings it back. This frees most of each 6 G without losing work.

Detached-HEAD worktrees have no branch to look up, so they are never marked safe. They can still be
removed after a two-step confirmation that first lists the commits reachable only from that HEAD
(`git -C <path> log --oneline HEAD --not --branches --remotes`); with any such commit, the second
step needs the worktree name typed in. Dirty detached worktrees are refused like any other.

### 2b. Caches

Config-driven list, each entry with a safety class shown in the UI:

| Entry | Class | Action |
|---|---|---|
| Xcode DerivedData | safe | Trash the contents |
| Unavailable simulators | safe | `xcrun simctl delete unavailable` |
| pnpm store | safe | `pnpm store prune` after confirmation |
| bun cache | safe | Trash the contents |
| Playwright browsers | review | Trash; next test run downloads them |
| Homebrew cache | safe | `brew cleanup --prune=all` |
| Android system images | review | report only in round 2 |
| CoreSimulator devices | review | report only; per-device delete comes later |

### Code layout

- `NotchCore/GitContext.swift`, `NotchCore/WorktreeScanner.swift`, `NotchCore/CacheCatalog.swift`,
  `NotchCore/Cleaner.swift` (actions), `NotchCore/ReposConf.swift`, all through `CommandRunner` plus a small `FileSystem`
  protocol (size, exists, trash) so tests use fakes.
- App: the expanded panel gets two tabs, **Now** (approvals, sessions, PRs) and **Cleaner**.
  Approvals always force the Now tab.
- Tests: porcelain parsing (detached, locked, prunable entries), origin URL parsing (https, ssh,
  `.git` suffix), safety rule truth table, matching with merged/closed PRs, scan cancellation.

## Out of scope for round 2

Per-simulator delete, Android AVD cleanup, repos not listed in `repos.conf`, automatic cleanup
on a schedule.

## Decisions (shiba, 2026-12-17)

1. Remove worktree with `git worktree remove` (permanent, frees space now), never `--force`.
2. Scan every repo in `hconfig/repos.conf`.
3. Detached-HEAD worktrees can be removed after the two-step confirmation above.
4. The app may run `pnpm store prune` and `brew cleanup` after a confirmation.
