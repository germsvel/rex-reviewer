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

## E–G. Workspace, editor and native actions

The [second probe](experiments/init.lua) is independent of the diff viewer.
We tested the server and CLI headlessly, not the Mac palette or visual layout.
From the checkout root use a **fresh** local socket and local state (not your
everyday server). Requires Git and Neovim on the login shell's PATH.

```sh
mkdir -p .rex-state
socket="unix://$PWD/.rex-state/placement.sock"
probe() { rex -S "$socket" --autostart=false "$@"; }
rex -S "$socket" server start --state-dir "$PWD/.rex-state/placement" --config "$PWD/experiments/init.lua"
probe server status
probe new placement -c "$PWD/experiments"
probe block ls -s placement
# Substitute IDs from block ls for SHELL_ID and VIEW_ID.
probe do -s placement -b SHELL_ID open_review
probe block ls -s placement
probe keymap
probe actions
probe block call -s placement -b VIEW_ID resize '{"columns":80,"rows":12}'
probe block call -s placement -b VIEW_ID show '{"line":2}'
probe block call -s placement -b VIEW_ID format
probe send-key -s placement -b VIEW_ID i
probe block ls -s placement
```

Edit only the fixture, save and quit Neovim. Inspect the blocks and reviewer
format again. Stop the disposable instance with `probe server stop` after
checking its listener and sessions. Stopping it ends programs on that server.

### E. Workspace

The action got the invoking terminal from `ctx.block_id`. Its foreground
process was in `experiments/`; Git resolved the checkout root, passed as
`self.options.root`. Use `anchor_id` and `side` for a split, not both
`anchor_id` and `window_id`. Focus moved to the new block. The server accepts
horizontal or vertical, not the Mac client's Best Fit. A pixel aspect ratio
heuristic split right at 80×24 and below at 35×55 with default cell metrics.
This tests local terminal CWD, not a remote host or an agent using a different
worktree than its foreground process.

`session.detach_block` hid the view without killing it. `session.move_block`
placed it beside the original terminal again with its ID and contents intact.
Use this for a toggle, not as durable storage. The probe always opens a new
view; lookup, reuse and synchronization are still product work.

### F. Editor round-trip

`i` creates a background tab with Neovim at the selected line, keeps the
terminal after exit and swaps its block with the reviewer. The reviewer lives
in the temporary tab during editing. A short `self:after` poll observes
`process.last_exit`. On normal exit we swap back, focus the reviewer, close
only the finished terminal by ID and reread the sample. We verified line 2
in Neovim, saved a change, and saw refreshed text at line 2 with the same
reviewer ID, original tab and no extra pane or tab left. No Remote Control.

Not production-ready: only the three-line fixture and clean Neovim. Handle
launch failure, closing/moving panes, focus changes and reload during an edit
before shipping. Avoid refocusing if the user has gone elsewhere.

### G. Native commands

- `rex.action` + `rex.bind` registered the opening shortcut. `rex actions`
  listed the named action and titled block methods. Verify discoverability
  and key conflicts in the actual Mac palette separately.
- The block method's default key is g. The config overrides it with z.
  `rex keymap` scoped z to dev.reviewprobe; sending z selected line 1.
- `block call ... show '{"line":3}'` displayed “Three” while the shell kept
  focus. This is enough for agent-directed navigation without submitting
  terminal input. The action form `rex do ... dev.reviewprobe.show line=3`
  rejected arguments on this build. Use typed method args and block call.
- After changing the method schema, a pre-existing block still advertised
  old methods after reload. Recreate the probe block before testing new APIs.

## H. Pure Lua highlighting

