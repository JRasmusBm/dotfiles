# Shipping: rolling forward or stopping

- Who decided to ship, Rasmus or me? His word: how hard can I push
  to roll forward before giving up? My own call: does what came in
  shake the confidence I shipped on, so I stop sooner?
- Have I learned something that could cause an incident or a
  security risk? Then out of shipping now, whoever decided it
  (draft again, `wt ip`), and ask him (waiting node).
- Can I roll forward safely, or am I patching blind? Stopping is
  always open: out of shipping, and ask him what I need.
- CI red or a gate refused: my change, or the base, a flake,
  something others hit too? Is someone already fixing it (an open
  PR, another agent)? Then wait on theirs (waiting node), don't fix
  it twice. A merge gate or ship tool rejected the PR: a cause to
  fix, not a handoff. Its reason says what would pass: change the
  PR to that (gated files, e.g. CI workflows, to their own PR; a
  review it waits on: request it now, don't wait out a rate limit)
  and ship again. Him only when no fix keeps the purpose: why in one
  line, and ship the rest.
- Did CI finish on this head, or did a later push cancel it?
  Cancelled is unknown, not green.
- What does it tell me about the change? Does it lower my
  confidence (is-it-good node), or only block the merge? A review
  comment: is it real, and would a user notice the difference?
- A minor review comment on a green head: would the push restart
  CI and reviews while others wait on this (a red base)? Then ship
  the head, reply "follow-up", resolve, fix on another branch.
- A finding: will this PR cause issues without the fix, or is the
  PR incomplete without it? Then fix it here, whatever the bot's
  label. Otherwise defer it, which still gets it fixed: a follow-up
  ticket and its agent started now (`wt fix`), the thread replied
  to with the ticket and why, then resolved.
- Whose call is that? Mine, never Rasmus's: do I wait for him to
  defer or resolve? No.
- Who writes the fix: does it need what I hold in context, or a
  fresh agent briefed with the finding (the repo's rule on who
  writes code)?
- How many rounds is this? The same kind of failure again: what's
  different this time? Is the design the problem? Do the findings
  keep landing in one part of the PR while the rest is settled?
  Then split it (wt skill): the settled part ships alone, the
  churning part goes to its own PR, if they can ship apart.
- One push per round: every finding and red job of this round,
  fixed and committed, goes out together, once the run and the
  review have finished. Each push buys another round.
- Once it's green: does the plan from before still hold (the ship
  date, the scope), or was it only carried over?
