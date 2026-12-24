# rex-reviewer

A native Lua block for Rex. This sandbox reviews `reviewer.lua` against the
first prototype (`346fa89`), so even a clean checkout has a real diff to read.
It's a platform experiment, not yet a general-purpose Git viewer.

Press `c` on numbered lines to draft a comment and `s` to choose a disposable
receiver. See [experiments A–D](EXPERIMENTS.md) for setup, results and limits.

## Run a separate development server

Tested with Rex Server and CLI `1.1.0-preview.4` (API 69), Rex for Mac `1.0.2`.
Run from the checkout root on macOS. The config, state and socket are separate
from your everyday server. This is **not** a filesystem sandbox: the server
runs as your user. Keep the socket local; no TCP listener is needed.

```sh
socket="unix://$PWD/dev.sock"
dev() { rex -S "$socket" --autostart=false "$@"; }
rex config check ./probe.lua
rex -S "$socket" server start --state-dir "$PWD/.rex-state" --config "$PWD/probe.lua"
dev server status
```

Check that the only listener is the checkout's `dev.sock` and that the plugin
is running. Start options don't change an already running server. Create the
session **once** (use `dev ls` to check for an existing one):

```sh
dev new reviewer-sandbox -c "$PWD" --window Sandbox
printf '%s\n' "$socket"
```

In a second Rex window, use Add Remote Host with the printed `unix:///...`
URL. Select `reviewer-sandbox` → `Sandbox`. Registering a CLI host alias alone
didn't make the session visible in our Mac client. Remote Control isn't needed.

```sh
dev block types
dev block ls -s reviewer-sandbox
# Replace SHELL_ID with the sandbox shell's ID from the listing.
dev block new dev.rexreviewer.review -s reviewer-sandbox -b SHELL_ID
```

## Smoke test

1. Press `r` to load the diff. Use `j/k` to move and `v` to start or clear a
   line range. Try a click or a drag in the text area.
2. Press `f` on a numbered row to see the same line in the file. Unnumbered
   rows (including deletions) open at the top. Press `f` again to return.
3. Run `dev config reload` after editing the plugin. Check `dev server status`
   and press `r` again. The file contents live in transient `self.cache`.
4. `q` closes only the reviewer. Repeat `dev block new` to reopen it.

To inspect the UI without typing into the shell, substitute the **reviewer** ID:

```sh
dev send-key -s reviewer-sandbox -b REVIEW_ID j
dev block call -s reviewer-sandbox -b REVIEW_ID format
dev block call -s reviewer-sandbox -b REVIEW_ID size
dev capture -s reviewer-sandbox -b REVIEW_ID --format=vt
```

## Preview API notes

- `probe.lua` declares `rex.plugin`. `module = "reviewer"` resolves to
  `reviewer.lua` beside the config. `rex config check` resolves the module but
  doesn't start it. `rex.block_type` and `rex.tui` exist in the plugin runtime,
  not in a plain `rex do` script.
- The block name needs at least two creator labels plus a flavor. Here the
  creator is `dev.rexreviewer` and the flavor suffix is `review`.
- `frame:print` takes a one-based column, row and text. A style from
  `rex.tui.style` is callable. `keys` callbacks update `self.state`; Rex redraws
  the block. Draft state survived both a plugin reload and a server restart.
- A new block can initially report an empty frame. Wait for the client to size
  it. A client's desired size can override a manual `resize` call.
- Reload starts plugins asynchronously. A successful reload doesn't mean the
  plugin started, and `server status` can retain an old error while running.
  Check `dev block types` for `available`. If you see “no block creators”,
  check `.rex-state/servers/*.log` for the specific `rex.block_type` warning.
  `server logs` looked in the default state directory on this build.
