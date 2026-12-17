# Claude Code hooks for ShibaNotch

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
  `term_program`, `tmux_pane` and `messaging_socket`, read from
  `CLAUDE_CODE_HOST_SESSION_ID`, `CLAUDE_CODE_ENTRYPOINT`, `TERM_PROGRAM`, `TMUX_PANE` and
  `CLAUDE_CODE_MESSAGING_SOCKET`; unset ones are left out. The messaging socket is where a
  reply typed in the notch is sent. `CLAUDE_CODE_MESSAGING_TOKEN` is deliberately not
  forwarded: without it the session frames a notch reply as a message from another sender. Clicking a
  session row uses it to switch the Claude desktop app to that session, or to switch the tmux
  pane, or to bring the terminal forward. The merge uses `jq`, then `python3`; with neither the
  payload is posted unchanged and click-to-focus falls back to activating Claude. On a Mac
  without the Command Line Tools, `/usr/bin/python3` is a stub that offers to install them, so
  keep `jq` (shipped in `/usr/bin` since macOS 15) on PATH.
- `notch-hook.sh question` posts an AskUserQuestion call and prints the notch's answer as
  `allow` plus `updatedInput` with `answers`. Only a single, single-choice question gets chips;
  any other shape, a timeout, a closed app or an error prints `{}` and Claude Code shows its own
  question. It uses the same `approvalWindowSeconds`. While it waits, the app or terminal does
  not show the question, so keep that window short.
- After a `{}` from the question hook, Claude Code also sends a `PermissionRequest` for
  `AskUserQuestion`. The app answers that one `{}` at once, so the question is not offered a
  second time as an Allow/Deny banner.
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
at a `build/` copy that a later clean removes. Install with `scripts/install.sh` first.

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

Codex shows as coming soon: the app does not read Codex events yet.
