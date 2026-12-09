---
name: quickfix
description: "Reformat file references from conversation into vim quickfix format."
---

# Quickfix

Output the conversation's file references (with line numbers) as one
fenced code block, loadable via `:cgetbuffer`:

```
src/components/Button.tsx:42:0: handler missing
src/utils/format.ts:10:0: unused import
```

- Project-relative paths; column 0 unless known.
- One line per issue, message a short summary.
- Keep severity order if there is one (errors, warnings, info).
