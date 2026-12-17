# Spike: driving Claude Code and Codex for the Chat tab

Date: 2026-12-18. Question for phase 6 (Chat): how does ShibaNotch ask Claude Code or Codex a
quick question with no project, stream the reply, continue the same chat, stop it, and make
sure the question can never edit files or run commands?

Proof levels follow AGENTS.md: 2 = pointed at docs or `--help`, 3 = walked, 4 = ran it.

## Versions and setup

- Claude Code 2.1.301, codex-cli 0.141.0, macOS 26.3.
- Every run used an empty scratch folder as the working directory, outside the Claude Code
  sandbox (both CLIs need the network).
- Grok: `which grok` finds nothing on this Mac, so Grok is left out of the Chat tab.
- Context7 was over its monthly quota during the spike, so flags come from each CLI's own
  `--help`, the Codex docs page on non-interactive mode, and real runs.

## Claude Code

Command ShibaNotch runs (first message):

```
claude -p --output-format stream-json --verbose --include-partial-messages \
  --session-id <uuid> [--model <alias>] --tools "" --strict-mcp-config \
  --setting-sources "" --permission-prompts none
```

Follow-ups replace `--session-id <uuid>` with `--resume <uuid>`. The prompt goes on stdin: a
prompt starting with `--` came back answered ("4"), where as an argument it would be a flag (4).

