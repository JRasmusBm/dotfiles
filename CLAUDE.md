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
`git pull --ff-only`. Other sessions' WIP there is theirs:
never stash it (no `git stash`, no `--autostash`), commit it
or check it out. Commit only your own paths or hunks
(`git add <path>`, `git apply --cached` for a hunk). WIP
blocks the pull? Leave it and say so: its session pulls. No CI runs on
PRs and `/iterate-review` doesn't exist in this setup: for
the flow skill's is-it-good node, local tests plus that live
check stand in for CI.
