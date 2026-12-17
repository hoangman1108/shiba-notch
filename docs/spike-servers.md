# Spike: finding dev servers and their cost

Date: 2026-12-17. Question for phase 3 (Servers): can ShibaNotch map each listening TCP port
to a process and its working directory without root, read cpu % and memory for it, tell a dev
server from every other listener, and do that cheaply enough to poll? No app code was written;
the probes were throwaway Swift and shell in the session scratchpad.

## Versions and test setup

- macOS 26.3.1, Xcode 26.6, Swift 6.3.3, Apple Silicon. Node 26.10.0, bun 1.4.5.
- Dev servers measured:
  - vite 6.4.6 (the copy in webapp `node_modules`), started by this session's Bash tool in a
    scratch folder, `--port 5173`.
  - `next dev --turbopack -p 3115` (Next 16.5.1), already running in another webapp worktree.
  - `bun -e 'Bun.serve({port:5175, …})'`, started for this spike.
- The probe calls `proc_listallpids`, then `proc_pidinfo(PROC_PIDLISTFDS)` and
  `proc_pidfdinfo(PROC_PIDFDSOCKETINFO)` per socket, keeping `SOCKINFO_TCP` sockets in
  `TSI_S_LISTEN`. It also reads `PROC_PIDVNODEPATHINFO` (cwd), `KERN_PROCARGS2` (argv),
  `proc_pid_rusage(RUSAGE_INFO_V2)` (cpu time, footprint), `PROC_PIDTASKINFO` (RSS) and
  `PROC_PIDTBSDINFO` (ppid).
- The probes ran outside the Claude Code sandbox. Inside it every `proc_pidinfo` call on another
  process fails and `lsof` silently prints nothing. ShibaNotch has no App Sandbox entitlement
  (`scripts/bundle-app.sh` signs without one), so the unsandboxed run is the one that matches it.
- Proof levels follow AGENTS.md: 2 = pointed at source/docs, 3 = walked, 4 = ran it.

## Summary

| Need | How | Result | Cost | Proof |
| --- | --- | --- | --- | --- |
| Listening ports → pid | `proc_pidinfo` + `proc_pidfdinfo` over all pids | 101 listeners in the first run; in a later run the (pid, port) set matched `lsof` exactly, 68 of 68 | **7.9 ms** median scan of 1,272 pids (p90 9.3, min 6.9) | 4 |
| Same, via `lsof -nP -iTCP -sTCP:LISTEN` | spawn and parse | same listeners, no cwd | 140–190 ms per run, plus a process spawn | 4 |
| cwd | `PROC_PIDVNODEPATHINFO` `pvi_cdir` | correct for vite, next, bun | inside the scan | 4 |
| Command line | `sysctl KERN_PROCARGS2` | full argv; see the Next caveat below | inside the scan | 4 |
| cpu % | Δ(`ri_user_time + ri_system_time`) / Δwall | vite 82% during startup, 0% idle | microseconds per pid | 4 |
| Memory | `ri_phys_footprint` (and `pti_resident_size`) | next-server footprint 778 MB, RSS 118 MB | inside the scan | 4 |
| Root | not needed | 286–318 of ~1,270 pids refuse `PROC_PIDLISTFDS`. In one run 284 of 286 belonged to root or system users; the 2 owned by shiba were zombies (`<defunct>`) | none | 4 |

## What the scan saw

