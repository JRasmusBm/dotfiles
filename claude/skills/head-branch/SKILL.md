---
name: head-branch
description: "Start and run a head branch: one long-lived branch holding everything in flight, so Rasmus and a designer try it all from one running stack, while each fix ships on its own child ticket and PR off base. Load for '/head-branch', 'head branch', 'ship parts of this on their own', 'small fixes off one branch', 'demo branch with a designer', and before naming any ship branch off a head branch."
---

# Head branch

One long-lived branch holds all work in flight; one stack runs it.
Each fix is its own child ticket and ships on its own PR off base.
Mechanics: wt skill. Ship path: the repo's (overlay CLAUDE.md).

## Why

- Many small fixes in one area, tried together: one stack shows
  them all to him and a designer, instead of a stack per branch
  (RAM) or waiting for each to merge before seeing the next.
- Yet each ships alone: small PRs review fast, roll back alone, and
  one stuck fix never holds the others back.
- One place says what waits on whom: the ledger, read in his
  editor, instead of asking across sessions.
- The head session stays responsive: it answers him and
  coordinates while agents build, check and ship.
- Design questions get settled while trying it, not in review
  after the code is written.

## Start

- Parent ticket + `wt feat` worktree for head. Rebase onto base
  before building.
- Ledger = head's `.jrb/doc.md` (M-w, `wt doc`), never another
  file. Every line at most 72 chars, so it reads in his editor
  without wrapping. Shape:

  ```
  # ABC-100: <area> head, small fixes, each shipped on its own
  Now: waiting on jrb: <what>; building <what>

  ## In flight (git log --oneline origin/<base>..HEAD)

  | #  | Ticket  | What                        | State        |
  |----|---------|-----------------------------|--------------|
  | 1  | ABC-101 | <short human summary>       | needs jrb OK |

  1. <one or two lines: what it does>. <head commit>
     Open: <question for him, if any>

  ## Try it
  #1: <where to click> → <what you should see>

  ## Decisions
  - <decision> | <why>
  ```

- Table "What" is a short human summary, never a PR number. State
  is a few words: building, needs jrb try/OK, shipping, merged,
  canceled. Commits, PRs and open questions go in the notes.
- In flight = `git log origin/<base>..HEAD`.

## Each fix

- Child ticket under the parent, in the right team, before any ship
  branch exists.
- One fix = one commit on head. Builder-written in an isolated
  worktree off base (so it ships alone), with a test that fails
  without it; cherry-pick it onto head, never build on head.
  Follow-ups go to a fresh builder, amended into that commit.
- The head session coordinates: briefs, cherry-picks, ledger, ship
  worktrees. It stays responsive; code and checks run in agents.
- Commit to head only once it builds and the page loads: the stack
  may be live for a demo.

## Ship a fix

- Default: each fix ships alone, as soon as verified. Rasmus
  verifying it on the head stack counts.
- `WT_NO_ATTACH=1 wt fix <child ticket url>`: branch, board row and
  ticket state carry the child. Cherry-pick the commit onto fresh
  base, draft PR, then the repo's rd/ship path.
- Never the parent ticket in a ship branch name: ship hooks move
  the ticket the branch names.
- A ship command run from head's session still fires its hook on head: the
  parent goes to Ready to deploy. Right after, put the parent back
  and move the child; again on merge (Linear may close the parent
  through the PR link).

## Challenge, don't comply

His questions are questions, not orders. Answer with reasoning and
your own position; redirect a builder only on a settled decision.

Push back when a fix can't ship alone:

- Depends on unshipped code: ship that first, or together.
- Alone it half-exposes something: release flag, or another cut.
- Order matters (backend before frontend).
- Too tangled to cherry-pick cleanly.
- Two fixes that keep needing each other are one change.

## Keep head small

- Head holds only work in flight.
- At about 5 unshipped fixes, or any fix older than a day: "ship or
  drop?"
- Merged fixes drop out on the next rebase; their rows stay in the
  table as merged.

## Demo safety

- No rebase, checkout or stack change on head while a designer
  session may run. Rebase between sessions.
- Ship work happens in the fix's own worktree, never head's.
- A release-flagged fix gets its flag on locally on head, so the
  demo shows everything.

## Merged

`wt done` the fix's worktree, mark its row merged, rebase head when
no demo runs.
