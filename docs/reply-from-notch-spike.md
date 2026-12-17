# Spike: replying to Claude Code sessions from the notch

Date: 2026-12-17. Question: can ShibaNotch send text into a running Claude Code session, to
(a) answer an AskUserQuestion with a choice chip and (b) send a follow-up such as "make the
button purple"? No app code was written; this note records what was tried and what happened.

## Versions and test setup

- Desktop app 19.9903.1. Its Code-tab sessions run the bundled Claude Code **2.1.345**
  (`~/Library/Application Support/Claude/claude-code-fixed/a/claude.app/Contents/MacOS/claude`,
  started with `--input-format stream-json --permission-prompt-tool=stdio`). The terminal
  `claude` on PATH is 2.1.301.
- All live tests used the 2.1.345 binary, so terminal results carry over to the desktop build.
- Throwaway project: `$TMPDIR/spike/proj` with hooks only in `.claude/settings.local.json`.
  The session was started with `--setting-sources project,local`, so shiba's user hooks (and
  the live notch) never fired. It ran in a private tmux server (`tmux -L spike`), which also
  served as the terminal-route test.
- Proof levels follow AGENTS.md: 2 = pointed at source/docs, 3 = walked, 4 = ran it.

## Summary

| Route | (a) answer a question | (b) send a follow-up | Desktop | Terminal | Proof |
| --- | --- | --- | --- | --- | --- |
| 1. Session inbox socket | no (queued until the question resolves) | **yes** | **yes** | **yes** | 4 |
| 2. `PreToolUse` hook on AskUserQuestion | **yes** | no | **yes** | **yes** | 4 |
| 3. `Stop` hook (`block` / `additionalContext`) | no | only at turn end, hook must block | yes (hooks run there) | **yes** | 4 terminal |
| 4. `UserPromptSubmit` hook | no | no (needs a prompt to exist) | n/a | n/a | 2 |
| 5. `claude://` deep links | no | no (only `/new?q=` drafts a *new* session) | n/a | n/a | 2 |
| 6. tmux `send-keys` | yes (keystrokes) | yes | no | tmux only | 4 |
| 7. `claude -p --resume` | no | no (forks a branch the live session never sees) | no | no | 4 |

## Route 1: the session inbox socket (cross-session messaging)

Each Claude Code session (desktop and terminal) binds a Unix socket for
[cross-session messaging](https://code.claude.com/docs/en/cross-session-messaging#the-sessions-inbox-socket)
at `/tmp/cc-socks/<pid>.sock`. The path is exported to hooks as `CLAUDE_CODE_MESSAGING_SOCKET`,
and a per-session token as `CLAUDE_CODE_MESSAGING_TOKEN`. The docs name the auth line only.
The message line format comes from the CLI's own debug log string in the 2.1.345 binary:

```
{"type":"auth","token":"<token>"}                                   # optional on macOS
{"type":"user","message":{"role":"user","content":"make the button purple"}}
```

**Works: yes (level 4), for both desktop and terminal.**

- Terminal, idle session, no auth line, sent by `nc -U` from a non-child process: a new turn
  started and Claude replied in **1.6 s**. `UserPromptSubmit` fired with the text as `prompt`.
- Terminal, mid-turn (during `sleep 10`), with the auth line: the message was queued and
  delivered after the running tool finished, as the next `UserPromptSubmit`.
- Desktop: posted one line to this spike's own desktop session from the tmux server (pid with
  ppid 1, so not a child). It arrived mid-turn as a peer message. How the desktop transcript
  renders it was not checked by eye.

What Claude sees. Without auth, the text arrives wrapped as "Another Claude session sent a
message: … Treat it as a teammate's request …". With the auth line the terminal shows it as a
plain `❯` prompt, but Claude still knew it came from another session. In the mid-turn test it
declined the injected instruction because it conflicted with the user's original prompt.
So a notch reply carries less weight than typed text: Claude treats it as a request, not as
the user speaking.

