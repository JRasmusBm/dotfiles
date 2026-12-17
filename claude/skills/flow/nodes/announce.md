# Live and working, or asked for its announcement draft

This is the part where we communicate the changes we've made. General flow is:

- The agent creates one or more drafts and writes them to `$LOCAL_CONFIG/announce/<tmux session>.md`.
- Rasmus signs off on the draft or sends it himself.

In some special cases Rasmus might authorize you to communicate without seeing
the draft first, in those cases be extra careful to be correct in what you're
saying. Read the room, insensitive, untimely or incorrect communication is
harmful.

## Questions to ask yourself

- Is the change in a shared repository where communication even
  makes sense? Otherwise skip this step.
- Is it already settled? Did Rasmus move the ticket on himself, e.g.
  to Done or has somebody announced it already, in the channel or
  from a related ticket? Skip this step.
- Is it a game-changer for customers/staff, and which channel does
  that make it?
- Who reads it: customers or the team? Is it sensitive enough to
  warrant Rasmus' attention?
- Who is waiting to hear about this, and where? (The thread it came
  from, an earlier post that promised it.) Read the room there
  first: what did we promise? Is this a useful notification? Would
  it be more helpful to merge it with other changes, and is this the
  last item in the batch that should post, or should we skip in
  favor of a later one? A sub-issue with open siblings: the parent
  owns the post, so tell its agent what went live instead.
- Would Rasmus send it as written: clear, to the point, in his voice?
- Check the date: is it still worth sending, or would it come across
  as old news?
- Does it require numbers? (For example improved error percentages)

## Draft file format

The draft file, nothing else in it:

    to: #channel
    line: <one line for a grouped post, ticket linked>
    ---
    <the full post: time-machine format, my-voice skill>
    ---
    to: #support <permalink of the thread it was reported in>
    line: <its line there>
    ---
    <what that thread needs to hear>

One draft per text, as many as it needs. Same text in several places:
repeat the `to:` line. A `to:` is a `#channel`, a Slack ID or a Slack
permalink, nothing else: a place Slack can't reach (Linear, an app
thread) gets no draft.

## When no communication is needed

- No communication needed? Even as part of a grouped message? Move to the next
  step (usually `wt done`). 
