---
name: repa
description: Republish an artifact under the active Claude login — '/repa', 'republish the artifact under the current user', 'the artifact link says not found', 'I can't open that artifact', 'move the artifact to this account'.
---

# /repa — republish an artifact on the active login

After a swap the old link can't be read or updated from here, so the
fix is a new copy, never a share request.

## Check the active login first

Read it (`cswap list`, the `(active)` row) before anything else, and
again after every swap notice: the session's own context email and the
ledger lag behind it. Report it by name. A swap onto a borrowed login
mid-task means the local copy, unprompted (the `artifact-local.sh`
hook says how).

## Find the page

`artifacts <query>`; an argument to `/repa` is that query. No row
means nothing was ever published: say so plainly and don't invent one.

## Get its source

1. The ledger's file column, if it still exists (scratchpads under
   `/private/tmp` get cleaned).
2. Otherwise rebuild it from the session transcript that published it
   (`~/.claude/projects/<escaped cwd>/*.jsonl`, subagents included;
   `.jsonl.gz` once a month old: `gzip -cd`, images there are blanked):
   the last `Write` to that path plus the `Edit`s after it. Write the
   result into this session's scratchpad.
3. Neither: say the source is gone and what it would take to rebuild.

## Publish and switch over

- Does this login already hold a copy (`artifacts` lists one under
  it)? Then publish to that copy's `url` and bring it up to date: a
  swap back and forth should not leave one more copy per swap.
- Otherwise publish with no `url`, same title, same supporting
  `files`. Uploaded assets and an artifact database don't travel:
  re-upload the assets, and say if db rows were lost.
- Replace the old link wherever it was handed out (PR body, ticket
  comment), and from then on update only the new copy.
- Report the new URL (or `file://` path) with its login.
