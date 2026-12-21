# Claude Code and Codex hooks for ShibaNotch

`notch-hook.sh` forwards each hook payload to the app over
`~/Library/Application Support/ShibaNotch/notch.sock`.

- `notch-hook.sh event` posts status updates (prompt sent, tool running, notification, stop,
  session end). It gives up after 1 second, prints nothing and always exits 0, so a closed app
  never slows a session down.
- `notch-hook.sh approval` posts a permission request and prints the notch's answer. If the app
  is not running, times out or errors, it prints `{}` and Claude Code shows its own terminal
  prompt as usual. If nobody clicks in the notch within `approvalWindowSeconds` (default 30,
  set in `~/.config/shiba-notch/config.json`), the app answers `{}` the same way.
- Both modes add a `focus` object to the payload with `host_session_id`, `entrypoint`,
  `term_program`, `app_bundle_id`, `tmux_pane` and `messaging_socket`, read from
  `CLAUDE_CODE_HOST_SESSION_ID`, `CLAUDE_CODE_ENTRYPOINT`, `TERM_PROGRAM`,
  `__CFBundleIdentifier`, `TMUX_PANE` and `CLAUDE_CODE_MESSAGING_SOCKET`; unset ones are left
  out. macOS sets `__CFBundleIdentifier` for the terminal app, so outside tmux a terminal the
  app has no entry for still comes forward, as does one whose `TERM_PROGRAM` names another app
  (cmux says `ghostty`). The messaging socket is where a
  reply typed in the notch is sent. `CLAUDE_CODE_MESSAGING_TOKEN` is deliberately not
  forwarded: without it the session frames a notch reply as a message from another sender. Clicking a
  session row uses it to switch the Claude desktop app to that session, or to switch the tmux
  pane, or to bring the terminal forward. The merge uses `jq`, then `python3`; with neither the
  payload is posted unchanged and click-to-focus falls back to activating Claude. On a Mac
  without the Command Line Tools, `/usr/bin/python3` is a stub that offers to install them, so
  keep `jq` (shipped in `/usr/bin` since macOS 15) on PATH.
- The app also reads `~/.claude/sessions/*.json`, which Claude Code writes for each running
  session, at launch, every minute, and every 3 seconds while one is busy. It lists sessions that
  have sent no hook yet and drops crashed ones. For a terminal session without a hook it reads
  `TERM_PROGRAM`, `__CFBundleIdentifier` and `TMUX_PANE` from the process. A session with no such
  file, as in Codex, leaves after 30 minutes without an event.
- `notch-hook.sh question` posts an AskUserQuestion call before Claude Code shows it. Claude Code
  locks its own question while this hook waits, so the app answers `{}` at once, except for a Code
  chat: its `claude -p` run has no question of its own, so the chips' answer goes back here as
  `allow` plus `updatedInput` with `answers`.
- After that `{}`, Claude Code opens its question and sends a `PermissionRequest` for
  `AskUserQuestion`. The app holds that one and shows chips; an answer goes back as `allow` plus
  `updatedInput` with `answers` inside `decision`. The question in Claude stays usable meanwhile,
  and the first answer counts. The hooks reference documents `updatedInput` here but not for
  AskUserQuestion; it was checked with the Claude desktop app only, not in a terminal. Only a
  single, single-choice question gets chips; any other shape, a timeout (`approvalWindowSeconds`),
  a closed app or an error prints `{}`.
- None of the installed hooks reports an answer given in Claude, so the chips leave at the session's next
  `PreToolUse`, `Stop`, `UserPromptSubmit` or `SessionEnd`. Events with an `agent_id` come from a
  subagent and do not count.
- The app treats end-of-input on an approval connection as the hook having gone away and answers
  `{}` at once. A custom client must keep its write side open until the reply arrives; curl does.

## Install

Open Settings → **Agents** in the installed app and click **Connect** next to Claude Code.
Connect edits `~/.claude/settings.json`:

