---
name: teach
description: "Load when asked to teach, explain deeper, or expand on concepts from the conversation."
---

# Teach

Pick 1-3 concepts, tools or techniques from the conversation that have
more depth, and expand on each: the broader pattern or its name, useful
flags and variants, related tools, history that explains why, common
pitfalls. Assume competence: explain the why and the connections, not
basics. Concrete examples from what we did. Link official docs.

## Example

**git log -S (pickaxe search)**

We used `git log -S 'pattern'` to find when code was introduced.
"Pickaxe" finds commits where the count of a string changed.

- `git log -G 'regex'` — commits whose diff matches the regex (broader)
- `git bisect` — binary search for the commit that introduced a bug
- `git blame` — last change per line, not its introduction

Docs: https://git-scm.com/docs/git-log#Documentation/git-log.txt--Sltstringgt
