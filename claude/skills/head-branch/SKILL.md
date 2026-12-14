---
name: head-branch
description: "Start and run a head branch: one long-lived branch to try everything in flight, each fix shipping on its own child PR off base. Load for '/head-branch', 'head branch', 'ship parts of this on their own', 'small fixes off one branch', 'demo branch with a designer', and before naming any ship branch off a head branch."
---

# Head branch

## The problem

We want two things that usually pull against each other:

- **A feature branch's iteration speed.** Rasmus keeps building and
  trying, without waiting for anything to reach prod. Every change
  lands on one branch as soon as it's done, so he always sees them
  all together.
- **Small pieces shipping continuously.** Each change goes to prod on
  its own as soon as it's ready, not as one big merge at the end.

So: one branch (head) collects everything, and each change also
ships alone off base. When in doubt, ask which of the two a choice
helps or hurts.

## How

- A ticket's work (code, checks, builds, its branch and PR)
  happens in its child, built off base in its own worktree; head
  tells the child, or starts one with `wt` if none is live (`wt
  fix|feat` in a child makes head's child too, off base). Head's
  own job shrinks to routing tells: landing on head and restacks
  are code, and subagents in head are for judgment only, never for
  a child's ticket.
- Head holds no follow-up of its own: each goes, in the same turn,
  to where code tracks it. A child's future step goes to that
  child (`wt rb '#N'` lifts on merge, or `wt w8 --on …`; the plan
  in its `.jrb/doc.md`). An ask for him (a `! tb`, a permission,
  `gh pr ready`) goes on the child's doc `Open:` and Status lines,
  so `head-status on-me` lists it. A config change is made now,
  never "at next restart". Head's doc keeps only asks spanning
  children. Test: could this chat be cleared now with nothing lost?
- A child's change is picked onto head as soon as it loads: he
  reviews only what is on head, so nothing is "in review" before
  it's there. The cherry-pick into head is the child's task: it
  picks its commits onto a local branch off head's current tip,
  resolves any conflict, checks it loads and its tests pass, then
  runs `head-status land <sha>` itself; the head session takes no
  turn for it. Only that code moves head (queued on a per-head lock,
  fast-forward or replay, push, stack restart); no session pushes
  head by hand. A conflict exits 1 with head's new tip and files:
  the child re-picks onto it. A second bounce prints `hotspot`: the
  change likely can't ship alone (next bullet).
- When a change can't ship alone (it needs another unshipped change,
  or half-exposes something), say so. Then ship them together, or
  ship one first.
- Head runs the stack he tries things on, so don't break it: commit
  only code that loads, and never rebase in head's worktree (the
  code restack moves it, below).
- A design call: build it on head so he tries it (flow skill, the
  doc), and route what he OKs to the right child PR.
- Children ship only on his explicit word. That's the point of head:
  testing stays cheap because each child gets ship-ready in parallel
  (green, reviewed by local agents, still a draft) while he tries it
  on head, then he evaluates it and says ship. A paid bot reviewer
  (CodeRabbit) sees it only after the word: the word marks it ready,
  and its threads get resolved or deferred with `defer-threads` then.
  An OK on a design call is not that word.
- Answer his questions with your own view. Change course only on a
  decision.
- His inbox and Slack are not for children. A child posts nothing
  and drafts nothing there, not even into his Slack drafts. Nothing
  a child sends takes a turn here: its pings (an ask, a red check, a
  permission prompt) show under WAITING ON YOU until its session
  moves past them, and its `wt-tell` to you (a reply it drafted,
  "green, try it") is a report `head-status` lists under REPORTS
  until an overview shows it, under WAITING ON YOU when it names
  him. A stall is the row's `[stalled: why]`. Only an ask you must
  answer at once interrupts you (`WT_TELL_TURN=1 wt-tell …`). Handle
  them on your next run: brief or answer the child's agent and get it
  ship-ready.
  A turn names only what is new for him.

## Knowing where things are: `head-status`

Don't keep a ledger: `head-status` derives every child's state in
one call, from the board, git, each child's session and doc, and
one gh call. Run it in head's worktree (or a child's); its header
has the full usage.

- Catch up: `head-status` prints the overview, one line per live
  child under WAITING ON YOU (asks, pings and OWNER REVIEW) and the
  board's sections (SHIPPING, IN PROGRESS, PROD REVIEW, TO ANNOUNCE,
  BLOCKED, SNOOZED, PAUSED), a stalled child marked `[stalled: why]`
  at the top of its group; then ORPHANS, IN BASE, STILL ON HEAD,
  HOTSPOT, and JUDGMENT DUE.
- Find X: `head-status <sel>` prints a card per match, batched.
  Selectors: a ticket (`ABC-12`, or a bare `12`), a group (`stalled`,
  `on-me`, `rd`, `rp`, `ra`, … as `wt` names the sections), `all`,
  `@area` (commit scope), `touches:<file>`. `--full` puts the
  overview above the cards.
- Route feedback: `head-status touches:<file>` or `@area` names the
  child whose commit owns what he commented on; tell that child.
