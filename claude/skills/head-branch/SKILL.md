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
ships alone off base.

## What head is

Head is a destination, not a manager: the branch Rasmus tests on.
Code alone moves it; no agent routes, lands or restacks for it.

- Its children are ordinary units (`wt fix|feat`, a board row, a
  PR off base). They also land on head. Their pings, asks, stalls
  and blocks reach Rasmus's inbox and board on their own rows, like
  any unit's. Nothing goes through head.
- `head-status sync` runs every minute (launchd). It autolands each
  child whose branch moved: the child's commits replace head's
  commits for its ticket. It also restacks: in-base commits and
  orphans go, a pre-push fix is folded in, head is pushed, and a
  running stack restarts.
- An autoland conflict leaves head alone and wakes nobody. It is
  recorded on the child (`wls land.state:conflict`, NOT ON HEAD),
  and its agent gets the note, with the rerere commands, at the start
  of its next turn. Autoland retries it every minute, after the
  pass's other children land. A restack conflict still pings and
  tells the child.
- Want units on head now: `wls ... | wd head`. A non-child joins the
  default head; each is then on head, or its agent is told now to get
  it there. One line per unit.
- A tell to a head is refused (`not sent`). Nothing wakes a head's
  chat but Rasmus.
- Anything on head that no live child's ticket names disappears at
  the next restack. Dropped commits stay under `refs/restack/<head>/`.

## Opting in (opt-out by default)

- `wt head` in a unit makes it a head; it needs no ticket (`wt add
  <branch>` first). Its row moves to `# HEAD`. `wt head default`
  makes it the repo's default head (a lone head is anyway). `wt head
  off` undoes it, and its children leave too.
- Every new `wt fix|feat|add` unit joins the default head. One that
  can't (it holds head's own commits) still starts, with one line
  saying why.
- In bulk, from `wls` refs: `wls repo:app -head:h | wd parent h`
  opts units in, `wd unparent` opts them out, `wd parent --from
  old new` moves them between heads. Each refusal is one line.
- One unit: `wt parent [--from old] <head>|off` in its worktree, or
  `wt child [off] <slug>` in head's. Refused for a branch holding
  head's own commits: rebase it onto base first.
- `wt fix|feat` run in a head's worktree, or a child's, starts the
  new unit as that head's child, off base.

## What's on head: `head-status`

Read only. Run it in head's worktree or a child's; its header has
the full usage.

- `head-status` prints the overview. The header counts children on
  head and not. Children are grouped by board section (WAITING ON
  YOU, SHIPPING, IN PROGRESS, PROD REVIEW, TO ANNOUNCE, BLOCKED,
  SNOOZED, PAUSED). Then come NOT ON HEAD (each child autoland
  couldn't land, and why), IN BASE, STILL ON HEAD, HOOK FIXES ON
  HEAD and NOT PUSHED.
- `head-status <sel>` prints a card per match. A selector is a
  ticket, a group, `on-head`/`not-on-head`, `all`, `@area` or
  `touches:<file>`. `--refs` gives `wt ls` refs, for `wd`.
- M-w on head shows `head-status --full all`, as sync last wrote it.

## Rules that still hold

- When a change can't ship alone, say so. Then ship them together,
  or ship one first.
- Commit only code that loads: head runs the stack he tries things
  on.
- Children ship only on his explicit word. An OK on a design call is
  not that word.
- A ship branch names its own ticket, never a parent's: ship hooks
  move the ticket the branch names.