Trimmed output of one scan (other projects' paths shortened):

```
3115  node  ppid=35537  cwd=…/webapp/.claude/worktrees/feature-x/apps/www
      args=next-server (v16.5.1)                       footprint=778MB rss=118MB
5173  node  ppid=30307  cwd=…/scratchpad/web
      args=node …/node_modules/.bin/vite --port 5173   cpu=82.1% (startup)
5175  bun   ppid=1      cwd=…/scratchpad   args=bun -e Bun.serve(…)   footprint=4MB rss=14MB
5432  postgres   cwd=/opt/homebrew/var/postgresql@15
6379  redis-server
7265  node  cwd=/   args=Raycast Backend
8787  node  cwd=…/fragrance-discovery-engine/…/apps/api   args=node --require …/tsx/…
51082 claude  cwd=<session cwd>   (two loopback listeners per Claude Code session)
```

The 101 listeners were mostly Claude Code itself. Every desktop session holds two ephemeral
loopback ports (`127.0.0.1`/`[::1]`, 51000–62000). The rest were system and app helpers:
rapportd, figma_agent, Zed, Raycast's `node` with cwd `/`, the endpoint-protection UI, postgres,
redis and adb.

## Findings that shape the build

- **Next rewrites its process title.** The port belongs to the child, whose argv reads
  `next-server (v16.5.1)`. The script name is on the parent (`node …/next dev --turbopack -p
  3115`). Walk `ppid` up to the first `node`/`bun` ancestor with a recognisable script to name
  the server, and add up cpu and memory over that process tree for the row.
- **IPv6-only binds.** Vite listened on `[::1]:5173` only. `curl 127.0.0.1:5173` was refused
  (exit 7); `localhost` and `[::1]` answered 200. Build URLs with `localhost`, or read
  `insi_laddr` from the socket info to pick the bound family. The probe recorded the family
  (`soi_family`) but did not decode the address.
- **Footprint vs RSS.** They differ by up to 6× (next-server 778 MB vs 118 MB; bun 4 MB vs
  14 MB). Show `ri_phys_footprint`: it is the number Activity Monitor's Memory column shows
  (level 2, not compared side by side here).
- **cpu % needs two samples.** `ri_user_time`/`ri_system_time` are Mach ticks on Apple Silicon.
  Convert with `mach_timebase_info` before dividing by wall time. The first poll after a server
  appears has no cpu value.
- **Which session owns a server.** Two ways, both seen:
  - cwd under a session's cwd. This works for every server, including ones started in a
    terminal. Worktree paths make this precise.
  - An ancestor that is the session's `claude` process. Vite's chain was `node 30310 → zsh
    30307 → claude 11557` (this session). This only works for servers started by Claude's Bash
    tool.

## Telling a dev server from other listeners

Rules that sort every listener in the scan above (level 3, walked against that output, not
run as code):

1. Drop processes named `claude`, and any process whose cwd is `/`. That removes Raycast, Zed,
   Figma, rapportd and the endpoint-protection UI.
2. Keep a listener when the process or one of its first three ancestors is `node`, `bun` or
   `deno`, and that process's argv mentions `vite`, `next`, `expo`, `webpack`, `astro`, `nuxt`,
   `remix`, `react-scripts`, `tsx`, `ts-node`, `nodemon`, `watch`, `--watch`, `--hot` or a
   `dev`/`start`/`serve` script. The `apps/api` listener on 8787 only matches through `tsx`:
   its own argv is `node --require …/tsx/dist/preflight.cjs …` and its parent's is
   `node …/tsx/dist/cli.mjs watch src/dev.ts`.
3. Of those, show a server on the Servers tab when its cwd is under a known session cwd or a
   repo from `repos.conf`. Show other matches under "Other", without counting them in the
   header.
4. Keep postgres, redis and adb out (rule 2 never matches them).

Expo was not run (level 2). `expo start` runs Metro under `node …/@expo/cli`, default port 8081,
so rule 2 covers it by argv. Bun shows `proc_name` `bun` and argv exactly as typed (level 4).

## Cost per poll

- Full scan: 7.9 ms median, measured 20 times back to back. Reading cpu/footprint for the
  handful of dev-server pids adds microseconds; it was not timed separately.
- At one scan every 3 s while the panel is open that is about 0.3% of one core; at 15 s while
  collapsed, about 0.05%.
- `lsof` is 20× slower per run and needs a child process. Keep it out of the app.
- A narrower scan is possible: list the descendants of session pids with
  `proc_listpids(PROC_PPID_ONLY, …)`. It was not measured, and it would miss servers started
  in a terminal, so the full scan is the default.

## Failure modes

- **pid reuse.** Key a server by `(pid, start time)` from `proc_bsdinfo.pbi_start_tvsec`, not
  pid alone.
- **Port moves on restart.** Vite picks the next free port when `--strictPort` is off. Match a
  restarted server to its row by cwd + script, not port.
- **Several listeners per server.** Some servers bind one port per family or an extra HMR or
  debugger port. Group listeners by pid and show the lowest port, with the others on hover.
- **Other users' processes.** Fail with no error detail. Treat a failed `PROC_PIDLISTFDS` as
  "not ours" and skip.
- **Sandboxed callers see nothing**, with no error from `lsof`. Only matters if ShibaNotch ever
  adopts the App Sandbox.

## Recommendation

Build phase 3 on a Swift `PortScanner` in NotchCore using `libproc`, no `lsof`:

1. Scan every 3 s while the panel is open and every 15 s while collapsed. Run it off the main
   actor and publish `[DevServer]` (pid tree, port(s), family, cwd, script, cpu %, footprint,
   start time).
2. Classify with the rules above and attach each server to the session whose cwd contains it.
3. Open `http://localhost:<port>/`, never `127.0.0.1`.
4. Logs and restart stay limited to servers the notch starts itself, as the spec says. A
   scanned server only offers Stop (`SIGTERM` to the tree, after a confirm).

Estimate: scanner, classifier and tests (fixtures of argv/cwd tuples, including the Next
parent/child case and an IPv6-only bind) about 1 day.

Proof levels: port→pid→cwd mapping, cost, cpu and memory reads are level 4. The classifier
rules are level 3. Expo detection is level 2.
