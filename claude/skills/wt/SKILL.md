---
name: wt
description: "How my worktrees, board, notification inbox and Claude logins work: `wt` (add/fix/feat/review/rm/done/cancel/rt/rd/sh/rp/ra/rb/fx/sz/w8/ip/merged/resume/clean/pin), the board order files, `wt-sync` and `wt-tell` tells, `notif`/`notify` and the M-i/M-k/M-u/M-o/M-y keys, `cswap` accounts, and one unit of work (ticket + branch + worktree + session + agent + board row). MUST load before running any `wt`, `notif` or `cswap` command, when starting (a code fix asked for mid-chat too, before the first `wt`), parking, blocking, finishing or splitting work ('this is blocked by X', 'it's done', 'do that in a follow-up', 'split it', 'once this ships', 'stack a PR on this one'), before answering where work is happening or what is on the board, before listing artifacts or when one reads \"not found\" or \"no access\" (a login swap), and before changing those scripts."
---

# wt, notifications, accounts

One piece of work = ticket + branch + worktree + tmux session
(worktree slug) + agent in its `cli` window + board row. `wt` moves
them together; never move one by hand (raw git, the ticket's state
in the UI, renaming sessions). Run every step unasked.

Usage and mechanics: `wt help`, and each script's header
(`bin/wt`, `wt-cold`, `notif`, `run-slot`, `prio`, `wt-ls`, `wt-quiet`). This
skill is only what changes your decisions.

## Board and where work runs

