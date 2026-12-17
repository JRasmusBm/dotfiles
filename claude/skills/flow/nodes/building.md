# Writing the code, or briefing who writes it

- Can I fit this into an existing solution, or is it completely
  new?
- What I'd copy: is it what the repo mostly does, or just the
  nearest example? Who chose it: a person who reviewed it, or an
  earlier agent? Code on base is released, not endorsed.
- Does the repo have skills for this kind of change (UI, copy,
  migrations)? Loaded before the first edit, in every builder too?
- Does the base already have it (`git log`/grep on origin/<base>)?
  Check before briefing.
- A big feature: many small builders, isolated subagents (harness
  worktree isolation, not `wt`), rebased onto the feature branch
  and tested before it lands? Each landing stays reviewable and
  this thread stays free.
- Does it change something shared (a query, a helper)? Who else
  calls it, and are their tests in the builder's done-when?
