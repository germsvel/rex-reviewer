# Contributing to rex-reviewer

Start with [the user guide](docs/guide.md) and [design decisions](DESIGN.md).
The plugin lives under `rex_reviewer/`. The entry point, `init.lua`, registers
Rex actions. `block.lua` handles keys and `view.lua` draws the interface.
The [technical notes](docs/technical-notes.md) cover Rex lifecycle quirks,
highlighting, agent delivery and possible last-turn review boundaries.

## Run a separate development server

Tested with Rex Server and CLI `1.1.0-preview.4` (API 69), Rex for Mac `1.0.2`.
Run from the checkout root on macOS. The config, state and socket are separate
from your everyday server. This is **not** a filesystem sandbox: the server
runs as your user. Keep the socket local; no TCP listener is needed.
Install the development config only on this server. It enables immediate
questions and recognizes a test receiver.

```sh
mkdir -p .rex-state
socket="unix://$PWD/.rex-state/reviewer.sock"
dev() { rex -S "$socket" --autostart=false "$@"; }
rex config check ./dev.lua
rex -S "$socket" server start --state-dir "$PWD/.rex-state/reviewer" --config "$PWD/dev.lua"
dev server status
```

Check that the only listener is the checkout's `reviewer.sock` and that the plugin
is running. Start options don't change an already running server. Create the
session **once** (use `dev ls` to check for an existing one):

```sh
dev new reviewer-sandbox -c "$PWD" --window Sandbox
printf '%s\n' "$socket"
```

In a second Rex window, use Add Remote Host with the printed `unix:///...`
URL. Select `reviewer-sandbox` → `Sandbox`. Registering a CLI host alias alone
didn't make the session visible in our Mac client. Remote Control isn't needed.

From the sandbox terminal, `cd` to a worktree and run `rex do open_review`.
A clean checkout shows **No uncommitted changes**. The sandbox config alone
does not install shortcuts in the Mac app (see [Launch](docs/guide.md#launch)).

## Test changes

From the checkout, run:

```sh
rex config check ./dev.lua
dev do -s reviewer-sandbox ./test.lua --json
git diff --check
```

The suite should print `"Review checks passed"`. It exercises Git,
patch parsing, highlighting, comments and simulated delivery in temporary
worktrees. No agent receives input from the test. The test removes
its fixture after running.

When upgrading from an older block schema, close
the old reviewer before reloading the config: Rex keeps the old method list
on existing panes. For module-only edits, restart the plugin:

```sh
dev do -s reviewer-sandbox -e 'return rex.plugin.restart("dev.rexreviewer")'
```

## Test agent delivery manually

Never send test feedback to a live agent. Use a throwaway Git worktree with
a sample change, a shell and the disposable receiver. Run the following from
the plugin checkout, replacing `SHELL_ID` and `/path/to/fixture`. The shell
must also be in that fixture worktree when you open the reviewer.

```sh
dev block ls -s reviewer-sandbox
dev split -s reviewer-sandbox -b SHELL_ID -c /path/to/fixture --split below \
  --label Receiver --shell=none -- /usr/bin/python3 "$PWD/test/receiver.py"
```

Only `dev.lua` registers this Python fixture. It prints received input and
never executes it. Use `b` in the receiver to simulate a blocked agent and
`i` to go idle. Check that blocked delivery retains drafts, `s` pastes without
Return, and the opt-in `a` submits a question with one Return. Press `q` in
the receiver to quit.

When finished, verify the socket with `dev server status` before running
`dev server stop`. Stopping the development server ends its sessions.
