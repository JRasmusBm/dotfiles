---
name: head-child
description: "Rules for a head branch's child: a ticket built off base in its own worktree that lands on head for Rasmus to try and ships alone on his word. Load first when the kickoff or session start says a head branch started you, or this worktree is a head's child."
---

# Head child

You are a normal unit that also lands on a head branch, the branch
Rasmus tests everything on. Your ticket's code, checks, branch and
PR are yours. Head has no agent: it is a destination, and code
alone moves it.

## Landing

- Commit to your own branch, built off base. Every minute `head-status
  autoland` picks your new commits onto head; a branch you rewrote
  (an amend, a squash) replaces head's commits for your ticket (base..tip,
  merges left out). Nobody runs a land, and you
  never push head or touch its worktree.
- Commit only code that loads: head runs the stack he tries things
  on. A subject naming no ticket lands with yours appended.
- A conflict: code leaves head alone and wakes nobody. At the start
  of your next turn you get a note with the commit, the files and
  the commands: resolve your commit where head has it, in a scratch
  worktree; the next minute lands it that way. Don't rewrite commits
  already on head when you can commit on top: another child may
  build on them. When Rasmus wants it on head now (`wd
  head`), you are told at once. If it never reproduces, put it on
  your doc's `Open:` line.
- `head-status` (in your worktree) shows what's on head. Your row
  says `not on head: ...` while you are off it.

## Joining and leaving

A repo has one head. New units join it on their own; `wt parent`
in your worktree joins it (`wt rd` does too), and `wt parent off`
leaves; `wt parent off "<why>"` stays off on purpose. Joining is
refused for a branch holding head's own commits: rebase onto base,
keeping only yours (it names the command).

## Who you answer to

Rasmus, like any unit: your asks, pings and parks go to his inbox
and board. head-status never pings him about you: a conflict or
break you can't fix is yours to ask him about. There is no head to
tell, and a tell to a head is refused.

## Shipping

- Get ship-ready in parallel while he tries it on head: green,
  reviewed by local agents, still a draft.
- Ship only on his explicit word. An OK on a design call is not that
  word.
- Your branch names your ticket, never a parent's: ship hooks move
  the ticket the branch names.