- The ship asks: `head-status on-me` lists them (`ship word?`). Bring him one
  line per child, `#PR (TICKET), what it does: what his try needs`.
- Tokens are the cost: what's mechanical stays in code, and only
  judgment reaches an agent, once a day. The code restack
  (`head-status sync`, every minute) drops head's in-base commits
  within a minute of a merge, replays the rest onto base, resets
  head's worktree, pushes and restarts a running stack; it waits
  while head is dirty or mid-git-operation, not on its session
  (IN BASE, STILL ON HEAD says why). A push a pre-push hook stops
  with a fix commit gets one more push, the fix folded into the
  commit it formats (never an orphan); one still refused shows as
  NOT PUSHED and sync retries it every minute. A restack conflict
  is the owning child's, never head's: the code leaves head alone,
  retries it with rerere, and tells (once) the live child whose
  ticket the commit names to rebase its own branch onto base with
  rerere on and resolve it, never reporting back to head (a
  conflict that doesn't reproduce goes on its doc's `Open:`, for
  him); the next minute's restack replays that recorded resolution
  (IN BASE, STILL ON HEAD names who it waits on). No live child:
  the commit is an orphan, under ORPHANS.
- ORPHANS are head commits with no ship path (no ticket, or one with
  no live child and no open PR; in-base ones the code restack
  drops). HOTSPOT: a child bounced twice landing, overlapping the
  tickets it names. JUDGMENT DUE (orphans or a hotspot, the first
  catch-up of the day) means spawn the subagents its arrow names
  that turn, in parallel, unasked: orphans → the orphan one; a
  hotspot → the restack one (say ship together or one first).
  In-base commits and restack conflicts never start one: the code
  drops the first and the owning child resolves the second.
  Once the orphan one gives a conflicting orphan an owner, that
  child's flow resolves it. Per orphan the orphan one drops
  it (dead), hands it to the live child whose area it is (brief
  that child), or starts a new child for it. It returns
  `<sha> drop|<ticket>` lines; the restack applies them (drop, or
  reword the subject to name the ticket).
- The restack subagent starts only for a hotspot or
  orphan lines the orphan one returned to apply; it needs nothing
  from him:
  1. First `head-status restack`: the code drops in-base commits and
     replays the rest. Only when orphan lines remain does the agent
     work by hand: in its own worktree, on a side branch
     `<head>-restack` off head's restacked tip, apply them, never a
     full rebase of what the code already did. The result must load and
     its tests pass (the files it touched).
  2. Report the sha and the head tip it was built on. `land`
     refuses a restack branch (not a child; it would replay
     merge-base..sha), so the head session moves head: tip unchanged
     → `git reset --hard <sha>`, `git push
     --force-with-lease=<head>:<old tip>`, `dev down; dev up
     --tunnel`; tip moved → the restack agent picks the new commits
     on first.
  A restack drops commits, never a child. A child leaves
  head-status only on `wt done` / `wt cancel`.
- M-w on head shows `head-status --full all` as a launchd job last
  wrote it (every minute), then head's doc. `*` on a ticket in the
  overview jumps to its card.

Head's `.jrb/doc.md` keeps only what head-status can't derive:

```
# ABC-100: <area> head, small fixes, each shipped on its own

## Asks spanning children
1. <ask, readable cold, naming the tickets it spans>

## Decisions
- <decision> | <why>
```

## What children write

head-status reads two things from each child, so brief every child
to keep them:

- Its `.jrb/doc.md` header: line 1 `# <TICKET>: <title>`, then
  `Now: <what it's doing>` while building; once it's on head for
  him to try, `What: <what it does>`, `Try: <where to click → what
  to see>`, `Open: <question for him, if any>`; and
  `Workstream: <workstream id>` where its task belongs, which you
  give the child when you start it (the head's own workstream unless
  the work fits another). No line: sync puts its task in the inbox
  workstream (configured in the overlay); a task he moves rewrites
  the line.
- Every turn ends with one line:
  `Status: <state> · <next> · <waiting on>`, e.g.
  `Status: green, on head · ship word · jrb`.

## Mechanics

- Start: a parent ticket and `wt feat` for head, then `wt head` in
  it, so the children you start there ping you in `head-status`,
  not him. Its row moves to the board's `# HEAD` and stays there
  until `wt head off`: head never parks or ships itself.
- Each change: a child ticket under the parent before its commit
  lands on head, one commit with a test, its subject naming that
  child. The child makes the commit on its local branch off head
  and lands it with `head-status land <sha>`. A head commit
  naming only the parent has no ship path:
  it looks shipped to anyone trying head, and never reaches prod.
- Ship: `WT_NO_ATTACH=1 wt fix <child ticket url>`, cherry-pick onto
  base, PR, ship, then `wt w8 --on merge:#N` (board: SHIPPING).
- A ship branch never names the parent: ship hooks move the ticket
  the branch names.
- After the merge the child moves on the board, not in a doc:
  `wt rp` (PROD REVIEW, needs live verification), `wt ra` (TO
  ANNOUNCE), `wt done`.
