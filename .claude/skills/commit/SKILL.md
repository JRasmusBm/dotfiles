# Commit

Create atomic commits from uncommitted changes: one commit per
logical, independently revertable group.

## Grouping

- One tool or feature per commit (e.g. a new alias + the shell config
  for it).
- A config file and its `files.csv` row go together.

## Commit Messages

- Subject: `<tool or script>: <what it does now>`, ticket in parens
  when there is one (`wt-tell: … (RAS-159)`).
- Focus on the "what" and "why", not the "how".

## Execution

- Stage files explicitly by name, not with `-A` or `.`.