- It adds one matcher group per row below to the `hooks` object, each holding a single
  `{"type": "command", "command": "<script> <mode>", "timeout": <seconds>}` hook. `<script>`
  is `ShibaNotch.app/Contents/Resources/notch-hook.sh` inside the running app, shell-quoted
  when the path needs it.

  | Event | Matcher | Mode | Timeout |
  |---|---|---|---|
  | `PermissionRequest` | `""` | `approval` | 130 |
  | `UserPromptSubmit` | `""` | `event` | 5 |
  | `PreToolUse` | `""` | `event` | 5 |
  | `PreToolUse` | `AskUserQuestion` | `question` | 130 |
  | `Notification` | `""` | `event` | 5 |
  | `Stop` | `""` | `event` | 5 |
  | `SessionEnd` | `""` | `event` | 5 |

- A hook whose program is named `notch-hook.sh` counts as ShibaNotch's, wherever it lives. One
  that already fills a row (same event, matcher and mode) is rewritten in place to the app's
  path and timeout; that is how an install pointing at a repo checkout moves to the app. Extra
  copies are removed. Every other key, hook and matcher group is left as it was, in its order.
- Before writing it copies the file to `settings.json.shibanotch-backup-<UTC time>` in the same
  folder and keeps the newest 5. The new file is written beside the old one and renamed over
  it. If `settings.json` is a symlink, the file it points at is replaced and the link stays;
  the backups go beside the link, so none land in a dotfiles repo.
- The file is printed back with its own indent, the way Claude Code writes it. A file in that
  format differs only in the hooks Connect touched; a hand-formatted one is re-indented.
- It refuses, and changes nothing, when the file is not valid JSON, when the top level or
  `hooks` is not an object, or when an event it needs is not an array.
- **Disconnect** removes only the `notch-hook.sh` hooks, then any matcher group, event or
  `hooks` object that removing them left empty.

The status line next to Claude Code reads Connected, Not connected, Partially connected (and
which rows are missing) or Outdated (hooks run a `notch-hook.sh` at another path).

Connect is off while the app runs from outside an `Applications` folder, so hooks never point
at a `build/` copy that a later clean removes, or at a disk image that gets ejected. Move
ShibaNotch to Applications and open it there first.

To wire it by hand instead, add the same block with your own script path:

```json
{
  "hooks": {
    "PermissionRequest": [
      {
        "matcher": "",
        "hooks": [
          { "type": "command", "command": "/path/to/notch-hook.sh approval", "timeout": 130 }
        ]
      }
    ],
    "UserPromptSubmit": [
      { "matcher": "", "hooks": [{ "type": "command", "command": "/path/to/notch-hook.sh event", "timeout": 5 }] }
    ],
    "PreToolUse": [
      { "matcher": "", "hooks": [{ "type": "command", "command": "/path/to/notch-hook.sh event", "timeout": 5 }] },
      { "matcher": "AskUserQuestion", "hooks": [{ "type": "command", "command": "/path/to/notch-hook.sh question", "timeout": 130 }] }
    ],
    "Notification": [
      { "matcher": "", "hooks": [{ "type": "command", "command": "/path/to/notch-hook.sh event", "timeout": 5 }] }
    ],
    "Stop": [
      { "matcher": "", "hooks": [{ "type": "command", "command": "/path/to/notch-hook.sh event", "timeout": 5 }] }
    ],
    "SessionEnd": [
      { "matcher": "", "hooks": [{ "type": "command", "command": "/path/to/notch-hook.sh event", "timeout": 5 }] }
    ]
  }
}
```

The approval and question `timeout` (130 s) is longer than the script's own
`curl --max-time 120`, so the script always gets to print `{}` before Claude Code kills it.

## Codex

