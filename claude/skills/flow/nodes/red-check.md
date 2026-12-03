# CI red, a gate refused, or a review came in

- Is it my change, or the base, a flake, something others hit too?
  Is someone already fixing it (an open PR, another agent)? Then
  wait on theirs (waiting node), don't fix it twice.
- What does it tell me about the change? Does it lower my
  confidence (is-it-good node), or only block the merge? A review
  comment: is it real, and would a user notice the difference?
- Is the bot's finding a Major, a real defect? Then it's fixed in
  this PR, never deferred, however big the fix.
- A Minor: whose call is it? Mine, never Rasmus's. Fix it, or, if
  I'm confident it's minor, is a follow-up ticket enough: reply on
  the thread that it's deferred and why, then resolve it. Do I
  wait for him to defer or resolve? No.
- Who writes the fix: does it need what I hold in context, or a
  fresh agent briefed with the finding (the repo's rule on who
  writes code)?
- How many rounds is this? The same kind of failure again: what's
  different this time? Is the design the problem?
- Once it's green: does the plan from before still hold (the ship
  date, the scope), or was it only carried over?
