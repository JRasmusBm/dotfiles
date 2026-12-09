---
name: dictation
description: "Hammerspoon dictation setup. Load when discussing dictation, voice input, or CopyQ."
---

# Dictation

How it works, keys, voice trigger, log and tunables: the header and
constants of
`window_manager/hammerspoon/Spoons/Dictate.spoon/init.lua`; wake word
training: `wakeword/train.sh` and `record.py` headers; deps and
models: `install_dependencies/dictation`. Reload Hammerspoon after
editing the spoon.

## Decided, don't redo

- No resident whisper-server: model load is ~0.2s of a call; Whisper's
  fixed 30s-window encode (~0.6s) dominates.
- Keep VAD: without it Whisper hallucinates ("Thank you.") on silence.

## Troubleshooting

- **Voice trigger silent:** `wakeword.log` shows "listener exited"
  (missing venv or models), or it is muted or in a call.
- **Count false triggers:** `grep -c ignored` in the log, plus acted
  starts you didn't say.
- **"Dictation failed" after a Homebrew ggml upgrade:** whisper-cli
  fails with "Library not loaded: libggml.0.dylib". Fix: `brew upgrade
  whisper.cpp` (the formula was renamed from whisper-cpp).
- **"CopyQ not responding" / CopyQ seems crashed:** usually a hung
  server, not a crash (no `.ips` report; `open -a CopyQ` fails with
  -1712; `pgrep -lx CopyQ` shows it alive with stuck `eval` children).
  Fix: `pkill -9 -x CopyQ; open -a CopyQ` (a hung server ignores
  SIGTERM); `CopyQ eval 'size()'` answering confirms. App Nap is off
  (`defaults write io.github.hluk.CopyQ NSAppSleepDisabled -bool YES`).
  If it still hangs, `sample <pid>` the server before killing it: the
  log never shows the hang.
- **Upgrading CopyQ:** the Homebrew cask is disabled (fails Gatekeeper,
  so `brew upgrade` never updates it). Install the GitHub release dmg
  (`-m1` on Apple Silicon) and check its sha256 against the release
  asset digest. Then run `codesign --force --deep --sign -` on the app:
  without it macOS kills it on launch ("Code Signature Invalid" in a
  `.ips` report, `open -a` says "Unable to find application").