**Feasible without an external highlighter.** On Rex 1.1.0-preview.4, requiring
`vim`, `lpeg`, `treesitter`, `syntax` and `regex` failed in the block runtime.
Neovim's [Tree-sitter Lua API](https://neovim.io/doc/user/treesitter.html)
depends on the editor and language parsers. The original Lite editor's
[Lua tokenizer](https://github.com/rxi/lite/blob/master/data/core/tokenizer.lua)
is a more portable precedent. [Lite XL's tokenizer](https://github.com/lite-xl/lite-xl/blob/master/data/core/tokenizer.lua)
also uses editor-specific Unicode, regex and timing APIs. No upstream
tokenizer or grammar is vendored in this experiment.

[lexer.lua](experiments/syntax/lexer.lua) uses Lua patterns and carries lexical
state across lines. [view.lua](experiments/syntax/view.lua) prepares spans
before drawing and combines foreground and patch background in one Rex style.
Scan the old and new sources independently before mapping hunks: the same
Elixir keyword can be inside a heredoc on one side and code on the other.
Cache source spans separately from the diff so toggling the view can reuse them.

### Repeat the probe

From the checkout (use a fresh socket and state directory):

```sh
mkdir -p .rex-state
socket="unix://$PWD/.rex-state/syntax.sock"
syn() { rex -S "$socket" --autostart=false "$@"; }
rex -S "$socket" server start --state-dir "$PWD/.rex-state/syntax" --config "$PWD/experiments/syntax/init.lua"
syn server status
syn new syntax-test
syn block ls -s syntax-test
# Replace SHELL_ID and VIEW_ID with IDs from the listing and creation result.
syn block new dev.syntaxprobe.diff -s syntax-test -b SHELL_ID
syn block call -s syntax-test -b VIEW_ID resize '{"columns":78,"rows":12}'
syn capture -s syntax-test -b VIEW_ID --format=vt
syn block call -s syntax-test -b VIEW_ID check '{"copies":40}'
syn server stop
```

Observed ten sample rows (Elixir, HEEx, Lua and TypeScript), seven foreground
colors and two backgrounds in VT capture. The check reassembled each line of
`reviewer.lua` exactly. One callback scanned 40 copies (10,040 lines, 47,160
spans). This measures neither frame rate nor syntax accuracy on a large project.

This is a fixture, not the main diff viewer. The grammars are deliberately
partial: e.g. no general sigils, interpolated strings, TS regex disambiguation
or full HEEx nesting. The probe skips lines over 4 KiB; skipped delimiters can
invalidate later highlighting. Before shipping, test real repositories,
including Unicode, horizontal clipping, multiline edits and very long lines.
Prefer bounded scans with cached line states and plain text for unsupported
languages over doing work proportional to file size on every redraw.

## I. Rex's viewer versus Lite

On Rex 1.1.0-preview.4 (API 69), `com.superlogical.viewer.file` showed
`reviewer.lua` with styled chrome and line numbers but uncolored source in
VT capture. Its `show_view` method lists image, table, json, archive, folder,
text, hex and info. It offers scrolling, wrapping, navigation and reloading,
but we found no method to return syntax tokens or highlight arbitrary source.
`rex.tui.style`, `frame:print` and `rex.text.width` can handle the display.
Use the native viewer for previews, not as a dependency for line annotations.

[The Lite probe](experiments/lite/view.lua) runs the original tokenizer with
an eight-line replacement for the editor's syntax registry. No command,
native library or separate Lua installation is needed for highlighting.
The bundled upstream code is MIT licensed, with notices in each vendor directory:

- [rxi/lite at 38bd9b3](https://github.com/rxi/lite/tree/38bd9b3326c02e43f244623f97a622b11f074415/data):
  `core/tokenizer.lua` and the seven `plugins/language_*.lua` definitions
  (Lua, C, CSS, JavaScript, Markdown, Python, XML) under `vendor/lite/`.
- [lite-xl/lite-xl-plugins at 91854e4](https://github.com/lite-xl/lite-xl-plugins/tree/91854e472ed6d7a4ff2f636599d8327a32419857/plugins):
  `language_elixir.lua` (Elixir and templates) and `language_ts.lua` under
  `vendor/xl/`. The separate rxi/lite-plugins repository had no detectable
  repository license, so we didn't copy from it.

To reproduce section H with this probe, substitute `experiments/lite/init.lua`
and `dev.liteprobe.diff`. Use a fresh socket/state directory and server.
Additionally run `syn block call -s syntax-test -b VIEW_ID inspect_tokens`.
If you change only a required Lua module, check the plugin PID: config reload
alone didn't pick up a dependency edit until we changed the entry file.

Results: 14 rendered sample rows across 10 language modes, eight foreground
colors, two diff backgrounds. Token text round-tripped on all samples and
251 lines of reviewer.lua. The 40-copy check completed in one callback with
10,040 lines and 80,360 spans, not a frame-rate or memory benchmark.

Limits: the stock HEEx definition classified `{greet(@user.name)}` as plain
text. Our adapter passed that standalone expression back through Elixir and
verified the call and assign. This doesn't handle full HEEx, multiline
expressions or embedded ~H sigils. The original tokenizer doesn't split
Lite XL's multi-capture TypeScript declarations, so we use the first style.
Not every Lite XL plugin is compatible. Load only audited, bundled definitions
(they are executable Lua), cache tokenization outside draw, and bound work on
long lines before using this on arbitrary diffs. No production integration yet.

## J. Lite XL tokenizer in the same Rex runtime

Use the section H setup with `experiments/lite/xl-init.lua` and
`dev.xlprobe.diff` instead of the syntax probe. On a fresh block try:

```sh
syn block call -s syntax-test -b VIEW_ID examples
syn block call -s syntax-test -b VIEW_ID long_line
syn block call -s syntax-test -b VIEW_ID bench '{"xl":false}'
syn block call -s syntax-test -b VIEW_ID bench '{"xl":true}'
```

[Upstream Lite XL tokenizer](https://github.com/lite-xl/lite-xl/blob/df8fffd9c29fbd2f5c9a0a927ec7ec64814e619b/data/core/tokenizer.lua)
(MIT, notice beside the copy in `experiments/lite/vendor/xlcore/`). Rex
rejected the upstream `::continue::` label. The only control-flow patch
replaces the forward goto past an empty match with an if/elseif. The
[probe](experiments/lite/xl.lua) provides module stubs, a monotonic clock,
a 60 fps budget and byte-indexed aliases for XL string methods. These shims
change globals in this isolated plugin only; do not install them in a shared
runtime. Production should isolate these dependencies, bound work, handle
bad patterns without crashing, and reject unsupported regex grammars.

- Same 251-line reviewer.lua, same Lite Lua definition, source round-trip
  assertions, seven alternating runs per engine: medians **6.65 ms Lite**
  and **15.85 ms XL** inside the callback. Excludes disk read, rendering
  and CLI overhead. Not a claim about other languages, files or machines.
- A 3,300-byte line yielded 1,200 spans after two pauses. The test resumed
  immediately; a real reviewer should schedule work outside the draw loop.
- The TypeScript rule colors `interface` and `User` separately. The stock
  Elixir rules still style the entire ~H heredoc as a string. Two extra
  delimiter rules select HEEx inside ~H and Elixir inside braces. Verified
  tag, function and assign tokens plus return to Elixir after the heredoc.
  This tests a simple text node, not full Phoenix syntax or balanced braces.
- Accented text, CJK and emoji round-tripped inside strings/comments. Byte
  indexing is not equivalent to Unicode pattern matching. Don't confuse
  byte offsets with screen cells; use Rex text width for layout.
- Static survey at the section I plugin pin: of 104 top-level language_*.lua
  files, one (assembly_x86) was truncated. Of 103 complete files, 13 had
  literal regex assignments, 43 had table-valued token types, and 12 had
  literal nested syntax assignments. Absence of a regex assignment doesn't
  establish compatibility. At the XL core pin, C, C++, JS and Markdown had
  regex assignments; original Lite has pattern-only alternatives. Named
  sublanguages need a syntax.get resolver; this test uses direct grammar
  tables. No native regex engine, editor process or external parser was used.

## K. Worktree-scoped delivery (Slice 3)

Repeat C's receiver setup with the `dev.lua` server and `-c "$PWD/experiments"`
for both splits. Only this config opts into `review-probe`, matched by the
absolute `receiver.py` script path. Add two comments, open `p`, then `s`.
The ordinary shell was absent and both nested-directory receivers appeared.
Switching Alpha to blocked with `b` after opening the picker kept both drafts
and wrote nothing. Choosing Beta sent one numbered batch and no extra key.
After `i` in Alpha, Esc canceled another selection without writing; reopening
the picker and choosing Alpha succeeded. Both successful writes cleared the
pending list. No actual coding agent received input during these checks.

`program_status.records[].owner` supplies PID and name; compare both with
`process.foreground`, not just the reported app. Pi reports `done` after a
successful turn as well as `idle` when resting. Rex API 69 has no conditional
write tied to a process or mode. `terminal.input` falls back to carriage
returns for newlines without bracketed paste, so use one physical line.
Observed `bytes_written` equals the payload's UTF-8 byte length plus 12 for
the two paste markers. This is a queue receipt, not an agent acknowledgment.

## L. What starts a last-turn review?

Source investigation, Pi 1.11.0. Not a live hook test. See Pi's
`docs/extensions.md` (lifecycle), `dist/core/agent-session.js` (`_startRun`,
`_prepareRun`, `_handleAgentEvent`), `dist/core/extensions/runner.js` (`emit`),
`pi-agent-core/dist/agent-loop.js` (`runAgentLoop`, `runAgentLoopContinue`,
`runLoop`) and `dist/modes/interactive/program-status-reporter.js`.

A single request can generate several Pi turns. The final one may just
summarize edits made in earlier ones. Don't snapshot every `turn_start`.

- **One run from idle to settled:** `before_agent_start` is awaited once
  after input handling and preflight compaction, before the first model
  request. `messageType` distinguishes `user` from `custom` triggers. An
  alternative is the first `agent_start` after settlement. Guard subsequent
  starts: retry and continuation can repeat `agent_end` → `agent_start`
  inside one run. `agent_settled` is the final notification, including on
  abort. A preparation failure can occur before a run actually starts.
- **One delivered user message:** `message_start` with `message.role ==
  "user"` is awaited before the corresponding request, including queued
  steering and follow-ups. These need not cause another `before_agent_start`.
  A queued message's timestamp records enqueue time, not delivery. Several
  messages may be delivered together before one response. Programmatic user
  messages count too. This boundary excludes earlier work in the same run.
- **Rex status:** Pi reports working during compaction as well as generation;
  dialog dismissal can restore working, and repeated identical status reports
  are suppressed. Rex cannot make the writer wait for a snapshot. Use status
  for display, not as a reliable boundary (see D).

For an uninterrupted review of one request, prefer the whole run. Capture
before model tools execute, not on the first observed file change. Retain the
start snapshot through settlement, even on abort, and compare it to the live
worktree on demand. A later user edit or another agent's write counts too:
this is a time window, not author attribution. A missing or failed capture
must not silently reuse the previous run's baseline.

Still to prove with a disposable Pi instance: hook timing, identity across
session changes, and snapshot cost/coverage for dirty and untracked files.
Pi's example `git-checkpoint.ts` uses `git stash create` per model turn and
clears checkpoints at settlement; it doesn't cover untracked files or later
review. No Pi extension was installed or enabled for this investigation.

## M. Navigation, explanations and immediate questions

On an isolated Unix socket, an explicit `show` call to a reviewer opened
current worktree source while the shell retained focus. Two Ctrl+O jumps
restored the previous source cursor and then a visual selection in the diff.
A four-line range produced four highlighted rows in a VT capture. Pressing
`x` removed both the highlight and the explanation.

The optional `a` action was tested with the disposable receiver from C, not
a live coding agent. Selecting lines 1–2 of `experiments/sample.txt` and
submitting a question produced one bracketed paste, one Return, and focus
on that receiver. Unlike feedback delivery, this explicitly submits. The
agent's existing prompt contents are not exposed by Rex.

## N. Automatic refresh

On an isolated Unix socket, a two-second block timer followed a line in
`b.lua` after inserting a line above it and creating `a.lua`. The cursor moved
from line 2 to 3 but the saved comment stayed at 2. Pending showed `[stale]`
until the original code was restored. A same-size edit during visual mode
only appeared after Escape. The timer compares patch text, not file size
or timestamps, and reuses highlighted rows when the patch is unchanged.

A fixture exposed a Git edge case: after a staged deletion, recreating the
file leaves Git reporting both a deletion and an untracked file. Checking
the deletion patch alone misses the restoration. Check for the path on disk
as well before treating a whole-file deletion as current.

## O. Vim keys in a native block

Rex accepted digits, brackets, slash, Shift+G, Shift+N and Ctrl+D/U as
block method keys. On a private Unix socket, `gg 10j` moved ten rows from
the first hunk header, `2]c` reached the second change and `[c` returned to
the first. The commit picker now uses `m` rather than delaying every `g`
while waiting to distinguish it from `gg`.

Searching the file list for `motion`, opening that diff, and searching
for `change` gave independent results. `n` and `N` moved between matching
lines. `v 2j y` called the copy action for three lines. Tests check the
payload; this headless server cannot verify the Mac clipboard.

## P. Full source from a patch

In the isolated Rex block, `f` on an addition opened the worktree at line
156. Moving up and toggling back landed on patch line 155. Jumping to the
start of the file instead landed at the first visible context line with a
notice. A deletion opened the base blob at old line 17.

The historical fixture holds three different versions of one line. Toggling
from the deletion and addition showed the first and second versions. An
agent jump showed the live third version; going back restored the second.
Keep the blob ID in jump history, not a copy of the entire file.

## Q. Resume a review

On a disposable local socket, invoking the toggle from either the reviewer
or its terminal detached the same block. A second window in the same
worktree got an independent reviewer. Detached blocks have no window ID in
`session.list_blocks`, so record the window in block state before detaching.
`move_block` followed by `focus_block` restored the original ID and focus.

After stopping and starting the isolated server with the same state directory,
the hidden view returned to line 21 of `rex_reviewer/comments.lua` in full
source for the same two-commit range. A headless capture needed a resize to
trigger the first draw. Restarting the plugin also restored an uncommitted
diff at line 5. In a disposable repository, editing a commented line while
hidden showed the stale warning on resume. Shift+Q removed the block; a new
one still read the draft. No feedback was sent.

## R. Edit and return without swapping panes

Unlike the swap probe in F, a focused `session.new_layer` can run the editor
in the reviewer's window without moving the reviewer. Rex removes the layer
on normal command exit. No plugin callback has to close a block or move focus.

On an isolated Unix socket, clean Neovim opened `a file.lua` at line 2 from
the diff. Saving and quitting restored the same reviewer ID and focus with
the updated line. From full source it opened at line 3. Restarting the plugin,
focusing the shell and then saving and quitting left focus on that shell;
the reviewer refreshed underneath. Pressing `i` again reused an open editor.
Manually closing the editor block and reopening also worked. The session
returned to its original two blocks and one layer.

A missing executable leaves a terminal with the shell error visible. This
is Rex's quick-failure behavior; leave dismissal to the user rather than
closing a potentially repurposed terminal. These were headless CLI checks,
not a visual check of the Mac floating layer.

## S. Right-hand placement and Pi discovery

Rex calls a left/right layout `horizontal`: the name describes the axis,
not the divider. With a 50-column, 60-row terminal, both opening and
resuming placed the focused reviewer on the right with the same block ID.

In a normal checkout Rex reported Pi as foreground `node` with `argv0`
set to `pi` and no script. Its one program-status record said `pi`, owned by
the same Node PID. A read-only call to the updated picker found the live
pane; no input was sent. Tests use fake delivery to check that changing the
title after selection prevents a write.

## T. One reviewer across tabs

This supersedes Q's per-window lookup. On a disposable server, two terminals
in the checkout root and a subdirectory in separate windows returned the
same reviewer ID. After hiding it in the first window, toggling from the
second restored that ID beside the second terminal. The session still had
two terminals and one reviewer.

## U. Agent discovery through Rex

Rex API 69 exposes a block type's description in `rex block types --json`,
and a method's description and JSON Schema in `rex api describe`. The
`show_code` action and the `show` method share that schema. Use
`rex actions --json` to see the action's example. Existing blocks keep
their original method metadata in `block inspect` after a config reload.

On a disposable server, an unfocused terminal ran `rex do show_code`
without a reviewer ID. The result identified the reviewer in another tab.
An invocation from a subdirectory also resolved to that reviewer. Focus
didn't change. With only a hidden reviewer, the action failed without
reattaching it or creating a new one.

## V. Compose before choosing an agent

With one disposable receiver in the worktree, `v j a` on the sample opened
the question prompt. Enter sent the question and lines 1–2 as one bracketed
paste followed by one Return. With two receivers, Enter opened the picker
instead. Choosing Beta sent the composed question once and focused Beta.
A receiver outside the worktree was ignored. Automated checks also cover
canceling, blocked agents and refreshing a picker down to a single target
without submitting. No live agent was used.

## W. Opening without toggling or duplicating

On a disposable server, repeated `rex do open_review` calls from a terminal,
the reviewer and a second tab in a subdirectory returned the same block ID.
After `q`, even a raw `block new` with just the same root reattached the
original reviewer and closed the fresh split. Rex returns the new ID before
the redirect, so automation should use the action. A raw split with
`--focus=false` left the shell focused when the reviewer was in another tab.

Rex validates `block_type.options` on **restore** too. Requiring an editor
made an older test block unavailable (`restore_failed`). Require only an
absolute root, and validate or default the editor when opening it. The
root-only fixture opened vi and the action-created reviewer opened nvim.

The `create` callback runs again on plugin restart. Mark initialized blocks
in persistent state and spare older bookmarks and hidden reviews. Defer
sibling lookup until after creation and only redirect toward lower block
IDs so two fresh splits cannot both close each other.

## X. Resolve the editor in the interactive terminal

On a disposable server, `rex do` saw VISUAL and EDITOR set to nvim, but
the plugin and config saw neither. A login shell alone also lacked them.
Using `interactive = true` for the default editor terminal let the user's
shell set both before selecting a program. On the same sample line, `i`
then started nvim instead of vim. Explicit argv settings still skip lookup.
The selection script has fixed text: the file and line are separate arguments.

## Y. Install beside an existing config and launch from the desktop

Copied only the runtime tree to a temporary checkout outside this repository.
A symlink named `rex_reviewer` beside a separate `init.lua` worked for both
`require` and plugin startup. An existing action and binding still worked.
In a fresh Git worktree, open, repeat, toggle, resume and show_code used the
same reviewer. No development config or test receiver was needed.

[Rex's execution model](https://www.superlogical.com/rex/docs/reference/lua#where-lua-runs)
explains why a palette action can be missing despite a correct sandbox
keymap. Mac uses its bundled server's config. When `ctx.server` is present,
forward the action via `rex.call("client.action", ...)` to the session server.
Do not pass the server selector again. This keeps worktree discovery,
editor settings and trusted agent configuration on the destination host.

On API 69, `client.keymap` returned the configured shortcut and palette
titles without diagnostics. `client.action` with origins `key` and `palette`
toggled and reopened the same reviewer. A script exercised the forwarding
path against a real session action endpoint with a simulated remote context.
These checks don't exercise the Mac app's physical shortcut, palette UI or
cross-server relay. `rex send-key` to a block does not simulate the desktop
dispatch of a named config action.
