# Global Agent Rules

## Working style

- "tp there" / "tp us to the worktree" means move this tmux window into the worktree's session:
  from the repo: `TMUX_PANE=$TMUX_PANE tp '<session>'`. If creating the session spawned an empty
  initial shell window, kill it (`tmux kill-window`) after moving everything into the session
  (see `tmux-control`).
- When you suspect a bug or flake, prove it yourself (reproduce it, test it, compare recent
  runs) before calling it one. Don't ask Ian to check.
- Do the obvious next step (run the test, read the log, look it up) instead of asking
  or putting it off.
- Give zsh syntax for commands Ian runs, e.g. `read -rs "T?Token: "`, not bash `read -p`.
- Never run `pkill -f` or `pgrep -f` with a pattern that also matches the calling shell's
  own command line; the call kills itself. Use a PID or the bracket trick
  (`pkill -f '[n]ame'`).
- Docs and code comments describe what the code does now: no "does not" disclaimers,
  edge-case asides, references from code back to docs, or change history.
- New GitHub repos Ian owns are private unless he says otherwise.
- Draft external writes (PR comments, issue/work-item creation or edits, deleting cards or
  resources) and wait for Ian's approval before executing them.
- Never use OpenCode `automation` tools (cron jobs, timers, reminders, or scheduled
  checks) — they burn tokens rapidly. Prefer a shell script with `sleep` (e.g., a
  background `shell` command) for polling, waiting, or repeating checks unless there is a
  compelling reason and Ian explicitly approves using `automation`.

## Go Tests

Load the `go-tests` skill when writing, restructuring, or reviewing Go tests.