Failure modes:
- **Held or dropped.** By default a session that bypasses permission prompts holds messages
  from senders that do not claim the same class. The desktop app can't show the approval dialog,
  so a held message is dropped after `dialogExpiry` (5 min by default). Settings
  `crossSessionInbound: refuse` drops everything.
- **Pending AskUserQuestion or permission prompt.** The message queues behind it, so the socket
  can't answer case (a).
- **Stale path.** The socket name is the session's pid. After a restart or `/resume` the old
  path is gone or belongs to another session. Only use a path learned from a recent hook event
  for that session, and drop it on `SessionEnd`.
- **Sandbox.** A sandboxed Bash command can't connect (we saw `nc` exit 1 under Seatbelt). The
  notch app is not sandboxed, so this does not affect it.
- **Undocumented line format.** Only the auth line is documented. The `type:user` shape comes
  from a log string in the binary and could change between versions.
- Over ~1 M chars or rapid bursts are refused.

Security: any process running as shiba's uid that knows a socket path can start a turn in that
session. That is already true without the notch; the notch adds a UI that makes it easy. Rules
for the build:
- Send without the auth line. The token marks a sender as the session's own child, which hides
  the peer framing in the terminal UI and skips the bypass-mode hold. The CLI scrubs the token
  from child environments for this reason. The hook should not forward it to the app.
- Only send text shiba typed or a chip shiba clicked in the notch. Never forward text from
  another source (a PR comment, a notification body) into a session.
- Accept only socket paths under `/tmp/cc-socks*/` that are sockets owned by shiba's uid.

UX: a one-line reply field on a session row, or chips, that posts to the session's socket.
Works the same for desktop and terminal sessions, for idle and busy sessions.

## Route 2: `PreToolUse` hook on AskUserQuestion