| Need | How | Result | Proof |
| --- | --- | --- | --- |
| Streamed text | `--output-format stream-json --verbose --include-partial-messages` | `stream_event` lines whose `event.type` is `content_block_delta` and `event.delta.type` is `text_delta` carry `event.delta.text` ("h", "ello there") | 4 |
| Final answer | `result` line | `result`, `is_error`, `session_id`, `total_cost_usd` | 4 |
| Our own session id | `--session-id <uuid>` | the `init` line and the `result` line echo the uuid we passed | 4 |
| Follow-up in the same chat | `--resume <uuid>` | the model quoted its previous reply word for word | 4 |
| Resume after an early Stop | `SIGTERM` 0.3 s after launch (no stdout yet), and again mid-answer, then `--resume` | both resumed with the earlier prompt in context: the session is on disk before the first line | 4 |
| Reusing `--session-id` | second launch with the same id | exits 1, "Session ID <uuid> is already in use." So the first launch of a chat uses `--session-id`, every later one `--resume` | 4 |
| Resume of a missing session | `--resume <unknown uuid>` | exit 1, stderr "No conversation found with session ID: …", `result.subtype` `error_during_execution` | 4 |
| Doubled text | `--include-partial-messages` | text arrives as `text_delta` events and again in the full `assistant` line; a turn that tried tools has several `assistant` lines and `result.result` holds only the last. The reply is built from deltas only | 4 |
| Errors flagged | `result.is_error` | an error still says `subtype: "success"`, so `is_error` decides | 4 |
| No tools | `--tools ""` | `init.tools` is `[]`. The model still tried `Bash`, `Glob` and `Read`; each came back as `tool_result` with `is_error: true`, "No such tool available" | 4 |
| No MCP tools | `--strict-mcp-config` with no `--mcp-config` | `init.mcp_servers` is `[]` | 4 |
| No user hooks | `--setting-sources ""` | without it, four `SessionStart` hooks from user settings ran (ShibaNotch's own hooks included, so a chat would show up as an agent). With it, no `hook_started` lines | 4 |
| Nobody answers prompts | `--permission-prompts none` | anything that would prompt is denied (with no tools nothing prompts; belt and braces) | 2 |
| Models | `--model` takes an alias (`fable`, `opus`, `sonnet`) or a full name | `--model haiku` ran as `claude-haiku-5-5` | 4 for haiku, 2 for the rest |
| Stop | `SIGTERM` to the process | exit 143, stream ends mid-answer; the session stays on disk | 4 |
| Neutral folder | cwd | sessions are stored under `~/.claude/projects/<cwd with dashes>/`. In 2.1.301 `claude --resume <uuid>` also finds a session started from another folder, and the resumed run works in the new folder | 4 |

Errors. The assistant line carries an `error` code and the text, and the `result` line has
`is_error: true` with the same text:

| Case | `assistant.error` | text | Proof |
| --- | --- | --- | --- |
| Not logged in (`--bare` skips the keychain) | `authentication_failed` | "Not logged in · Please run /login" | 4 |
| Unknown model | `model_not_found` | "There's an issue with the selected model (…)" , `api_error_status: 404` | 4 |
| Rate limited | `rate_limit` | not seen; a `rate_limit_event` line with `status` and `resetsAt` arrives on every run | 2 for the code, 4 for the event |
| Binary missing | spawn fails | handled before launch | 3 |

`--bare` is not usable for chats: it also skips keychain reads, which is where the login lives.

## Codex

Command ShibaNotch runs (first message):

```
codex exec --json --skip-git-repo-check --ignore-user-config --ignore-rules \
  -s read-only --disable shell_tool --disable unified_exec [-m <model>] -C <dir> -
```

Follow-ups: the same options, then `resume <thread_id> -`. The `-` reads the prompt from stdin,
which ShibaNotch writes and closes; `codex exec … resume <id> -` with "-hi" on stdin parsed
through to the login check (4). With stdin left open and a prompt argument, Codex prints
"Reading additional input from stdin..." and waits.

| Need | How | Result | Proof |
| --- | --- | --- | --- |
| Event stream | `--json` | JSONL: `thread.started` (`thread_id`), `turn.started`, `item.*`, `turn.completed`, `turn.failed`, `error` | 4 for the lines seen, 2 for `item.completed` |
| Answer text | `item.completed` with `item.type == "agent_message"`, `item.text` | whole messages, not token deltas; the tab shows each message as it lands | 2 (docs sample) |
| Follow-up | `codex exec … resume <thread_id> <prompt>` | parses and keeps the same `thread_id` | 4 for parsing; answer **unproven** (see login) |
| Read-only | `-s read-only` | Codex's default for `exec`; shell commands could still read files | 2 |
| No shell | `--disable shell_tool --disable unified_exec` | accepted; tool list not printed by Codex, so absence is **unproven** past the flags | 2 |
| No user config, hooks, MCP | `--ignore-user-config --ignore-rules` | `config.toml` (MCP servers, hooks) and `.rules` are skipped; auth still loads | 2 |
| Default model | `--ignore-user-config` also drops the user's `model = …` | ShibaNotch reads the top-level `model` from `~/.codex/config.toml` and passes `-m` itself, so Default means the user's default | 3 |
| `apply_patch` | not a shell tool, so the two `--disable` flags do not remove it | `-s read-only` should refuse the write; **unproven** | 2 |
| Terminal resume | `codex resume <SESSION_ID>` (interactive) | from `codex resume --help` | 2 |
| Models | `-m <slug>` | `~/.codex/models_cache.json` lists the models this account can use; entries with `visibility: "list"` are the ones Codex's own picker shows | 4 for the file |
| Not logged in | `turn.failed.error.message` | "Your access token could not be refreshed. Please log out and sign in again." (`codex login status` still said "Logged in") | 4 |

Codex was signed out on this Mac during the spike (its refresh token was rejected), so no
Codex answer was streamed. Every success path for Codex is level 2 until someone runs it
signed in.

## Decisions for the app

- One process per message. Stop sends `SIGTERM` to the process group, then `SIGKILL` after
  2 s. ShibaNotch spawns the CLI as the leader of its own process group so any helpers go too.
- A Chat-mode chat runs in `~/Library/Application Support/ShibaNotch/chat-workspace`, empty
  and never a project; Ask and Code chats run in their project (see "Modes" below).
  "Continue in Terminal" `cd`s into the same folder before `claude --resume <uuid>` or
  `codex resume <thread_id>`.
- Claude chats pick their session id up front (`--session-id`), so the id is saved before the
  first reply; once a launch has spawned, later messages use `--resume`. If `--resume` reports
  "No conversation found", the runner starts the session again with `--session-id`. Codex
  chats save the `thread_id` from `thread.started`.
- Claude gets `--append-system-prompt` saying it has no tools, so it answers instead of trying
  Bash, Glob and Read first.
- stderr is drained and never shown as the error: Codex prints a PATH warning there on every
  run. The one stderr text the runner reads is Claude's "No conversation found".
- Neither CLI is on the PATH an app launched from Finder gets (both live in `~/.local/bin`),
  so the runner looks in `~/.local/bin`, the Homebrew folders and `/usr/local/bin`, then asks
  a login shell (`zsh -lc 'command -v <name>'`) once.
- Error text shown to the user comes from the code, not from the CLI's own wording, except for
  unknown errors, which show the CLI's message.

## Attachments

Spiked with claude 2.1.301 (`--model haiku`) and codex-cli 0.141.0, the same no-tools flags
as above. Each row was rerun by a second agent trying to refute it; all held.

### Claude

| Question | Answer | Proof |
| --- | --- | --- |
| How files go in | `--input-format stream-json`: one user message per stdin line, `{"type":"user","message":{"role":"user","content":[blocks…, {"type":"text","text":…}]}}`, then stdin closes | 4 |
| Images | base64 `image` block. PNG, JPEG, GIF, WebP and HEIC all worked; the CLI decodes the bytes and re-encodes, so the declared `media_type` barely matters | 4 |
| PDFs | base64 `document` block, `application/pdf` | 4 |
| Text and code | `document` block with `source.type: "text"` and `media_type: "text/plain"`; base64 text, or `text/x-python` / `text/markdown`, is rejected | 4 |
| Resume | `--resume` with stream-json input recalls an image sent earlier | 4 |
| stdin | the process answers each line and exits only when stdin closes | 4 |
| A refused file | a synthetic `assistant` line with `error: "invalid_request"` and `model: "<synthetic>"`, then a normal answer; `result.is_error` stays false and the error text never streams as `text_delta` | 4 |
| Silent drops | bytes that are not an image, and a PDF between 15 MB (worked) and 25 MB (dropped), are removed with no error at all | 4 |
| Transcript size | every file is kept as base64 in `~/.claude/projects/<cwd>/<id>.jsonl` | 4 |

### Codex

| Question | Answer | Proof |
| --- | --- | --- |
| How files go in | images only, `-i/--image`; the CLI reads the file itself and inlines it as `input_image`, so the read-only sandbox and the disabled shell do not matter | 4 |
| Argument order | in `exec`, `-i` takes several values, so `-i a.png -` reads `-` as a second image. `--image=<path>` (one per file) before `resume <id> -` parses cleanly | 4 |
| Commas | `--image=a.png,b.png` is two images, so a path with a comma breaks | 4 |
| Formats | PNG, JPEG, WebP as they are; GIF and TIFF converted; BMP, HEIC, SVG, PDF and text refused with only a note in the prompt, never an error | 4 |
| Paths | relative paths resolve against the process cwd, not `-C` | 4 |
| Non-image files | no option for them; the docs list images only | 2 |
| A signed-in answer about an image | **unproven**: Codex is signed out here; every run stops at the login error after the image is read | — |

### Decisions for the app

- Every Claude message is sent as stream-json, with or without files, so there is one path.
  The line is written by a compact encoder (the CLI reads one JSON value per line).
- Files are checked when they are attached, because both CLIs drop bad files silently: an
  image must decode (HEIC, TIFF and BMP are converted to PNG, which both CLIs take), a PDF must
  start with `%PDF` and open, and text must be UTF-8 with no NUL byte. Limits: 10 MB per image,
  15 MB per PDF, 256 KB per text file, 20 MB per message.
- An attached file is copied to `~/Library/Application Support/ShibaNotch/chat-attachments/`
  as `<uuid>.<ext>`, so the chat keeps working when the original moves and no path holds a
  comma. Deleting a chat deletes its files; at launch, files no chat refers to are removed.
- Codex gets images as `--image=<absolute path>` before `resume`, and text files and a PDF's
  text (PDFKit) inlined into the prompt inside `<file name="…">` tags. A PDF with no text
  layer fails the message with a clear error instead of sending nothing.
- A message with files and no text sends "Here is the attached file." (or "files"), since
  neither CLI is proven to take an empty prompt next to a file.
- `invalid_request` from Claude marks the answer failed with "couldn't read a file in this
  chat", keeping the answer text.

### Checked through ChatRunner with the real `claude` (level 4)

- An image, a PDF and a Swift file each answered correctly (`Red`, `PINEAPPLE42`,
  `TURQUOISE-PELICAN`); a follow-up recalled the image's colour after `--resume`.
- A file-only message was read; Stop mid-answer kept the partial text; the workspace stayed
  empty; a prompt starting with `--` worked.
- Encoding a 12 MB PDF took about 35 ms when run on the main actor; the runner builds the
  payload on a detached task instead (6–12 ms of main-actor gap measured).

## Modes: Chat, Ask and Code

Checked with `claude` 2.1.301 and `codex` 0.141.0 in throwaway projects.

| Mode | Claude | Codex |
| --- | --- | --- |
| Chat | as above: `--tools ""`, `--setting-sources ""`, empty folder | as above: read-only sandbox, shell off, empty folder |
| Ask | `--tools "Read,Grep,Glob" --restricted --add-dir <project> --strict-mcp-config --permission-mode manual --permission-prompts none`, cwd = project, env `CLAUDE_CODE_ADDITIONAL_DIRECTORIES_CLAUDE_MD=1` | `-s read-only -C <project> -c skills.include_instructions=false`, shell on |
| Code | `--setting-sources user,project,local --permission-mode manual --permission-prompts none --include-hook-events`, default tools, cwd = project | not offered |

| Question | Finding | Proof |
| --- | --- | --- |
| What limits the tools | `--tools` sets the tool list. `--allowedTools` is only a permission list: with it a read-only Bash call still ran | 4 |
| Ask stays in the project | `--restricted` refuses paths outside the working folder and ignores every settings file, so no hooks fire and an Ask chat never shows up as an agent. Reading `/etc/hosts` came back as `permission_denied` | 4 |
| Ask loads CLAUDE.md | `--restricted` alone skips it. With `--add-dir <project>` and `CLAUDE_CODE_ADDITIONAL_DIRECTORIES_CLAUDE_MD=1` a codeword in the project's CLAUDE.md was followed | 4 |
| AGENTS.md | Claude never loads a project's AGENTS.md. ShibaNotch reads it (first 32 KB) and appends it to the system prompt, unless CLAUDE.md already contains `@AGENTS.md`. Through ChatRunner the model quoted both files | 4 |
| Code asks the notch | The user's PermissionRequest hook (`notch-hook.sh`) runs before `--permission-prompts none` applies, and its answer decides. A `{}` reply or a timeout is a denial in `-p` | 4 with a hook of the same shape; the real banner is unproven |
| Code keeps asking | `--permission-mode manual` overrides `defaultMode: "auto"` from the user's settings. Rules in `permissions.allow` and read-only commands still run without a banner | 4 |
| Waiting is visible | Without `--include-hook-events` the stream is silent while a tool waits. With it: `system hook_started` (`hook_name` `PermissionRequest:<Tool>`), then `hook_response` | 4 |
| Codex approvals | `codex exec` always runs with `approval_policy=never`, so it has no Code mode. `codex app-server` sends approval requests and is the way to add one | 4 |
| Codex Ask reads | The read-only sandbox lets shell commands read anything the user can (`/etc/hosts` included) and blocks every write. It loads the project's AGENTS.md, and the global `~/.codex/AGENTS.md` even with `--ignore-user-config` | 4 |
| Codex side effect | `-s workspace-write` writes a trust entry into `~/.codex/config.toml` even with `--ignore-user-config`; read-only does not | 4 |

Decisions:

- A Code chat's session id is known before launch, so `AppModel` recognises its hook events. A
  `-p` session ends after every message, so for those events it skips the finished-turn banner,
  the worktree cleanup entry and the reply outbox. "Open in…" on its approval opens the chat
  thread, and the thread shows the same approval card as the Inbox.
- Its approvals wait 110 s instead of the configured window (30 s by default), still under the
  hook script's own 120 s.
- Stopping or deleting a Code chat passes its waiting approvals back, so no card stays up.
- The child process loses the variables that tie it to a Claude session that launched
  ShibaNotch (`CLAUDE_CODE_SESSION_ID`, `CLAUDE_CODE_ENTRYPOINT`, the messaging socket and
  others); provider settings such as `CLAUDE_CODE_USE_BEDROCK` stay.
- A chat owns its session id only while its process runs, plus 15 s for the trailing
  `SessionEnd`. Continue in Terminal resumes the same id, and that interactive session gets
  the normal banner, window and "Open in…".
- Code needs the hooks connected (Settings → Agents); the chip is off until they are.
- `-p` skips Claude Code's trust prompt, and the `project` setting source fires a project's
  hooks even in an untrusted folder (level 4 above). So a Code chat starts only in a folder
  that `~/.claude.json` marks `hasTrustDialogAccepted`, or one inside such a folder; otherwise
  it fails before launch and says to run `claude` there once. Ask is not affected: it loads
  no settings.
- The project menu lists the newest transcript `cwd` of each `~/.claude/projects` folder, live
  agent sessions and past picks, grouped under each repository's main checkout (only when the
  main checkout's `gitdir` file links back). Temporary folders, app folders in `~/Library`
  (cloud drives stay), the home folder and folders that are gone are left out. Reading about
  550 folders took 0.6–0.9 s off the main actor, so the tab rescans at most every 5 minutes.

