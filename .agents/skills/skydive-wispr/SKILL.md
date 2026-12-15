---
name: skydive-wispr
description: Configure a Skydive push-to-talk shortcut on macOS or troubleshoot Wispr Flow focus and binding conflicts.
---

Run commands from the [project root](../../../README.md). Use `bash setup.sh` for interactive setup. For diagnostics, run `make cli` and `.build/skydive doctor` in the same terminal that runs the helper.

Keep the user's regular Wispr shortcuts intact. For mouse setup, type the name of the existing Wispr keyboard binding, select `m`, quit Flow and record only the spare button. Reopen Flow after saving. Set `dictate` to an unused trigger and `wispr` to an existing modifier-only Push to talk shortcut. Preserve unrelated settings in `local.conf`. Check changes with `.build/skydive validate local.conf`.

Use `bash setup.sh preview` to check focus without generating keystrokes. Stop with Ctrl+C. If the composer is missing or ambiguous, stop there. Only start live dictation on request. A change in character count does not verify the transcript.
