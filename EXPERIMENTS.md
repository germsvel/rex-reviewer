# Rex block experiments

Observed on macOS, server 1.1.0-preview.4, API 69. See [README](README.md)
for the isolated server and CLI smoke tests.

## A. Git and files

No helper process is needed for a small Git query beyond Git itself. In a key
callback we ran `git status --short` and `git diff`, and read `probe.lua` with
`rex.fs.read`. Pass an argument list, not a shell string. Set `cwd` explicitly:
the default was not our checkout. `rex.fs.script_dir()` locates the plugin,
not necessarily the repository the user wants to review.

`rex.exec.start` returned a running handle. We read a file before `:wait()`
returned the status output. For one query `rex.exec` is simpler. Check both
launch failure (`nil, err`) and `result.ok`: a nonexistent ref returned code
128 and stderr. The viewer sets a three-second timeout. `on_exit` was ignored
with a log warning. See [Lua API](https://www.superlogical.com/rex/docs/reference/lua.md#rexexecargv-opts)
for streaming callbacks and timeout behavior. We haven't benchmarked large diffs
or established output limits. Keep I/O out of `draw`.

## B. Viewing changes

The block renders the visible slice of a unified Git patch. VT capture confirmed
addition/deletion colors and three highlighted lines after `v j j`. `f` on an
addition showed the matching source line and returned to the same diff row.
The mapping is deliberately new-side only. Lines are clipped, not wrapped.

`on.mouse` receives one-based coordinates; a synthetic `block.event` at x=4,
y=9 arrived as x=5, y=10. Use `kind` (`press`, `drag`), not `action`. This
tests line selection, not character selection or copying. `rex.tui` exposed
`style`, `field` and `text_view`, but no obvious syntax highlighter. Diff
colors aren't language highlighting. Test actual pointer gestures and long
Unicode lines before choosing a renderer.

## C. Delivering a draft without submitting it

The plugin can call `rex.session.list_blocks{}` and then
`rex.block.call("com.superlogical.terminal", "program_status", {block_id = id})`.
Pi reported its app and working state on the main server. We tested writes
**only** with two disposable terminals advertising `app=review-probe`. The
fixture uses Python 3 and macOS terminal APIs; it's not a runtime dependency.

From the checkout, with the README's dev function and sandbox shell ID:

```sh
dev split -s reviewer-sandbox -b SHELL_ID --split below --label Alpha --shell=none -- /usr/bin/python3 "$PWD/receiver.py"
# Repeat with --label Beta.
```

1. In the reviewer press `r f v j c`, type a comment, then Enter. This probe
   holds **one** draft; a new comment replaces it. The draft includes a snapshot
   of the selected lines. It doesn't follow later edits.
2. Press `s`. The plugin runtime had no `rex.ui`, so we draw the picker in the
   block; `self:input` provides the comment field. Use j/k and Enter or Esc.
3. While the picker is open press `b` in Alpha to simulate a permission prompt.
   Try delivering to Alpha: the block rechecks status and keeps the draft.
4. Choose Beta. Its screen should show one paste with embedded newlines and
   no extra Return. Press `i` in Alpha to go idle. `q` closes a fixture.

Verified the above with CLI key events and receiver captures. The input call
uses one `parts = { { paste = text } }` and no Enter. Success means Rex accepted
the input, not that an agent processed it. App labels are self-reported. Before
supporting actual agents, keep the bracketed-paste check, verify identity and
address the race between checking the recipient and writing to its terminal.

## D. Refresh, status and persistence

- Pressing `r` also starts a block timer. `self:every(1, fn)` polls
  `rex.fs.stat(path).mtime` in seconds. After a real edit, the open source
  view updated from 233 to 246 lines without a reload. This watches one file,
  not the Git index, refs or tree. Editing the plugin source changes the
  *displayed diff*; reloading the config changes *running code*.
- With a draft, press `w` in Alpha, edit reviewer.lua, then press `i` in Alpha.
  Open the picker again. We observed `terminal.program_status_changed` in
  `rex.on` with the block ID and record, then saw “file changed” from comparing
  an in-memory snapshot at working with the file at idle. No writes to Git.
  This isn't a reliable last-turn boundary. Events can follow the first edit,
  a blocked agent can resume mid-turn, and concurrent writers share the file.
  Test Pi's actual lifecycle hooks before treating this as a review scope.
- A saved comment survived config reload and was delivered intact. To check
  restart behavior, we started a **third** local socket with a new state
  directory, made a draft, stopped only that server, and started it again
  with the same paths. The restored block retained its ID and draft in
  `self.state`, but the diff in `self.cache` was empty until refreshed. We
  stopped and discarded that test instance. This doesn't prove persistence
  after intentionally closing the block. Assume draft snippets are stored on disk.

## Decision

Keep Lua for the next slice. Git, rendering, block-local input, timers and
status observation all worked without an extra service. Reconsider a helper
after measuring large patches, syntax highlighting and worktree snapshots.
The highest-risk integration is still identifying a safe destination and an
accurate turn boundary with real agents, not rendering the diff.
