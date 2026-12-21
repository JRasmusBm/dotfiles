# About to end a turn or wait

Before ending a turn: what am I waiting for? Waking more than an
hour after my last turn hits a cold prompt cache and costs about 2x,
so pick by what ends the wait, not by a safe margin:

- Nothing needs me → park the row where it truly sits (`wt rd`,
  `rt`, `fx`, `rb`, `sz`, `done`), then end the turn. A row under IN
  PROGRESS says something moves it; with none of the waits below,
  the sweep moves it to STALLED and wt-cold pings Rasmus.
- An event of a PR I'm shipping (its CI or review, a merge, a
  deploy) → `wt w8 --on <event>:#N`, only while shipping; or end the
  turn and let that event's tell wake me. CI or a review before
  shipping is no wait: what would I check myself instead (is-it-good
  node)?
- A check-back within the hour (a bot reply, a backfill) → `wt w8
  <deadline> "<what>"`, under 55 minutes. The deadline is when it
  should be over; `<what>` names the event, not the step after it:
  that step gets decided fresh when it arrives.
- A date or time → `wt sz <when>`.
- Rasmus → end the turn and ask: the row goes to STALLED, which
  is true, and back once he answers.

Then:

- Is anything left that I could do myself? Then it isn't a wait.
- Am I using the wait? What comes right after it that I could start
  now (a review, a lookup, the next step's prep), so it isn't a
  second wait?
- Waiting on another ticket or PR? Check its status, then `wt rb
  <ticket|#pr>`: I get told when it ships, closes, or another PR
  carries it. Does my work need it merged, or done (rolled out, its
  gates held, verified live)? Done: `wt rb --done <ticket>`, so its
  merge doesn't wake me early. Told it was canceled: rethink the
  plan, don't carry on as if it shipped.
- Did what I asked already answer? A bot or person may have replied
  "won't do that" to my request: read the reply before waiting on
  it, and never repeat a request it already declined.
- Is the wait long (an hour of logs, a soak)? A subagent's hooks
  block sleeps and polling loops, so it returns early with
  nothing: the wait stays in this thread (`wt w8`, or `wt sz` past
  the hour), and the subagent gets only the check to run once it is
  over.
- Is it a person? Have I asked them, where they will see it?
- Is this finished: merged, verified live, announced? Then close
  it, don't leave it open.
- Am I waiting for Rasmus? If so, will he be able to tell from the
  last section in the thread exactly what I need from him so he can
  unblock me quickly and effectively? A direction check: can he do
  it in two minutes from a local page (artifacts node)? Something
  to try: on the repo's head (is-it-good node).
- Does my question stop any work? What would I do next if he never
  answered: is there a reversible path that needs no one (fixing
  rather than declining), that I can start this same turn and let
  his answer stop or redirect?
