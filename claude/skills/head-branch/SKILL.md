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
  fix|feat` in a child makes head's child too, off base). A live
  unit built off base that belongs here joins with `wt child
  <slug>` in head's worktree (or `wt parent <head>` in its own):
  never a hand edit, never a port of its commits. Head's
  job is routing tells: landing on head and restacks are code, and
  head never runs an agent on a child's ticket or a restack.
- Anything on head not owned by a live child disappears at the next
  restack, so work reaches head only through a child and `head-status
  land`. No hand-made "port" worktrees: a finished child that needs
  a fix gets a temporary agent worktree (harness isolation), not
  `wt`.
- Head holds no follow-up of its own: each goes, in the same turn,
  to where code tracks it. A child's future step goes to that
  child (`wt rb '#N'` lifts on merge, or `wt w8 --on …`; the plan
  in its `.jrb/doc.md`). An ask for him (a `! tb`, a permission,
  `gh pr ready`) goes on the child's doc `Open:` and Status lines,
  so `head-status on-me` lists it. A config change is made now,
  never "at next restart". Head's doc keeps only asks spanning
  children. Test: could this chat be cleared now with nothing lost?
- What a child does lives in the `head-child` skill, which every
  child loads (wt's kickoff and its session start say so). A rule
  for children changes there: commit, merge, pull, and skill-fresh
  hands each child the diff at its next prompt. Never tell a rule
  out to children: one rule told to ~50 chats jams the run-slot
  queue for everyone.
- A child's change is picked onto head as soon as it loads: he
  reviews only what is on head, so nothing is "in review" before
  it's there. The child lands it (`head-status land <sha>`); the
  head session takes no turn for it. Only that code moves head
  (queued on a per-head lock, fast-forward or replay, push, stack
  restart); no session pushes head by hand. A second bounce prints
  `hotspot`: the change likely can't ship alone (next bullet).
  `land` refuses a commit whose subject names no ticket.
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
- Nothing a child sends takes a turn here: its pings show under
  WAITING ON YOU until its session moves past them, and its
  `wt-tell` to you (a reply it drafted, "green, try it") is a report
  `head-status` lists under REPORTS until an overview shows it,
  under WAITING ON YOU when it names him. A stall is the row's
  `[stalled: why]`. Only an ask you must answer at once interrupts
  you (`WT_TELL_TURN=1 wt-tell …`). Handle them on your next run:
  brief or answer the child's agent and get it ship-ready.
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
  at the top of its group; then IN BASE, STILL ON HEAD, HOTSPOT.
- Find X: `head-status <sel>` prints a card per match, batched.
  Selectors: a ticket (`ABC-12`, or a bare `12`), a group (`stalled`,
  `on-me`, `rd`, `rp`, `ra`, … as `wt` names the sections), `all`,
  `@area` (commit scope), `touches:<file>`. `--full` puts the
  overview above the cards.
- Route feedback: `head-status touches:<file>` or `@area` names the
  child whose commit owns what he commented on; tell that child.
- The ship asks: `head-status on-me` lists them (`ship word?`). Bring him one
  line per child, `#PR (TICKET), what it does: what his try needs`.
- Restacks are code, never head's: `head-status sync` (every
  minute) drops head's in-base commits and its orphans (a commit
  naming no ticket, or a ticket with no live child), replays the
  rest, resets head's worktree, pushes and restarts a running stack.
  Each drop stays reachable under `refs/restack/<head>/` (with the
  pre-restack tip) and the log names it. A restack conflict is the
  owning child's: the code leaves head alone and tells that child,
  which resolves it in its own branch. Head takes no turn for any
  of it.
- HOTSPOT: a child bounced twice landing, overlapping the tickets
  it names; that child says ship together or one first.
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

## Children

head-status reads each child's doc header and its turn-ending
`Status:` line, as the `head-child` skill tells it to keep them.
When you start a child, give it its `Workstream:` id (the head's
own unless the work fits another; no line: sync puts its task in
the inbox workstream, configured in the overlay).

## Mechanics

- Start: a parent ticket and `wt feat` for head, then `wt head` in
  it, so the children you start there ping you in `head-status`,
  not him. Its row moves to the board's `# HEAD` and stays there
  until `wt head off`: head never parks or ships itself.
- Each change: a child ticket under the parent before its commit
  lands on head, then `WT_NO_ATTACH=1 wt fix|feat <child ticket
  url>` in head's worktree: the child starts off base, its kickoff
  names `head-child`, and it builds, lands and ships from there. A
  head commit naming only the parent has no ship path: the next
  restack drops it. A ship
  branch never names the parent: ship hooks move the ticket the
  branch names.