Codex reads hooks from `~/.codex/hooks.json` (or `$CODEX_HOME/hooks.json`) in the same shape:
event, matcher group, handler ([Codex hooks docs](https://learn.chatgpt.com/docs/hooks)). Click
**Connect** next to Codex in Settings → **Agents**. It edits that file the way the Claude Code
Connect edits `settings.json` (same backups, atomic write, refusals and Disconnect), with these
rows:

| Event | Matcher | Mode | Timeout |
|---|---|---|---|
| `SessionStart` | `""` | `event codex` | 5 |
| `PermissionRequest` | `""` | `approval codex` | 130 |
| `UserPromptSubmit` | `""` | `event codex` | 5 |
| `PreToolUse` | `""` | `event codex` | 5 |
| `Stop` | `""` | `event codex` | 5 |

- The second word, `codex`, makes the script send an `X-Shiba-Agent: codex` header, and the
  app marks the session as Codex. It also drops `CLAUDE_CODE_HOST_SESSION_ID`,
  `CLAUDE_CODE_ENTRYPOINT` and `CLAUDE_CODE_MESSAGING_SOCKET`, which a Codex started from inside
  a Claude Code session inherits; only `TERM_PROGRAM`, `__CFBundleIdentifier` and `TMUX_PANE`
  describe a Codex session. Open brings forward the app Codex runs in, which is Claude for a
  Codex started inside the Claude desktop app; with no known app, it opens ChatGPT (Codex's
  desktop app).
- New groups go after the ones already in the file. Codex records trust per hook as
  `<file>:<event>:<group>:<hook>`, so hooks already there keep their position and their trust.
  Disconnect can move hooks added after ShibaNotch's up a slot, and Codex then asks to trust
  them again.
- Codex runs a hook only after you trust its exact definition. After Connect, Update or a
  timeout change, the next Codex session shows "Hooks need review"; trust the ShibaNotch entries
  there, or type `/hooks` in a session that is already open. ShibaNotch does not
  write trust into `config.toml`.
- codex-cli 0.141 has no `Notification`, `SessionEnd` or `AskUserQuestion`. A Codex row goes
  idle at Stop and leaves after 30 minutes without an event; it gets no question
  chips and no reply field (Codex has no messaging socket).
- `apply_patch` sends the whole patch as `tool_input.command`. Activity and approvals show the
  file names from its `*** Add/Update/Delete File:` lines, as in "Edit Navigation.swift and 1
  more".
- Codex rejects a `PermissionRequest` answer that carries `updatedPermissions`, so a Codex
  approval never offers **Always allow in this repo**.

## The `shiba` command

`hooks/shiba` lets an agent, or any script, put things in the notch. Link it onto your PATH:

```bash
ln -s /path/to/shiba-notch/hooks/shiba ~/.local/bin/shiba
```

- `shiba proof <before.png> <after.png> [--title T] [--url U]` shows the pair in the
  session's Before/After viewer, labelled "Sent by agent", as the newest entry in its pager.
  `shiba proof <after.png>` sends an After alone. Outside any agent session the images go to
  the Inbox as a Photos card instead.
- `shiba notify "<title>" [--body B] [--project P]` shows a Finished banner and an Inbox
  card. From a script outside an agent session the card has no Open button.
- `shiba send <file>…` puts up to 10 files in the Inbox as a Photos or Files card, with Quick
  Look, Reveal and Attach to reply. It stays until closed.
- `shiba sim-shot [file.png]` saves a PNG of the simulator the Simulator tab shows (else the
  first booted one) and prints its path; without a file it writes one in `$TMPDIR`. The tab
  says "An agent saved …" while it shows that device. It exits 1 when no simulator runs.

The session comes from `CLAUDE_CODE_SESSION_ID`, which Claude Code sets for the commands it
runs; without it the app picks the live session whose folder holds the current directory.
Images are PNG, JPEG or HEIC (`send` also takes PDF), at most 25 MB each. The CLI checks the
extension and the app checks the first bytes. The app copies each file into
`~/Library/Application Support/ShibaNotch/agent-files` (0700) and never reads the original
again. With Settings → Agents › Keep agent screenshots off (the default), copies are
deleted when their session ends or their card is closed, and leftovers at the next launch.

`shiba` exits 3 when ShibaNotch is not running, 2 on bad arguments and 1 when the app refuses
a file. It needs `curl` and `jq`, both in `/usr/bin` on macOS 15 and later.

### Telling Claude to use it

Paste this into a project's `CLAUDE.md`:

```markdown
## Showing UI changes

After a change that is visible in the UI (layout, styling, copy, a new screen), take a
screenshot of the affected screen before and after the change and run
`shiba proof before.png after.png --title "<what changed>" --url <page URL>`.
Use `shiba proof after.png` when there is no Before. Skip it for changes nobody can see.
Run `shiba --help` for the other commands.
```

For a mobile app, the screenshots come from the simulator or emulator. Add the line for
your platform to the snippet:

```markdown
Take iOS Simulator screenshots with `shiba sim-shot <file>.png`.
Take Android emulator screenshots with `adb exec-out screencap -p > <file>.png`.
```

ShibaNotch's own page capture only sees localhost web pages, so a simulator or emulator
screen reaches the Before/After viewer only through `shiba proof`.
