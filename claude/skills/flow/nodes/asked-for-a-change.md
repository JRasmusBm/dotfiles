# Asked for a change, or found one

## Should we do it?

- Is there a ticket that covers it, and is it claimed by others?
  - If so: Probably not! Let me know and do not start the work.
  - Otherwise: Yes!

## Where to build it

- Am I not in a worktree? Build it somewhere else.
- Can the change be built in this PR without scope creep? Build it here.
- Will the current release lead to a poor/pointless experience for
  the user without the change? Build it here.
- Otherwise: Build it somewhere else.

## How to start it somewhere else

- If missing: Draft the ticket covering the work (!flow drafting-a-ticket)
- Start an agent on it (!flow starting-new-work)
