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

- Each change is built off base, in its own worktree, then
  cherry-picked onto head as soon as it loads: he reviews only what
  is on head, so nothing is "in review" before it's there. A pick
  blocked by head being behind base: update head (rebase on base),
  unasked, then pick.
- When a change can't ship alone (it needs another unshipped change,
  or half-exposes something), say so. Then ship them together, or
  ship one first.
- Head runs the stack he tries things on, so don't break it: commit
  only code that loads, and rebase only when no one is trying it.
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
  and drafts nothing there, not even into his Slack drafts. A reply
  it is asked to draft goes to you as a tell. Their pings (done,
  stalled, an ask, a red check) come to you as tells too. Handle
  them: brief or answer the
  child's agent, get it ship-ready, keep its row's State true. What
  needs him goes in the doc's "Waiting on you" list, each item
  readable cold (what it is, its PR or ticket link). A turn names only
  what is new for him, never the whole list again.
- When you bring him the ship asks, give the ready list: one line per
  child that is green and on head, `#PR (TICKET), what it does: what
  his try needs`. A child still building is left off until it is
  green and picked again.

## Ledger

Head's `.jrb/doc.md` (M-w) says what is where and what waits on him.
Lines are at most 72 chars, so it reads in his editor.

```
# ABC-100: <area> head, small fixes, each shipped on its own
Now: <count> calls wait on him; building <what>

## Waiting on you
1. <ask, readable cold> <PR or ticket link>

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
  base, PR, ship, then `wt w8 --on merge:#N` (board: SHIPPING).
- A ship branch never names the parent: ship hooks move the ticket
  the branch names.
- After the merge the row's State is the ticket's status, not
  "merged": `nlv` (needs live verification, `wt rp`), `na` (needs
  announcement, `wt ra`), `done` (`wt done`).
