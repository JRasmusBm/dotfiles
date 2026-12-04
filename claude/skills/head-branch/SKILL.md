---
name: head-branch
description: "Start and run a head branch: one long-lived branch holding everything in flight, so Rasmus and a designer try it all from one running stack, while each fix ships on its own child ticket and PR off base. Load for '/head-branch', 'head branch', 'ship parts of this on their own', 'small fixes off one branch', 'demo branch with a designer', and before naming any ship branch off a head branch."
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

- Each change is built off base, in its own worktree, then
  cherry-picked onto head. Built that way, it can ship alone.
- When a change can't ship alone (it needs another unshipped change,
  or half-exposes something), say so. Then ship them together, or
  ship one first.
- Head runs the stack he tries things on, so don't break it: commit
  only code that loads, and rebase only when no one is trying it.
- A design call: build it on head so he tries it (flow skill, the
  doc), and route what he OKs to the right child PR.
- His OK on head, or on the rule a child carries, is the go for
  every child PR carrying it. A ship-ready child whose diff matches
  the head commit he tried ships that turn: `gh pr ready`, then the
  repo's ship path. Don't ask him "Ship #N?".
- Answer his questions with your own view. Change course only on a
  decision.
- His inbox is not for children. Their pings (done, stalled, an ask,
  a red check) come to you as tells. Handle them: brief or answer the
  child's agent, ship it, keep its row's State true. Bring him only
  what needs him, on the Now line, and end the turn asking only for
  a call he hasn't made.
- The Now line never asks him to ship or to resolve threads: resolve
  answered threads and defer the rest (`defer-threads`) yourself. A
  merge only he can run goes as one batch of `! ` lines.

## Ledger

Head's `.jrb/doc.md` (M-w) says what is where and what waits on him.
Lines are at most 72 chars, so it reads in his editor. State
`needs jrb OK` only for a call he hasn't made: a row his OK already
covers reads its ship state instead.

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

## Mechanics

The wt skill covers the details. Ship through the repo's own path.

- Start: a parent ticket and `wt feat` for head, then `wt head` in
  it, so the children you start there ping you, not him.
- Each change: a child ticket under the parent before its commit
  lands on head, one commit with a test, its subject naming that
  child. A head commit naming only the parent has no ship path:
  it looks shipped to anyone trying head, and never reaches prod.
- Each ledger update: every `git cherry origin/<base> HEAD` commit
  maps to a row whose ship branch carries it; one that maps nowhere
  gets a ticket that turn.
- Ship: `WT_NO_ATTACH=1 wt fix <child ticket url>`, cherry-pick onto
  base, PR, ship.
- A ship branch never names the parent: ship hooks move the ticket
  the branch names.
- After the merge the row's State is the ticket's status, not
  "merged": `nlv` (needs live verification, `wt rp`), `na` (needs
  announcement, `wt ra`), `done` (`wt done`).
