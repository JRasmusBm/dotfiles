# Dotfiles

## Adding a dotfile

Add it to a directory here, then a `files.csv` row:
`is_dir` (`True` for a whole directory), `source` (relative to
the repo root), `target` (relative to `$HOME`). Install with
`sh scripts/symlink` (not executable); it backs up replaced
files to `~/.backup_dotfiles/`.

## Shipping

Agents merge their own PRs here and verify the result
live (installed scripts, launchd jobs, a real run) without
asking: the repo is my personal tooling, the merge is the
release, and waiting on me only stalls it. Live means the
main checkout ~/projects/dotfiles has pulled main, with
`git pull --ff-only`. Never commit other sessions' code without an explicit
/commit. Never stash it (no `git stash`, no `--autostash`). Commit only your own paths or hunks
(`git add <path>`, `git apply --cached` for a hunk). No CI runs on
PRs and `/iterate-review` doesn't exist in this setup: for
the flow skill's is-it-good node, local tests plus that live
check stand in for CI.
