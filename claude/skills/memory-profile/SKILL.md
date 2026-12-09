---
name: memory-profile
description: Profile this Mac's memory use over time or after a crash — 'profile memory', 'what used my RAM', 'my computer crashed / ran out of memory', 'who is eating memory', 'is an agent leaking'.
---

# Memory profile

36 GB machine shared by many tmux worktree sessions, nvims, Claude
sessions and dev stacks.

## Data

- **memlog** — `$LOCAL_CONFIG/memlog/<YYYY-MM-DD>.log`, one snapshot
  a minute, 7 days kept. Snapshot = `=== <date> <time> pressure=<n>`,
  vm_stat pages (16 KB), then the top 60 processes as
  `<MB> <pid> <etime> <tmux session or -> <command>`. MB is phys
  footprint (incl. compressed; ps RSS hides idle hogs). `### …`
  lines mark reclaim actions. Gaps = machine asleep.
- Written by launchd `com.jrasmusbm.memlog` (its plist lists the
  minute job). Errors: `memlog/errors.log`. Health:
  `launchctl print gui/$(id -u)/com.jrasmusbm.memlog`.
- **Jetsam reports** — `/Library/Logs/DiagnosticReports/
  JetsamEvent-*.ips`: written when macOS kills processes for memory.
  Line 1 is a header, the rest JSON: `processes[]` with `name`, `pid`,
  `rpages` (× `pageSize`), `age` (mach ticks, 24 MHz), `cpuTime`,
  `reason`. Names only — no command lines; cross-reference pids
  with memlog. `ResetCounter-*.diag` + `last reboot` date a crash; no
  Jetsam or panic report means a hang (`btn_rst` = power button).

Tools and guards (their headers say how): `mem-top`, `lsp-reclaim`,
`mds-reclaim`, `docker-guard`, nvim `lsp/idle.lua` and
`idle_quit.lua`.

## Known consumers

- Claude Code's `typescript-lsp@claude-plugins-official` plugin: a
  full tsserver (up to ~4 GB) per Claude session. Off for jrb via
  each checkout's git-ignored `.claude/settings.local.json` (a work
  repo's `.jrb/wt-hook add`); check with `claude plugin list`. Killing
  its tsserver leaves the server answering null forever — don't reap
  it.
- Docker's SBOM indexer: `"UseBackgroundIndexing": false` is not the
  switch; `docker-guard` kills it.
- Spotlight `mds` leaks even with `~/projects` excluded;
  `mds-reclaim` kills it.
- Forgotten dev stacks detached from tmux (session `-`). One-shot
  `tsc` runs reach ~4.3 GB for under a minute (normal).
- Biggest by GB-minutes otherwise: Brave, then Claude sessions
  (~300–900 MB each, growing with age), then agents' devtools Chromes.

macOS has no usable per-process/tree memory cap (no cgroups,
`ulimit -v` rejected, launchd ResidentSetSize ignored) — don't retry
those.

## Method

1. `mem-top day` for the shape; find the peaks and pressure events.
2. `mem-top HH:MM` at each peak; group by kind (tsserver.js,
   vscode-eslint, claude, dev stack node, tsc/mocha, Brave/Chrome,
   mds) and by session.
3. For a crash, read the Jetsam report nearest the reboot and match
   its large pids against the memlog snapshot just before.
4. Long-lived big node procs with little CPU = idle servers;
   short-lived = builds/tests. Classify by command, not by name
   (a worktree slug can contain "mcp").
