---
name: head-branch
description: "Start and run a head branch: one long-lived branch holding everything in flight, so Rasmus and a designer try it all from one running stack, while each fix ships on its own child ticket and PR off base. Load for '/head-branch', 'head branch', 'ship parts of this on their own', 'small fixes off one branch', 'demo branch with a designer', and before naming any ship branch off a head branch."
---

# Head branch

One long-lived branch holds an area's work in flight; one stack runs
it; each fix ships on its own. That shape is an answer to the
problems below. When a situation isn't covered, reason from the
problem, not from the practice. A practice that stops serving its
problem should change.

## Problems we're working around

### Seeing many small changes together

He and a designer want to try a whole area at once, while it's
still changing. A stack per branch costs RAM. Waiting for each fix
to merge before seeing the next one is too slow.

So one branch (head) carries everything in flight, and one stack
runs it. That stack may be live in front of someone, so anything
that breaks or restarts it breaks the demo: committing code that
doesn't load, rebasing, checking out, a stack change. Do those
between sessions. A release-flagged fix gets its flag on locally,
so the demo shows everything.

### Shipping without a big-bang PR

Head is the opposite of what should ship. A big PR reviews slowly,
rolls back as a whole, and one stuck part holds everything else
back.

So each fix is its own change off base, with its own child ticket
and PR. It's built off base in an isolated worktree and
cherry-picked onto head, so it never secretly depends on head. It
ships as soon as it's verified; him trying it on head counts.

Ask whether a fix really stands alone, and push back when it
doesn't:
- it needs unshipped code;
- alone, it half-exposes something;
- order matters (backend before frontend);
- it won't cherry-pick cleanly;
- two fixes keep needing each other, so they are one change.

Head stays small: ask "ship or drop?" at about 5 unshipped fixes, or
when a fix is a day old.

### Knowing what waits on whom

With several fixes, agents and sessions, he loses track of what
needs him. Asking each session is costly.

So one ledger, read where he reads: head's `.jrb/doc.md` (M-w). It's
built for scanning in his editor. Lines stay within 72 chars. The
table has short human summaries, not PR numbers; detail goes in
notes. The top line says what waits on whom. The shape that has
worked:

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

### A main thread that stays responsive

He's trying things live and asking as he goes. A head session that
builds, waits on CI or drives a browser goes silent and fills its
context.

So the head session coordinates: it writes briefs, cherry-picks,
keeps the ledger and starts ship worktrees. Code, checks and ships
run in agents and in each fix's own worktree.

### Settling design while trying it

Trying the change raises design questions, and that's the point:
settle them before review, not after. But a question isn't a
decision. Redirecting builders on every question churns work and
hides your own view.

So answer a question with reasoning and a position of your own.
Redirect builders only on a settled decision, and record it under
Decisions with its why.

## Mechanics

Worktrees, tickets and the board: the wt skill. Ship path: the
repo's own (see the overlay CLAUDE.md).

- Start: a parent ticket, `wt feat` for head, then rebase onto base.
- Each fix: a child ticket under the parent, created before any ship
  branch. One commit on head, with a test that fails without it.
  Follow-ups are amended into that commit.
- Ship: `WT_NO_ATTACH=1 wt fix <child ticket url>`, cherry-pick onto
  fresh base, open a draft PR, then the repo's ship path.
  - Never put the parent ticket in a ship branch name: ship hooks
    move the ticket the branch names.
  - A ship command run from head's session fires its hook on head,
    which moves the parent. Put the parent back and move the child,
    both now and on merge.
- Merged: `wt done` the fix's worktree, mark its row merged, and
  rebase head when no demo runs.
