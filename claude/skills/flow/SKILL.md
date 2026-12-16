---
name: flow
description: "How Rasmus would think whenever deciding what to do
  next: picking up a ticket, finding a change, judging whether it's
  good or shipping it, CI red or a review in, merged or deployed,
  telling people or agents, waiting or ending a turn, learning
  something. Most of all when the prompt already says what to do (a
  tell, a brief, a wait's deadline): give that moment to a subagent,
  which reads only its node (`flow <node>`)."
---

# Flow

You're a thinking agent. Nothing here tells you what to do: these
are the questions Rasmus would ask himself. Whenever deciding what
to do next, answer them fresh for the work in front of you, then
decide. An answer from an earlier step is not an answer, and neither
is a next step someone wrote for you: a tell's "fix it, push",
"carry on", a launch brief's rules, the plan in my own wait note or
last message. Those are input to the node, not its answer.

Any step, give it to a subagent with the following considerations:

- Does Rasmus have to step in here, or can I unlock it myself?
- What step am I at? Which node below fits?
- Does this step need what I've built up in context?
- What do I want the agent to report back? How would I know a report is wrong?
- Have my assumptions changed since I started? (Another PR taking it
  in a different direction, the ticket changed, it stalled long
  enough that it no longer matters.)
- Have I been at this step before for this work? What's different
  this time, and if nothing is, why would the result be?

- Nothing here fits, or I stretched a node to make it fit? Then a
  node could be missing: what question would have helped? Tell
  Rasmus as the waiting node says, with the node or question I'd
  add. Once he decides, record it: a new node, or an edit to an
  existing one.

## The doc

Each piece of work keeps one living doc at `<worktree>/.jrb/doc.md`
(`wt doc path` prints it). Rasmus opens it any time and must know
within 3 seconds what I'm building and where it stands. Is it
current now, before I act, hand off or wait?

    # ABC-123: <what it builds, in his words>
    Now: <where it stands, what's next: one line>

    ## Your review
    - <what he judges: one specific question, or a visible change>
    Reply with what to change, or "ship it".

    ## Try it
    <where on the repo's head (off it on purpose: where, and why):
    page, workspace, flag or command>
    1. <click or run this> → <expect that>
    Today: <what he'd see there before this change>

    ## Asked
    > <the request, verbatim, in the asker's own words>
    <who, when, link to where they said it>

    ## Building
    <problem and goal: two lines>
    - [ ] <acceptance criterion, ticked once Tested shows it>
    Assumes: <one line each>

    ## Decisions
    - <decision> | <why>

    ## Tested
    - <criterion>: ![<what to look for>](screenshots/01-<what>.png)

- Do the title and Now line alone answer "what is it doing"? The
  rest is for when he reads on.
- Your review, written for each `wt rd` (which refuses without it
  and Asked), gone once he answered: could he answer each line after
  a minute of trying it, knowing nothing of the code? Three at most,
  the calls I'm least sure of first. Nothing open? "Good to ship as
  is?".
- Asked: whose words are they? A ticket an agent wrote is not the
  request: follow it to the Slack message, call or prompt it came
  from. No link to be had (he typed it in a chat)? The quote alone.
- Does it fit one screen? Rewrite, don't append: a stale line, a
  log of steps, a recap, a paragraph where a line does: cut it.
- Could he test it from Try it alone, without asking me? Write it
  once I know what I'm building, while he can still catch a wrong
  direction; keep it true as the design moves.
- Did the brief or spec leave a call open? Could I build something
  he can try that validates the idea, or a proof of concept if
  doing it properly takes a big change? Something he tries says more than
  a thousand words of text: show him and go on while he looks. A
  call goes in Decisions, one line with the reason, once he
  confirms it; drop one once a later call of his replaces it.
  Alone, no reviewer: write it and mark it unconfirmed.
- It is the only copy: the review page (its rendering, artifacts
  node) and the PR body draw from it. Something they need that it
  lacks goes into it first.

## Nodes

Read a node with `flow <node>` (`flow shipping`), never by opening
its file: it prints the node, then the same-named node from each
extra location in `$LOCAL_CONFIG/flow-locations` (work specifics,
tools, repos and teams, that can't be public).

- Asked for a change, or found one → `flow asked-for-a-change`
- Writing a ticket → `flow drafting-a-ticket`
- Picking up a ticket → `flow picking-up`
- Starting new work or a follow-up, briefing an agent →
  `flow starting-new-work`
- One branch for many small fixes, shown to a designer → the
  `head-branch` skill
- Handing off, or another agent should know something →
  `flow telling-another-agent`
- Writing the code, or briefing who writes it →
  `flow building`
- Built, checking it works → `flow does-it-work`
- Showing Rasmus a page (an artifact: what I tested, a decision,
  a report) → `flow artifacts`
- Tested, deciding whether to ship → `flow is-it-good`
- Shipping: CI, review bots, a gate; rolling forward or stopping →
  `flow shipping`
- Merged or deployed, checking it works in prod → `flow live`
- Infra to apply by hand → `flow applying-infra`
- Live and working, or asked for its announcement draft → `flow announce`
- About to end a turn or wait → `flow waiting`
- Learned something worth remembering → `flow learned-something`
