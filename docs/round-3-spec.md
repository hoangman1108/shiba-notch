# Round 3 spec: Mote parity and beyond

Status: in progress, updated 2026-12-18. Phases 0, 2, 4 and 8 shipped, 1 partly;
3 and 5 are deferred; 7 is built; 6 is not started. See [Status by phase](#status-by-phase).

## Status by phase

`#n` means a PR on this repository. Earlier work came from a previous repository whose PR
numbers overlap, so it is listed by merge commit only. This repository's PRs merged as:
#6 `e0fd6f9`, #7 `ba8e377`, #9 `f24bec2`, #10 `9a999ce`.

| Phase | Status | Where |
|---|---|---|
| Spikes (3, 4, 8) | Done | `a2ab403`: `docs/spike-servers.md`, `docs/spike-web-snapshot.md`, `docs/spike-simulator.md` |
| 0 Shell | Shipped | `3d30ce6` |
| 1 Reply socket | Partly shipped | `3100fc6`, `0ad0e4d`: message field, Sent from the notch with Delivered → Picked up. Not built: schedule picker (the outbox takes a send time, no UI sets one), paperclip attach, Reply on the completion banner, "Ask it to fix" |
| 2 Turn diff | Shipped | `366fb63`; Changes view and Clean worktree in #6 |
| 3 Servers | Deferred | The port scanner (`ListeningPorts`) shipped in #10 for Before/After; no Servers tab |
| 4 Before/After | Shipped | #10, with three open points: when the Before shot is taken, a prompt sent while Before is still capturing, and the localhost URL in the prompt |
| 5 Usage + resume | Deferred | Drafts #1 and #2, not merged |
| 6 Chat | Not started | |
| 7 Codex agents | In review | #36: Connect for `~/.codex/hooks.json` (SessionStart, PermissionRequest, UserPromptSubmit, PreToolUse, Stop), Codex-marked rows, approvals and Activity. Not built: SessionEnd (codex-cli 0.141 has none), question chips, reply |
| 8 Simulator | Shipped | #37: Simulator tab: live mirror (ScreenCaptureKit, cropped to the screen by matching a `simctl` screenshot), device picker, deep link, Your apps, controls bar. Not proven: the Screen Recording prompt for the installed bundle |

Also shipped outside the phases: session titles from the transcript (#9) and every git call
run under config overrides and an exec sandbox (#7).

## Goal

Match every feature and every visible detail of Mote (trymote.app, demo in
<https://x.com/aryanshipsstuff/status/2132823674311049289>), and go past it where ShibaNotch
already knows more: PRs, CI, worktrees, disk. Keep ShibaNotch's identity (dachshund, Theme,
copy). Do not copy Mote's mascot, name, or text.

Reference: 35 s screen recording, 1 frame/s. The audio is music only (Whisper, run outside the
sandbox, returned three `Music` segments); every feature is named by an on-screen caption.

## Parity checklist

`Match` = same function and polish. `Exceed` = we do more. `Skip` = left out, with the reason.
Phase numbers refer to the plan below.

| Mote detail (from the frames) | Plan | Phase |
|---|---|---|
| Collapsed: mascot left, count + colored dot right (`• 3`) | Match; ours already has wings | 0 |
| Header: mascot + summary text ("2 working", "1 needs you") left, "• 1 server" + gear right | Match; text summary replaces the icon chips as the primary read | 0 |
| Tab bar: Inbox (badge), Agents (count), Chat, Servers (count), Usage, phone icon (live dot) | Match, plus PRs and Cleaner (see Shell) | 0 |
| "⌃⌥Space for keyboard" hint in the tab row | Match, showing our real hotkey; hidden once used 3 times | 0 |
| Approval banner: "Run this command? · folio", `$ npm run dev`, Deny/Allow, "…", ✕ | Have it; add the "…" menu (Always allow in this repo, Open session) | 0 |
| Question banner: chips + "Open in Ghostty" | Have chips; add an "Open in <terminal>" link from `focus` | 0 |
| Completion banner: summary line, 2 before/after thumbnails, URL, "+3% changed", Reply, Open | Have the strip; thumbnails in 4, Reply in 1 | 1, 4 |
| Agents list: avatar, name, agent kind, tool tag (`Bash`), activity line, status, age | Have most; add tool tag chip and right-aligned status+age column | 0 |
| Codex sessions marked "detected" | Exceed: real Codex hooks, not just detection | 7 |
| Agent detail: back chevron, avatar, name, kind, status · age, "Open session" | Match | 0 |
| Message field: attach (paperclip), schedule (clock), Send with ⏎ glyph | Match | 1 |
| "Sent from the notch": Delivered → "Claude picked it up 9:41 AM" | Match | 1 |
| Activity: "Editing Navigation.swift · now", newest first | Match | 0 |
| Before/After: Split slider, Side by side, Blink, Changes; "+3% changed"; "1 of 1" pager | Match | 4 |
| Before/After footer: copy, reveal in Finder, open, "Attach to reply" | Match | 4 |
| Before/After header: `localhost:3000 /`, time, the prompt that caused it | Match | 4 |
| Chat: Claude / Codex / Grok, model picker (Default/Sonnet/Opus/Haiku), empty state | Match Claude and Codex; Grok skipped (no CLI on this Mac) | 6 |
| Chat thread: title, "Answering" status, Copy, Stop, "sends when this answer is done" queue | Match | 6 |
| Chat: "Continue in Terminal", new chat, delete | Match | 6 |
| Servers: name `:3000`, `npm run dev`, cpu % and RAM, uptime, log toggle, restart, stop | Match | 3 |
| Servers: Projects with script chips (dev/build/lint), "+ Add project" | Match | 3 |
| Simulator: live mirror, device name + iOS + resolution, URL/deep link field, Your apps list, controls bar | Match | 8 |
| Usage: per-agent 5-hour and weekly bars, reset time, plan badge (Max/Plus), source note | Match for Codex; Claude depends on data (see Data) | 5 |
| Usage: Activity table (today, 5-hour window, 7 days: tokens, $, msgs, sessions) | Match | 5 |
| Usage: "Show in notch" toggle | Match: shows the tightest limit in the collapsed wing | 5 |
| Inbox: limit reached card, "Was: Updating the navigation", Resume when it resets, Edit…, Something else…, Open in Claude | Match | 5 |
| "Resume unattended if it isn't open anywhere", "Mac must stay awake" note | Match, with a power assertion while a resume is scheduled | 5 |
| Scheduled list: "Continue where you left off · studio · 10:20 AM · in 38m", Cancel | Match | 5 |

### Beyond Mote

| Feature | Why only we can | Phase |
|---|---|---|
| Session card shows branch, PR, CI, unresolved threads | Already built (round 2) | done |
| "Ask it to fix" on red CI or open review threads, sent to the session on that branch | Session↔PR + reply socket | 1 |
| Code diff per turn ("4 files +38 −12"), Changes mode shows the diff | Snapshot of the worktree at prompt time, through a copy of the index | 2 |
| Merged PR + ended session → "Clean worktree" on the card | Cleaner + Session↔PR | 2 |
| Before/After for the iOS simulator, not only localhost | Simulator capture | 8 |
| Cleaner tab (disk) | Already built | done |

## Data sources and proof

Proof levels: 1 = said so, 2 = pointed at source or docs, 3 = walked the steps, 4 = ran it.

| Source | What it gives | Proof |
|---|---|---|
| Claude Code hooks (existing) | phases, tool labels, prompts, approvals, questions | 4 (shipping) |
| Session inbox socket `CLAUDE_CODE_MESSAGING_SOCKET` | send text into a live session | 4 (`docs/reply-from-notch-spike.md`) |
| `~/.claude/projects/*/*.jsonl` `message.usage` | input, output, cache tokens per assistant message | 4 (read from local transcripts) |
| Claude transcript `isApiErrorMessage: true` entries | API error text (seen: "Login expired") | 4 for the field; limit-reached text **unproven**, no sample on disk |
| Claude statusLine stdin `rate_limits.five_hour` / `.seven_day` `.used_percentage`, `.resets_at` | 5-hour and weekly %, reset time (Pro/Max/Ultra, after the first API response) | 2 ([statusline docs](https://code.claude.com/docs/en/statusline)) |
| Claude `StopFailure` hook, `error: "rate_limit"` | turn ended on a rate limit; no reset time in the input | 2 ([hooks docs](https://code.claude.com/docs/en/hooks)); plan-limit path **unproven** |
| Claude `Notification` `quota_auto_resume_*` (v2.1.234+), `autoContinueAtUsageLimit` setting | Claude Code may resume on its own after a limit | 2, behaviour **unproven** |
| `~/.codex/sessions/**/rollout-*.jsonl` `token_count.rate_limits` | `primary`/`secondary` `used_percent`, `window_minutes` (300, 10080), `resets_at`, `plan_type` | 4 (read from local transcripts) |
| `~/.codex/hooks.json` | Codex supports SessionStart, UserPromptSubmit, PreToolUse, PermissionRequest, Stop hooks (0.141; 0.155 adds SessionEnd) | 4 (real codex-cli 0.155 sessions reached the notch, marked Codex) |
| Listening ports per process (`proc_pidinfo` + `proc_pidfdinfo`, not `lsof`) | which dev server belongs to which cwd, 7.9 ms per scan; cpu % and footprint per pid | 4 (`docs/spike-servers.md`). Port → pid → cwd ships as `ListeningPorts` since #10; cpu and memory exist only in the spike. Dev-server classifier 3, Expo detection 2 |
| ScreenCaptureKit stream on the Simulator window; `xcrun simctl io <udid> screenshot` | live mirror at ~48 fps (SCK); native-resolution stills at ~1 fps (`simctl`); `listapps`, `openurl`, `status_bar`, `ui appearance` | 4 (`docs/spike-simulator.md`). Bezel crop, minimized window, Screen Recording prompt **unproven** |
| `WKWebView.takeSnapshot` in an invisible window (alpha 0), not with no window | localhost screenshots, ~0.7 s per capture on a quiet page, up to 5 s (+2 s grace) on a page that keeps changing, captures run one at a time, pixel diff ~5 ms | 4 (`docs/spike-web-snapshot.md`; shipping since #10). 1× display, locked screen, full-screen Space **unproven** |

Every row that started at level 1 has had its spike; the notes are linked in the table.

## Shell (phase 0)

Every Mote screen needs a container ShibaNotch lacks.

**Tabs.** `PanelTab` becomes `inbox, agents, prs, chat, servers, usage, cleaner, device`.
Text tabs: Inbox, Agents, PRs, Chat, Servers, Usage. Icon tabs at the trailing end: broom
(Cleaner) and phone (Simulator, with a live dot). A count follows the label in secondary text; the
Inbox count is a filled orange badge because it means "you are blocking something". A tab whose
feature has not shipped yet is not shown.

**Inbox replaces the lock.** Approvals, questions, completions, limit-reached cards and failing
CI all land in Inbox, newest first. Today a pending approval locks the panel to Now. Instead,
expanding while something waits opens on Inbox, and the other tabs stay usable. The collapsed
banners (approval, question, completion) stay as they are: they are the fast path.

**Agents** is today's Sessions list. PR rows move to their own PRs tab (Mine/Review stays).

**Detail views.** Tapping an agent row pushes a detail view inside the tab: back chevron, header,
message field, Sent from the notch, Before/After (when it exists), Activity. Escape or the
chevron goes back. The push slides 12pt + fades, 200ms `.timingCurve(0.23, 1, 0.32, 1)`;
going back is 150ms.

**Height.** `expandedSize` (560×420) stays the default. Detail views and the Simulator tab may
grow to `min(640, screen height − 80)`. The panel shape already hugs content height, so this
is a per-view cap, not a new window size.

**Activity buffer.** `AgentSession.activity` keeps one label. Add a ring buffer of the last 20
`(label, tool, at)` per session in NotchCore, filled by PreToolUse, cleared on SessionEnd.

## Phases

Order is by dependency, not appeal.

0. **Shell**: tabs, Inbox, header summary, agent detail with Activity, approval "…" menu,
   "Open in <terminal>", hotkey hint. No new data sources.
1. **Reply socket**: message field, Sent from the notch with Delivered → Picked up (matched by
   the next UserPromptSubmit carrying the same text), scheduled send (clock), Reply on the
   completion banner, "Ask it to fix" on red CI. Unblocks 4's Attach and 5's resume.
2. **Turn diff**: at UserPromptSubmit, `add -A` and `write-tree` on a copy of the index
   (`GIT_INDEX_FILE`) into a private object directory, so untracked files count and the real
   index is never touched; diff at Stop. Claude Code waits for the hook before the model starts,
   but the hook gives up after 1 s, so a slower snapshot can include the turn's first edit.
   `git stash create` was rejected: it drops untracked files and refreshes the real index.
   "4 files +38 −12" on the completion banner and card; file list with per-file diff in detail.
   "Clean worktree" on ended + merged sessions.
3. **Servers**: spike port→cwd mapping first. Detect dev servers under any session cwd; cpu/RAM
   from `proc_pidinfo`; logs and restart only for servers the notch starts; Projects from
   `package.json` scripts and `repos.conf`.
4. **Before/After**: spike `WKWebView` snapshot first. Capture the session's server URL at
   UserPromptSubmit and Stop; pixel diff for "% changed" and the Changes heatmap; Split (drag
   handle, `clip` by a mask), Side by side, Blink (toggle every 600ms while hovered), pager for
   several captures; Attach to reply sends the PNG path in the message so Claude can Read it.
5. **Usage + resume**: Codex limits from rollout files; tokens and $ from both transcript
   formats; Claude limits from a statusLine wrapper that forwards the stdin JSON to the notch
   socket and then runs shiba's existing statusLine command unchanged. Limit-reached card from
   `StopFailure` (`rate_limit`) plus the latest `resets_at`. Limit-reached Inbox card, Resume when it
   resets (socket send at reset + 1 min), Edit…, Something else…, Scheduled list with Cancel,
   unattended resume (`claude --resume <id>` in a new terminal only when no live process holds
   the session) with `IOPMAssertionCreateWithName` while anything is scheduled.
6. **Chat**: `claude -p --output-format stream-json --model <m>` and `codex exec`; history in
   `~/Library/Application Support/ShibaNotch/chats/`; Continue in Terminal runs
   `claude --resume <id>`.
7. **Codex agents**: install a ShibaNotch entry in `~/.codex/hooks.json` next to any existing entries;
   approvals and activity for Codex sessions.
8. **Simulator**: spike ScreenCaptureKit on the Simulator window vs `simctl io` polling; device
   picker, deep link field (`simctl openurl`), app list (`simctl listapps`), controls bar
   (pause, screenshot, record, appearance, clock override `9:41`).

## Design rules (SwiftUI)

Interface rules for new views, mapped to what the code already uses:

- Press feedback: `PressScaleStyle` scale 0.96, `.easeOut(duration: 0.1)`. Every new button.
- State swaps of icons and chips: scale 0.25→1, opacity 0→1, blur 4→0,
  `.spring(duration: 0.3, bounce: 0)` (as `ChipEffect` does).
- Enter/move: `.timingCurve(0.23, 1, 0.32, 1)` ("ease-out" strong), 200ms; exits 150ms, a
  fixed 4pt offset, never full height.
- The hotkey opens and closes the panel with no animation. Hover open keeps its current motion.
- No animation on tab switches (tens per day). The selected pill moves instantly.
- Radii stay concentric: panel 26, card 14 with 8 padding, controls 6. A card inside a card uses
  14 − inner padding.
- Group with space: 8pt inside a group, 16pt+ between groups; section headers in caps tertiary
  (`SENT FROM THE NOTCH 1`, `ACTIVITY`), matching Mote's hierarchy.
- Image outlines: 1pt `Color.white.opacity(0.1)` on every screenshot and thumbnail.
- Numbers use `.monospacedDigit()` and `.numericText` content transitions.
- Every animated state also has a static cue (color, icon or label).
- Reduce Motion: keep opacity, drop offsets and scale.

## Open questions

- Claude Code has its own auto-continue (`autoContinueAtUsageLimit`, `quota_auto_resume_*`
  notifications). Phase 5 spike: if it works for desktop sessions, "Resume when it resets" turns
  that setting on and shows its state instead of sending our own message.
- Grok: skip unless shiba uses a Grok CLI.
