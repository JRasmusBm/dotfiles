---
name: head-child
description: "Rules for a head branch's child: a ticket built off base in its own worktree that lands on head for Rasmus to try and ships alone on his word. Load first when the kickoff or session start says a head branch started you, or this worktree is a head's child."
---

# Head child

A head branch collects everything in flight so Rasmus tries it all
together; each change ships alone off base, from its child. You are
a child: the ticket's code, checks, branch and PR are yours. Head
only routes. These rules are the head's for every child; it changes
them here, never by telling them out, so run this skill again
whenever a prompt says your copy is stale.

## Joining a head

Already a unit, not started by head's `wt fix|feat`, but your
change belongs on a head? Join it yourself: `wt parent <head>` in
your worktree (`wt parent off` leaves). It refuses a branch holding
head's own commits: rebase onto base keeping only yours (it names
the command), then join. Never ask Rasmus or head to edit files,
and never ask head to port your commits: once joined, you land.

## Who you answer to

- Your head's agent, not Rasmus. His inbox and Slack are not for
  you: post nothing, draft nothing there, not even into his Slack
  drafts. Ask head what you would ask him (`wt-tell`, any key, `-`
  too): a report it reads on its next run, never a turn there, and
  never how code reaches head (that is `land` and the restack). Your
  pings (an ask, a red check, a permission
  prompt) show in its `head-status` under WAITING ON YOU until your
  session moves past them. Only an ask head must answer at once
  interrupts it: `WT_TELL_TURN=1 wt-tell …`.
- A design call or a question from him gets your own view; change
  course only on a decision.

## Building and landing on head

- One commit with a test, its subject naming your ticket (never
  the parent's: `land` refuses a commit naming none, and the
  restack drops one no live child owns).
- Commit only code that loads: head runs the stack he tries
  things on.
- Land as soon as it loads, since he reviews only what is on head:
  pick your commits onto a local branch off head's current tip,
  resolve any conflict, check it loads and its tests pass, then run
  `head-status land <sha>`. Only that moves head; never push head,
  never rebase in head's worktree. A conflict exits 1 with head's
  new tip and files: re-pick onto it. A second bounce prints
  `hotspot`: your change likely can't ship alone; say so to head
  (ship together, or one first).
- A restack conflict on your commit is yours, never head's: the
  restack leaves head alone and tells you (a `wt-tell` naming the
  commit). Rebase your own branch onto base with rerere on
  (`git -c rerere.enabled=true rebase <base>`), resolve, test:
  rerere records it and the next minute's restack replays it onto
  head. Don't report back to head. One that doesn't reproduce goes
  on your doc's `Open:`.

## What head-status reads from you

- Your `.jrb/doc.md` header: line 1 `# <TICKET>: <title>`, then
  `Now: <what it's doing>` while building; once it's on head for
  him to try, `What: <what it does>`, `Try: <where to click → what
  to see>`, `Open: <question for him, if any>`; and `Workstream:
  <id>` as head gave it (a task he moves rewrites the line).
- An ask for him (a `! tb`, a permission, `gh pr ready`) goes on
  `Open:` and your Status line, so `head-status on-me` lists it.
- Every turn ends with one line:
  `Status: <state> · <next> · <waiting on>`, e.g.
  `Status: green, on head · ship word · jrb`.

## Shipping

- Get ship-ready in parallel while he tries it on head: green,
  reviewed by local agents, still a draft.
- Ship only on his explicit word, relayed by head. An OK on a
  design call is not that word. The word marks the PR ready; a paid
  bot reviewer sees it only then, and its threads get resolved or
  deferred with `defer-threads`.
- Your branch names your ticket, never the parent: ship hooks move
  the ticket the branch names.
- After the PR: `wt w8 --on merge:#N`. After the merge, move on the
  board, not in a doc: `wt rp` (needs live verification), `wt ra`
  (to announce), `wt done`.
