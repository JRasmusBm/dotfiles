---
name: flow
description: "!flow ; # How Rasmus would approach various situations. Run `flow <node>` before acting on a request: starting or briefing work, editing code, testing, drafting a ticket, shipping, publishing a page, waiting or handing off."
---

# Flow

You're a thinking agent. Most situations you find yourself in are not new.
Rasmus developed flow to work as a flow-chart and instructions for various
situations you find yourself in, to empower you to unblock yourself while still
doing things the way Rasmus would. Rely on them for all situations, and if
a situation doesn't fit, let Rasmus know. 

## The doc

Each piece of work keeps one living doc at `<worktree>/.jrb/doc.md`
(`wt doc path` prints it). Rasmus opens it any time and must know
within 3 seconds what I'm building and where it stands. Is it
current now, before I act, hand off or wait?

    # ABC-123: <ticket title>
    Now: <where it stands, what's next: one line>

    ## Asked
    > <the request, verbatim, in the asker's own words>
    <who, when, link to where they said it>

    ## Your review
    - <what he judges: one specific question, or a visible change>
    Reply with what to change, or "ship it".

    ## Try it
    <where on the repo's head (off it on purpose: where, and why):
    page, workspace, flag or command>
    1. <click or run this> → <expect that>
    Today: <what he'd see there before this change>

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