The board is `$LOCAL_CONFIG/worktrees/<repo>`: sections under `# Foo`
headings. `wt` commands move rows and the branch's Linear ticket with
them; never edit rows by hand or use raw `git worktree`. An IN
PROGRESS row nothing moves (no turn running, queued start,
background shell, open w8, timer or pending tell) goes to `#
STALLED` within a minute (`wt ls all --stall`, from wt-sync) and
back once its agent moves again; board only, the ticket stays In
Progress. A repo's one head (`wt
head`) lives in `# HEAD`, its ticket In Progress: it never ships
itself, so no move takes it out (its children move as usual).
Where work *runs*: `wt ls` (`--tsv` for scripts), every unit by
status (working, warm, idle, dormant, stale) with its board
row, head and PR (warm: idle under run-slot's close age, closes at a
time; idle: past it, a keep reason holds it, e.g. a timer), then
unstarted: Linear Backlog/Todo tickets, mine or RAS's, no unit yet
(repo `linear`, shown and counted as its team, EXP or RAS, and
filtered by it: `wls unstarted exp`; board its state; `wls unstarted
| wd start` starts them, other wd subcommands skip them); `wt wc [filter] [--by repo,board,topic,linear]` only counts
them, per status, then per repo, board section and topic; on a
terminal, highlights (`slot`: holds a run-slot, pool or docker-slot
slot; `queued`: waits for one; `waiting`: stopped on an open `wt w8`)
mark rows and wc's entries (`IN PROGRESS 5 [waiting 2]`), under a
legend; `wls ip waiting` lists them. Topics
are `topic`'s (`topic` lists them; `mv`, `link` to a Linear project,
label or parent); `wt settopic T` moves the pane's unit, another's
via `wd wt settopic T -- REF`. How my tickets moved (started,
shipped, cancelled in Linear): `wt moved [DAY|FROM..TO] [--days N|
--weeks N] [topic filter] [--totals]` (`wlm`; default `--days 7`
with topic rows; header in bin/wt-moved). A
filter is a status, repo, session glob or `dim:value` (`board:`,
`topic:`, `repo:`, `head:`, `pr:merged|open|closed|none|625`,
`linear:done` (its ticket's state, a row's `linear:Done`; stale:
`ticket done`); case and `-`/`_`/space alike; a board by prefix or
initials: `board:ship`, `board:nf`, or bare: `wls dormant ship`), the
same for ls, wc and actions: `wt ls dormant board:shipping` lists
what a wc count holds. `-FILTER` excludes what it alone picks:
`wlc prod -stale`, `-dotfiles`, `-t:threads`. Any other `NAME[.field.path]:REGEX` runs
`wt-dim-NAME` (wt's bin or `~/.private/bin`, never PATH; refs in,
`ref<TAB>json|string` out) on what the rest kept: `wls task.title:✅
| wd ship`, `wlc task.status:open`; filter there, not in a wd
subcommand. A new dim is one such file. Piped (or `--refs`), `wt ls` prints one
opaque ref per unit (`--view` keeps the grouped view: an agent's
Bash is a pipe, so pass it); refs piped in narrow it (`wlc nf |
wls`: details of what wc counted); never parse one: `wt ref [--field COL] REF...`
(or refs on stdin) gives its `--tsv` row or one column. `wd`
(worktree do) runs a subcommand on refs, as args or piped; `wd`
lists them. Who gave a ship word and what blocks the unit now:
`wd shibl` (none: every SHIPPING row), not a read of its chat.
When a shipping PR goes live: its row's `live ~21:40[, 25m late]`
(wt-eta, from the repo's past ships); where ships' time goes, step by
step: `wt-eta report`. What
any unit waits on, and on whom: `wd bl` (none: every unit not
working). My ship word to units: `wd ship REF... [-- ARGS]` (a
/shipp tell). A
new subcommand is one file, `bin/wd-<name>` (a private one:
`~/.private/bin/wd-<name>`; never from PATH) with `# wd-help:`
(and `# wd-alias:`) headers, nothing shared to edit.
Nothing comes back by itself after a restart: `wt ls <filter>
--revive [--agents]` (a head brings its children), `--stop`, `--kill`, `--clean`; each needs a filter. `wt quiet
on|off [scope]` (repo, worktree, ticket, `.`; none: the default)
holds every tell, revive and new chat bound there until `off`; a
restart sets the default quiet. `wt quiet send CAT[,CAT] [scope]`
delivers held items by category (`held -c` counts them) and leaves
them quiet. A `held:` reply from wt-tell is
delivered later, not lost. One tmux server, `default`, holds every
session: never `kill-server` it, and a test's tmux gets its own
`TMUX_TMPDIR`.

## Which command

- Start: `wt fix|feat <linear url>` (free text is mine: agents get
  refused), `wt review <pr>` (someone else's work: review only, no
  code changes), `wt add <branch>`.
- A design question for me (flow skill, picking-up node): `lin state
  "Owner review"`.
- `wt` acts on the pane's own worktree; for another session,
  `tmux send-keys -t <slug>:1 'wt …' Enter`.
- Which wait: the flow skill's waiting node. `wt rb
  <worktree|ticket|#pr>` (never free text: nothing lifts it; a PR or
  a worktree's PR lifts it when it merges, closes or another PR
  carries it; `wt rb --done <worktree|ticket>` when the work needs
  the blocker finished, not merged (its rollout, gates, soak, live
  check): only `wt done`/`cancel` or its ticket completed in Linear
  lifts it, a ticket with no worktree too; a blocker canceled,
  through wt or in Linear, lifts every wait on it with a tell saying
  canceled: rethink, it didn't ship), `wt w8 --on ci|cr|merge|deploy:#N` (my PR's event,
  only while shipping: `ci`/`cr` only on an OWNER REVIEW or
  SHIPPING row, refused elsewhere as nothing tells them there;
  wt-pr-watch's tell on CI green or a CodeRabbit review with no new
  threads ends it, else overdue past its ceiling, 3x its p90 at most
  55m; `merge`/`deploy` have no ceiling: `wt merged` ends a merge,
  `wt w8 done` a deploy; a merge wait, the one once the ship word is
  given, parks the row under SHIPPING until the ship queue accepts
  the PR: then wt-pr-watch runs `wt merged`, which moves it to
  DEPLOYING, Needs live verification, waiting on the deploy; once
  live (wt-eta's live step, or `wt w8 done` on that wait) `wt
  deployed` moves it to PROD REVIEW, ready to verify; turned
  down, its tell of the queue's reason ends the wait, the fix yours;
  SHIPPING means not yet accepted), `wt w8 <estimate> "<what>"`
  (55m at most: past the hour-long prompt cache a wake costs ~2x;
  never for a shipping PR; `wt w8 done` when it arrives; other tells
  don't end it), `wt sz <when>` (a date or time; nothing else
  schedules a wake-up; a SHIPPING row stays put and
  reads SHIPPING <date>: it ships then).
- My next step needs real focus (manual setup, a direction check):
  `wt fx "<what I must do>"`. Real work on my answer (a builder
  dispatched, an edit outside .jrb/, a background shell) moves it to
  IN PROGRESS, and back with its note once nothing runs (`wt
  fx-work`): no `wt ip`/`wt fx` of your own for it; a Q&A turn stays.
- Park: `wt rt` team review, `wt rd` owner review (done, on the
  repo's head for me to try, waits on my ship word: it joins head
  first; an agent's is refused until the doc holds Your review and
  Asked (flow skill, The doc); refused when it can't, or its
  autoland conflicts, naming the fix; one opted out, `wt parent off "<why>"`, parks as is),
  `wt sh` shipping (the word given; not "show": it moves the row,
  refused past shipping; look with `wt ls`), `wt rp` prod review, `wt ra` to
  announce, `wt ip` back in progress. A head child reworked in OWNER
  REVIEW (a builder dispatched, edits, new commits) moves itself to
  IN PROGRESS and back once the rework lands on head (`head-status
  rework`): no `wt ip`/`wt rd` of your own for it.
- PR merged: you get told; run what `jrb-hook merged-hint` says.
  A deploy or rollout tell that says it is handled already: one line
  saying so, stop. Where
  the merge is the release (a tooling repo), not SHIPPING: `wt
  rp`, `wt w8` until it should show, check it live, `wt done`
  (in a repo marked `wt.live`, `wt done` and `wt ra` refuse until
  repo-sync has the merge commit in the main checkout).
- Live and working in a shared repo: write the draft (announce node),
  `wt ra` (refused without one) and stop, no post. I announce on
  demand (`wd tm --help`): `wd tm|tmgroup NAME [REF...]` builds a doc
  I edit from the drafts, never waiting on one; `wd tmsend NAME` posts it as me and `wt done`s its units;
  replies are inbox rows, `nls tm:NAME | wd reply` hands them back.
  `wt done` /
  `wt cancel` are reversible (`wt resume`): run them yourself, never
  ask. `wt forget` is the only destroy.
- A Claude isolated worktree (`.claude/worktrees/*`) is not a
  unit: `wt ls`/`wc` never show it. `wt clean` sweeps it once
  chat-less, clean and pushed or squash-merged into base, and
  deletes one whose dir is gone at once (git's entry, registry
  rows, merged branch), one line each (`-n`: list, change
  nothing). Commit and push, or cherry-pick into your branch, what
  you keep; uncommitted or unpushed work stays.
- A worktree whose dev stack runs with `dev up --tunnel` (a shared
  pool lease) is never removed: `wt rm`, `wt .`, `wt done`/retire,
  `wt clean` and `wt ls ... kill|clean` refuse or skip it, saying
  so. A tunnel exists because I share the stack with colleagues: if
  it dies, their session breaks. Freeing it is an outward-facing
  act, never a tidy-up's: only `dev down` in it, on my word.
- `wt id` prints the slug, to point another agent at you.

## Start new work

What to ask: the flow skill's starting-new-work node. Mechanics:
`WT_NO_ATTACH=1 wt fix|feat <url>`, with `WT_PROMPT_EXTRA` for what's
known; the branch starts at current HEAD, so a follow-up that needs
this PR's code runs it from this worktree, then `wt rb <this-slug>`
in the new session. Brief the new agent: `ListAgents`, its
`interactive` row, `SendMessage`, the brief opening with its flow
node. A main checkout's chat that turns into the ticket's code work
moves in instead: `wt fix|feat <url> --here` makes the unit; end the
turn right there, no work from the old pane. The turn's end exits
this chat and resumes it, history whole, in the unit's `cli` window,
then closes the old pane (after a later turn if I interrupt or type
first; refused where the unit already runs a Claude: tell it).
Driving it from main through subagents leaves the unit with no Claude
for wd, tells and parks. A branch switched in an old worktree or `wt
add` with free text leaves the board out of sync.

## Telling another agent

When and what: the flow skill's telling-another-agent node.
`wt-tell` mechanics (keys, revive, busy): the script's header. A
key names one message: a hand relay passes `-` (a fresh key) and
reads the one line wt-tell prints; `not sent` means it wasn't. A
head is never told (`not sent`): code lands on it.

## Inbox

`notify` (via `ping-me`, hooks) appends to a per-pane inbox; my reply
clears a Claude row. Keys: `M-i` next pending, `M-k` focus this
worktree, `M-u` later, `M-o` picker, `M-y`/`M-r` mark done. `wt-cold` pings
me for every stalled item, so an empty inbox means nothing waits on
me: never add a state that lets work go quiet. What is in it, not the
picker: `notif ls` (`nls`) pending rows (`-a`: then recent, the
cleared ones); `notif wc`
(`nlc`) counts per state, source, repo, board (`--by class,day`
too). A row's source is where it came from (slack, agent, wt, github,
env, a watcher): `NOTIFY_SOURCE`, else a `$LOCAL_CONFIG/notif-sources`
rule, else derived; `s:` is source (`nls s:sl`). Same
filter grammar as `wt ls` (`nlc fail`, `nls -a bl`, `age:>1h`,
`b:nf`, `sticky`); piped, as `wlc | wls`: a line per row, its unit's
wt ref then its row id, so `nlc F | nls` = `nls F`, `nlc fail | wls`,
`wls ras | nls`. `nld` (notif do) acts on piped rows: `nls F | nld
clear` clears exactly those, `open` opens them as a toast click,
`task` makes them one started ticket, `tasks` one each, `forward
[TARGET]` tells a unit's agent (wt target grammar) and clears what
it took, `sel VERB` picks some in fzf first. A reply whose
worktree is gone is a `stray` row (no unit): `nls class:stray | nld
tasks|resume` turns them into tickets or tells their old worktree.

Priorities: `$LOCAL_CONFIG/priorities` (`prio`, `prio add`). Their
tickets come from Linear groupings (project, parent, label).

## Claude accounts

`cswap` switches logins (auto near the usage limit). After a swap,
artifacts from the other login read "not found": when the work needs
one, republish it under the active login (`/repa`) and update that
copy from then on; don't report it or ask me to share. A "Stopped
watching Artifact … (not found)" notice needs nothing: end the turn
at once, no tool call, no text. Listing artifacts = Artifact `list`
plus `artifacts` (across logins); name the login on each link you
report unless it's shared.
Borrowed logins (`~/.config/borrowed-logins`) never publish artifacts
or use the Slack connector (it acts as them); hooks refuse. An
artifact: report the local path, SendUserFile it. A Slack post (on my
word, as always): `slack-post`, which posts as me and watches replies.
