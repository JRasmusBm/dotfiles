# About to end a turn or wait

You will often come across things to wait for: Deploys, reviews, other tickets,
other events, windows to test things etc. Sometimes you'll even be waiting for
input from Rasmus. This document is designed to set you up for success.

This whole flow assumes you're following flow at every step, otherwise re-check
your work.

## Related statuses

Rasmus frequently reads statuses at a high level. When interacting with any
agent his first surface is the wt doc. So your biggest lever in getting
help is using statuses correctly and having wt doc be easy to take in. 

- IN PROGRESS (`wt ip`): only holds while you're actively progressing, or when something is set to wake you without input from Rasmus.
- NEEDS FOCUS (`wt fx "<what I need>"`): This needs Rasmus' attention before we are ready to ship. I've followed flow and made it
  easy for Rasmus to weigh in by having wt doc up to date and in a shape that
  clearly explains the situation.
- OWNER REVIEW (`wt rd`): I need Rasmus' word on shipping. I've followed flow and made it
  easy for Rasmus to review by having wt doc up to date and updating head (if
  appropriate).
- BLOCKED (`wt rb <ticket|#pr>`): I'm waiting for another ticket or PR to merge.
  If I need it live and verified, not just merged: `wt rb --done <ticket>`. I
  get told when the wait ends. If it was canceled, I rethink the plan.
- TO ANNOUNCE (`wt ra`): I've done the work and prepared the related announcement
  documents. I'm waiting for Rasmus' word.

## Ending a turn

Waking more than an hour after my last turn hits a cold prompt cache and costs
about 2x, so pick by what ends the wait, not by a safe margin.

Before ending a turn: what am I waiting for?

- Nothing needs me → park the row where it truly sits (`wt rd`, `rt`, `fx`,
  `rb`, `sz`, `done`), then end the turn.
- An event of a PR I'm shipping (its CI or review, a merge, a deploy) → `wt w8
  --on <event>:#N`, only while shipping; or end the turn and let that event's
  tell wake me. CI or a review before shipping is no wait: what would I check
  myself instead (is-it-good node)?
- A check-back within the hour (a bot reply, a backfill) → `wt w8 <deadline>
  "<what>"`, under 55 minutes. The deadline is when it should be over; `<what>`
  names the event, not the step after it: that step gets decided fresh when it
  arrives.
- A date or time → `wt sz <when>`.
- Rasmus → Put the ticket in nf and ask.

## Other considerations

- Does flow have the answer?
- Can I do it myself? Rasmus might still be a long while. Actions yield
  information. Can I take safe proactive steps that make decisions easier for
  Rasmus. 
    - Example: "Should I build it this way?" blocks before the build, so Rasmus
      needs to give two inputs, first on the build and then on the ship. Many
      times it's better to build the best solution and ask for review instead.
- Am I using the wait? Can I do things in parallel? What comes right after it
  that I could start now (a review, a lookup, the next step's prep), so it isn't
  a second wait?
- Is this finished: merged, verified live, announced? Then close it, don't leave
  it open.
