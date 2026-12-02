# Telling another agent

A handoff, a finding, a correction, a brief for a session that
already runs.

- Is anyone already on it? `ListAgents` and the worktree's tmux
  panes say who runs where; a start command may have launched one.
  Two agents on one change is the thing to catch (a coordinator's
  own fix lane beside a lane's: 3 duplicate CI fixes in 2 days).
- Coordinating many lanes? Brief them and trust flow: a nudge
  their own nodes (CI red, review in, merged, live) already cover,
  a sweep, or my own screenshot/prod check re-reads my long context
  for nothing (~390M tokens, ~30 tickets). Act only on what no lane
  owns: a shared break gets one owner, told to the others. No
  polling. ~5 lanes at once, so later ones start from merged code.
- Is its session live? A live one gets the message now, queued if
  it's busy. A closed chat needs reviving first (`wt-tell`). A busy
  answer is not a no: is there a way that queues instead of a retry?
- Is what I pass on settled, and by whom? Rasmus asking or
  thinking aloud is not a decision to relay.
- Does the first line say what this is, for the human who sees only
  that line? Does it then open with `flow-lead <node>` (the flow
  skill as the reference for every decision, from the node the
  receiver is at), with my plan framed as input to
  that node? A plan alone gets followed literally, flow unread.
- What does it need that it can't see: what I changed (commit),
  what I checked and what I didn't, the sources (paths, links), who
  owns the work from now?
- Am I relaying through Rasmus something the agent could get
  straight from me?
- Is my part over once it's sent? Say so in the message, then stop.