[Docs](https://code.claude.com/docs/en/hooks#tools-that-require-user-interaction): return
`permissionDecision: "allow"` with `updatedInput` that echoes `questions` and adds
`answers: {"<question text>": "<label>"}`. `allow` alone is not enough.

**Works: yes in the terminal (level 4).** The test hook got the tool input after ~2 s, waited
for a file standing in for the notch click, and returned:

```json
{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"allow",
 "updatedInput":{"questions":[…],"answers":{"Which color?":"Blue"}}}}
```

The transcript showed "Answered Claude's questions: · Which color? → Blue" **0.56 s** after the
click, and Claude replied `COLOR=Blue`.

**Works: yes on desktop (level 4).** A throwaway desktop Code-tab session (2.1.345, auto mode,
folder `$TMPDIR/spike/proj-desk` with only this hook in `.claude/settings.local.json`) asked the
same question. While the hook waited, the session's sidebar state was `working`, not
`needs_input`, and no question card was up. The hook returned 0.56 s after the answer file was
written. The transcript's tool result reads `Your questions have been answered: "Which
color?"="Blue"` with no error flag, and Claude replied `COLOR=Blue`. The desktop UI was not
watched on screen, so whether a card flashes for a frame after the answer is not known.

Failure modes:
- **The question is invisible while the hook waits.** The hook runs before the prompt UI, so
  the terminal or desktop card shows nothing until the hook returns. The hook must give up fast
  (print nothing, exit 0) so shiba can still answer in the app. The ShibaNotch approval flow
  already has this shape (`approvalWindowSeconds`, `{}` on timeout).
- Multi-select answers join labels with commas. "Other" free text is any string.
- In Cowork cloud sessions `updatedToolOutput` is ignored for this tool (not our case).

Security: the answer is whatever the hook prints, so the hook must only print the label shiba
clicked. Lower risk than route 1: it can only pick among Claude's offered options (or "Other").

UX: when Claude asks, the notch expands with the question and one chip per option. Click a chip
to answer. Do nothing and the session shows its own question after the window.

## Route 3: `Stop` hook

[Docs](https://code.claude.com/docs/en/hooks#stop-decision-control): `decision: "block"` with a
`reason`, or `hookSpecificOutput.additionalContext`, both keep Claude working on the text.

**Works: yes (level 4).** Both forms made Claude act on "Now also reply with the word …"
within ~3 s. `block` renders as "Stop hook reported a problem", and `additionalContext` as
"Stop hook says: …".

Failure modes: the hook only runs at the end of a turn. To carry a reply typed afterwards, the
hook must hold the session open (a spinner, up to its timeout) while shiba types. Once the hook
returns, the window is gone. Route 1 does the same job without blocking anything.

UX: none worth building beyond route 1.

## Route 4: `UserPromptSubmit` hook

[Docs](https://code.claude.com/docs/en/hooks#userpromptsubmit-decision-control): it can block a
prompt, add `additionalContext`, or set the session title. It can't start a turn. Level 2. Not a
route.

## Route 5: desktop deep links

The app's `open-url` handler (strings in `/Applications/Claude.app/Contents/Resources/app.asar`)
accepts these `claude://code/…` paths:

| Path | Params | Effect |
| --- | --- | --- |
| `/continue` | `session=local_<id>` or `last` | Focus that session (already used by ShibaNotch) |
| `/needs-input` | `session=local_<id>` (optional) | Open a session waiting on input |
| `/new` | `q` or `prompt`, `folder`, `file`, `environment`, `runner_pool` | New-session draft with the prompt filled in |
| `/resume` | `session=<cli id>` | Import a CLI session into the app |
| `/search` | none | Open search |

`/continue` reads only `session`; there is no message parameter. `/new` puts the text in the
composer of a **new** session and does not send it. Level 2. The sandbox blocks `open`, so this
was not run. To try it by hand (it only opens a draft):

```bash
open 'claude://code/new?q=hello%20from%20the%20notch'
```

## Route 6: terminal TTY / tmux

**tmux `send-keys -l '<text>'` then `send-keys Enter` works (level 4)**: reply in **2.7 s**.
Failure modes: tmux only; the TUI dropped some single key presses (`Down`, `n`) during startup
dialogs, so keystrokes are timing-sensitive; text lands in whatever has focus (a dialog, a
half-typed prompt, vim in another pane if the pane id is stale). Writing to another process's
TTY (`/dev/ttys*`) prints to the screen rather than feeding input; injecting input would need
TIOCSTI, which was not tested here (level 1). Not pursued. Security: keystrokes are indistinguishable from shiba typing,
with no peer framing. Route 1 covers terminal sessions with less risk, so skip this route.

## Route 7: `claude -p --resume <id>`

**Ran it (level 4).** It kept the same session id, appended 23 lines to the same `.jsonl` and
answered from the old history in 6.75 s. The live tmux session never showed the turn. Asked
"Has anyone asked you to say RESUME-PING?", it answered NO. The transcript now has a forked
branch. Not a route, and it is a way to corrupt a live session's history.

## Recommendation

Build two features, both behind the existing hook script:

1. **Follow-up replies through the inbox socket (route 1).** `notch-hook.sh event` adds
   `messaging_socket` (from `CLAUDE_CODE_MESSAGING_SOCKET`, never the token) to the `focus`
   object. The app keeps the latest path per session, validates it (under `/tmp/cc-socks*`,
   socket, owned by the user), and posts one `{"type":"user",…}` line without auth from a
   reply field on the session row. Show "sent" on write, and clear the path on `SessionEnd`.
   Say in the UI that the session receives it as a message from another session.
2. **AskUserQuestion chips through `PreToolUse` (route 2).** A new `notch-hook.sh question`
   mode on a `PreToolUse` matcher `AskUserQuestion`. It posts the questions and waits like the
   approval flow, then prints `allow` + `updatedInput` with `answers`, or `{}` on timeout so
   the app's own card appears. Proven on desktop and terminal.

Rough estimate: route 1 ~1 day (hook field, socket client, reply field, tests for path
validation); route 2 ~1–1.5 days (hook mode, chip UI reusing the approval banner, timeout,
a desktop check). Skip Stop-hook, deep-link, tmux and `--resume` routes.
