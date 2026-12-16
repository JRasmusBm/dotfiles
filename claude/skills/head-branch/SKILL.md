---
name: head-branch
description: "What head is: the one local branch (`jrb/head`) where Rasmus tries everything in flight before it ships. Children autoland on it every minute, and each still ships alone off base. Load for '/head-branch', 'is this on head', 'put it on head', 'take it off head', an autoland conflict, a change missing from head, or before targeting any head branch (others are legacy)."
---

# Head branch

The current head branch is in the `jrb/head` session. If you find yourself
targeting a different head that's legacy and you should re-target.

## The problem

We want two things that usually pull against each other:

- **A feature branch's iteration speed.** Rasmus keeps building and
  trying, without waiting for anything to reach prod. Every change
  lands on one branch as soon as it's done, so he always sees them
  all together.
- **Small pieces shipping continuously.** Each change goes to prod on
  its own as soon as it's ready, not as one big merge at the end.

So: one branch (head) collects everything, and each change also
ships alone off base.

## What head is

- Head is where Rasmus tests things locally before shipping. 
- `head-status sync` runs every minute (launchd). It:
  - Autolands each child whose branch moved: its new commits are picked onto
  head; a rewritten branch's commits replace head's for its ticket.
  - restacks: in-base commits and orphans go, a pre-push fix is folded in,
  head is pushed.
- A move leaves head's running stack up (the watchers reload it) unless it
  changes dependencies, env or tool config, or a process died: then it
  restarts. The overview and the sync log say which.
- An autoland conflict leaves head alone and wakes nobody. It is
  recorded on the child (`wls land.state:conflict`, its card),
  and its agent gets the note, with the commands to resolve it, at the start
  of its next turn. Autoland retries it every minute.
- Anything on head that no live child's ticket names disappears at
  the next restack. Dropped commits stay under `refs/restack/<head>/`.

## Opting in (opt-out by default)

- Every new `wt fix|feat|add` unit joins head.
- In bulk, from `wls` refs: `wls repo:app -head:head | wd [un]parent`
- From the child: `wt parent [off]` in its worktree
- From head: `wt child [off] <slug>`
