# rex-reviewer

Review the invoking terminal's Git worktree in a native Rex split. Browse files
on the left and read unified diffs on the right. By default it compares HEAD to
the working tree (staged and unstaged edits together) and includes non-ignored
untracked files. Renames appear as a deletion and an addition. Before the first
commit, the comparison starts from an empty tree.

Collect comments across files and paste them into a chosen agent without
submitting. See the [release sequence](docs/sequences/rex-reviewer.md).

## Install

You need Git and Rex with Lua block plugins. Tested on macOS with Rex Server
and CLI `1.1.0-preview.4` (API 69). The syntax highlighter ships with the
plugin. No separate Lua installation, editor or agent extension is required.

1. Keep the checkout outside your dotfiles. Clone into Rex's data directory
   and link only the **`rex_reviewer/` module** beside Rex's `init.lua`.
   If you use a custom config, set `rex_dir` to the directory containing
   the file reported by `rex config check`.

   ```sh
   rex_dir="${XDG_CONFIG_HOME:-$HOME/.config}/rex"
   reviewer="${XDG_DATA_HOME:-$HOME/.local/share}/rex/plugins/rex-reviewer"
   git clone https://github.com/germsvel/rex-reviewer.git "$reviewer"
   mkdir -p "$rex_dir" && ln -s "$reviewer/rex_reviewer" "$rex_dir/"
   ```

   If you already have a checkout, set `reviewer` to its absolute path
   and skip the clone. Recreate the symlink on each machine rather than
   committing its machine-specific target to your dotfiles.

2. Add this to `$rex_dir/init.lua` (create the file if missing). Keep any
   existing settings. Don't load `dev.lua` or start a second server.

   ```lua
   require("rex_reviewer").setup {
     key = "ctrl+shift+r", -- optional toggle
     -- ask_key = "a",    -- opt in to immediate question submission
   }
   ```

3. On the machine running that server, check and reload the config:

   ```sh
   rex config check && rex config reload
   ```

## Launch

In a Rex terminal inside a Git worktree, run **`rex do open_review`**.
This opens the reviewer on the right or focuses the existing one. Press
`q` to hide it. Repeat the command to resume. With the example binding,
`Ctrl+Shift+R` toggles it. In the command palette, look for **Open Worktree
Reviewer** or **Toggle Review Changes**.

**Using Add Remote Host on Mac?** [Rex loads desktop actions from its
bundled server](https://www.superlogical.com/rex/docs/reference/lua#where-lua-runs),
even for a remote session. Install on the Mac **and** the session server
for desktop shortcuts and the palette. This also applies to a second local
server connected by Unix socket. Installing only on the session server is
enough for `rex do open_review` in that session.

If the CLI works but the shortcut or palette is missing, run `rex actions`
and `rex keymap` from a local terminal targeting the Mac's bundled server,
not the remote session. Check for `open_review` and the binding to
`review_changes`. Check the app's shortcut settings for overrides too.

To update, run `git -C "$reviewer" pull --ff-only` using the checkout path
from step 1, then `rex config reload`. For module-only changes, run
`rex do -e 'return rex.plugin.restart("dev.rexreviewer")'` in a Rex terminal.
To uninstall, close reviewers with `Shift+Q`, remove the setup call, reload,
then remove only the `$rex_dir/rex_reviewer` symlink.

## Keys

| Key | Action |
| --- | --- |
| `Ctrl+Shift+R` | Toggle the reviewer with the example `key` setting |
| `j` / `k`, arrows, Page Up / Down | Move through files or diff lines |
| Enter or Tab | Switch between files and diff (one at a time below 62 columns) |
| `h` / `l` or left / right | Pan long lines; `0` resets the pan |
| `gg` / `G` | First / last row; `12G` jumps to the 12th displayed row |
| `Ctrl+D` / `Ctrl+U` | Move half a page down / up |
| `]c` / `[c` | Next / previous block of changed lines in the diff |
| `/`, `n` / `N` | Search this view, then next / previous matching row |
| `y` | Copy a code line or visual selection without diff markers |
| `u` | Review uncommitted changes |
| `b` | Review the whole branch; press again to return to local edits |
| `m` | Browse commits; Enter reviews one, `v` starts an inclusive range |
| `Shift+B` | Set the base branch; submit an empty field for automatic detection |
| `f` | Toggle between a numbered patch line and full source |
| `i` | Edit the current worktree line in a floating terminal |
| `v` | Start or clear a line selection in the diff; extend with `j` / `k` |
| `c` | Comment on the current line or selection; Enter saves, Esc cancels |
| `p` | Open or close pending comments across files |
| `j` / `k`, `e`, `dd` in pending | Choose, edit, or delete a comment (Esc cancels deletion) |
| `y` / `Y` in pending | Copy one comment / all comments via Rex |
| `s` | Paste pending comments without submitting |
| `a` (opt-in) | Ask about the selected code and **submit** the question |
| `j` / `k`, Enter in the picker | Choose an agent and paste feedback (`s`) or submit a question (`a`); Esc cancels |
| Esc | Clear the selection or leave pending comments |
| `r` | Refresh now and reload saved comments |
| `q` / `Shift+Q` | Hide this reviewer / close it and forget its position |

Counts work with motions and yank: `10j`, `2]c`, `3n`, `4y`. Esc cancels
a partial command. Diff rows include hunk headers. Yank stays within one
hunk and includes both removed and added lines if selected.

Search is literal and case-sensitive. It wraps within the focused file list,
diff, source file, pending comments or loaded commit history. It never searches
other files' contents. Each view remembers its own query for `n` and `N`.

The bundled [Lite XL tokenizer](rex_reviewer/vendor/xlcore/README.md) runs in
Lua, with no external highlighter. Unknown languages and expensive lines fall
back to plain text. Matching uses byte offsets; nested HEEx is partial. Binary
files, nested repositories, files over 1 MiB and patches over 20,000 lines
show a notice instead of a text diff.

## Branch review

Press `b` to compare the current worktree to the common ancestor of HEAD
and the base branch. You see committed work plus local changes, not changes
made only on the base branch. Press `b` again for just uncommitted changes.
Both views share pending comments.

Automatic detection prefers the default branch recorded by `origin/HEAD`,
then a sole other remote default, then `origin/main`, `main`, `origin/master`
or `master`. The reviewer doesn't fetch. Use `Shift+B` to enter a local or
remote-tracking branch such as `release` or `upstream/trunk`. The override
stays in this view across toggles. Press `r` after a commit or fetch to
recompute the comparison.

## Commit review

Press `m` for the current branch's first-parent history, newest first. Use
`j/k` or Page Up / Down, then Enter to review one commit. For a range, press
`v` at one end, move to the other end, then press Enter. Esc cancels.

The diff runs from the oldest selected commit's first parent to the newest
selected commit. Both endpoints are included. A merge shows what it added
relative to its first parent. The initial commit compares against an empty
tree. Local edits and untracked files are excluded.

Press `r` in the picker for new commits. In the diff, `r` keeps the selected
commits fixed. Historical comments include their revision labels in pending
feedback, copied text and agent pastes.

## Resume a review

Run **`rex do open_review`** from a worktree terminal to open, resume or
focus its reviewer. Repeating the command never hides it. Use this command
when asking an agent to open the reviewer.

`rex do review_changes` and the shortcut are toggles: they hide a reviewer
visible in this tab. Both commands focus a reviewer in another tab. A new or
hidden reviewer opens to the right of the invoking terminal, even if you
hid it in a different tab. Hidden reviewers pause Git polling and reload
pending comments on resume. Different worktrees keep separate reviewers.

Avoid `rex block new`. It skips configured editor and agent settings.
A new split for the same absolute root redirects to the existing reviewer
and closes itself, so the ID returned by `block new` may be temporary.
Use `rex do open_review --json` for the actual ID. If an older session
already has duplicates, the actions prefer a visible reviewer and leave the
other blocks intact. Reviewers without an editor setting use the environment.

Rex saves the comparison, file, line, horizontal scroll, full-source position
and pending-list position with the block. On restart it reads Git and drafts
again, rather than restoring a saved patch. A missing base or commit falls
back to uncommitted changes with a notice. Agent pickers, temporary jumps
and unfinished commands aren't restored from disk.

`Shift+Q` closes the block instead of hiding it. The next view starts fresh,
but the worktree's drafts survive. Use this when the reviewer is the only
pane in a tab; hiding the last pane would also close the tab.

## Full source

Press `f` on a numbered line to read beyond the hunk. Added and context
lines open the worktree, or the selected commit's version for historical
reviews. Deleted lines open the original version, even for a deleted file.
The header identifies the version. Search, yank, and comment on any line
or range, including unchanged code outside the patch.

Press `f` again to follow the cursor back to the patch. If Git omitted that
line, the reviewer picks the nearest visible line on the same side. Use
`Ctrl+O` to return to your original position instead. An existing visual
selection in the patch is preserved on either return.

## Edit and return

Press `i` on a numbered worktree line in a diff or full source. The reviewer
checks that the text still matches on disk before opening the editor. If it
changed, refresh with `r` and choose the line again. Commit snapshots, deleted
lines and original-file views are read-only.

The editor runs in a floating Rex terminal. Save and quit to return; the
reviewer picks up changes on its normal two-second refresh. If you moved to
another pane, quitting won't pull focus back. Pressing `i` again while the
editor is open in this tab refocuses it rather than launching another one.
If the command fails immediately, Rex keeps the terminal open to show the
error. Close that terminal with Rex's normal pane controls.

`i` uses the explicit `editor` setting first, then the first nonblank
`$VISUAL` or `$EDITOR` in the terminal's interactive shell, then `vi`.
Environment values are split on whitespace without evaluating shell
expressions and receive `+LINE -- FILE`.
For paths containing spaces or a different argument format, set `editor`
explicitly:

```lua
require("rex_reviewer").setup {
  key = "ctrl+shift+r",
  editor = { "nvim", "+{line}", "--", "{file}" },
}
```

Use a list of arguments, not a shell command. Both placeholders are required:
`{line}` is one-based and `{file}` is the absolute worktree path. For Helix,
use `{ "hx", "{file}:{line}" }`.
Close the reviewer with `Shift+Q` and reopen after reloading a changed config.

## Show code from an agent

When asked to show code in the reviewer, run this from the agent's Rex
terminal in the same worktree. No reviewer ID or agent extension is needed.

```sh
rex do show_code path=rex_reviewer/git.lua line=23 end_line=28 explanation='How the base is chosen'
```

Use a path relative to the worktree root, even from a subdirectory. Lines
are one-based and inclusive; omit `end_line` for one line. This shows live
source even during a historical review. It doesn't take focus or switch
tabs. Add `--json` for the target block ID and `other_tab` flag. If there's
no open reviewer, ask the user to run `rex do open_review`. Only run it
yourself when explicitly asked to open the reviewer: it changes focus.

Discover the action with `rex actions --json` and inspect the arguments with
`rex api describe dev.rexreviewer.show`. For explicit targeting, use
`rex block ls`, look for a **placed** `dev.rexreviewer.changes` block and
verify its worktree before calling it:

```sh
rex block call -b REVIEW_ID identity
rex block call -b REVIEW_ID show '{"path":"rex_reviewer/git.lua","line":23,"end_line":28}'
```

Only tracked or non-ignored worktree files are eligible. Symlinks, binary
files, files over 1 MiB and files over 20,000 lines are refused.

Add an optional `"explanation":"Why this matters"` (up to 500 bytes) to show
a note below the highlighted range. Press `x` to clear both without leaving
the file. Refreshing or navigating away also clears them. They're not drafts
and never get copied or sent with feedback.

Use `j/k`, `v`, `c` or `r` as in the diff. `Ctrl+O` retraces up to 20 previous
locations, then returns to the original diff and selection. Esc also goes
back when there's no selection. A failed jump leaves the view intact.

## Automatic refresh

Every two seconds, the reviewer checks uncommitted and branch changes or
the open worktree source. Commit and range diffs remain pinned. It keeps the
selected file and horizontal scroll where possible, following the nearest
matching line or falling back to the same line number. Automatic updates wait
while you're selecting text, answering a prompt or choosing an agent.

## Pending comments

In a diff, select numbered lines within one hunk. A `*` in the gutter marks a comment's
first line. Deletions use old line numbers; replacements include both sides.
Comments keep the original snippet and location even if the diff changes.
They are not automatically relocated. If the original lines no longer match,
`p` shows `[stale]` and the marker disappears. Restoring the code clears the
warning. Historical comments stay tied to their selected commits. Stale
comments still copy and send with their original snippets; check the warning
in the agent picker before sending. Copying does not clear comments.

Drafts are plain text JSON, including code snippets, in `rex-reviewer.json`
under `git rev-parse --absolute-git-dir`. This keeps them out of the diff and
separate for linked worktrees. Saving uses `mktemp` and an atomic rename.
Closing the pane or switching branches keeps drafts; removing the worktree's
Git metadata removes them. Drafts don't sync live across views. Reopen pending comments or
press `r` to reload another view's edits.

## Sending feedback

Press `s` in the diff or pending list. Check the pane label, short block ID
and status, then press Enter to paste. **Enter in the picker does not submit
the agent's prompt.** Review the text in the agent pane and submit it yourself.
Use `r` in the picker to refresh the list.

The picker looks for local terminals in this Rex session and Git worktree.
It requires a single Rex program-status record whose owner matches the
foreground process. It recognizes matching Pi, Claude, Codex, Gemini and
OpenCode names or scripts. When Rex reports Node without a script, the
foreground process title (`argv0`) must exactly match the reported agent.
A normal checkout works just like a linked worktree. Agents without
status reporting or identifiable launchers may not appear. Names are not
authentication: use this only with trusted local panes.

Delivery rechecks the process, status and worktree, and requires `idle` or
`done` with bracketed paste enabled. Rex cannot check those conditions and
write atomically. The batch uses one line with quoted diff snippets and
escaped line breaks, so a mode switch cannot turn newlines into Return.
The pending list clears only after Rex acknowledges the bracketed write.
That confirms queuing, not that the agent read it. If the result is uncertain,
check the destination before retrying. `p` then `Y` copies the multiline
version for manual use.

## Asking a question immediately

Set `ask_key = "a"` in `setup` to enable this, as in the development
sandbox. There is no default binding. Press `a` on a numbered line or visual selection and type
your question first. Esc cancels.

- **One matching agent:** Enter submits directly if the agent is ready.
- **Several matching agents:** Enter opens the picker. Choose with `j/k`
  and press Enter to submit. Refreshing with `r` never submits.
- **No matching agent:** nothing is sent.

A successful submission focuses the agent pane. It includes the question,
location and selected code, never pending comments or temporary explanations.
It doesn't clear the pending list. Use only with a trusted agent and an
**empty input prompt**.

Rex cannot verify that the agent's prompt is empty. If another message is
already typed or pasted there, submitting will include it. Use `s` instead
when you want to inspect feedback before submitting it.

## Run a separate development server

Tested with Rex Server and CLI `1.1.0-preview.4` (API 69), Rex for Mac `1.0.2`.
Run from the checkout root on macOS. The config, state and socket are separate
from your everyday server. This is **not** a filesystem sandbox: the server
runs as your user. Keep the socket local; no TCP listener is needed.

```sh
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
does not install shortcuts in the Mac app (see [Launch](#launch)).

Run `dev do -s reviewer-sandbox ./test.lua` from the checkout to exercise Git,
patch parsing, highlighting, comments and simulated delivery in temporary
worktrees. No agent receives input from the test. The test removes
its fixture after running. When upgrading from an older block schema, close
the old reviewer before reloading the config: Rex keeps the old method list
on existing panes. For module-only edits, restart the plugin:

```sh
dev do -s reviewer-sandbox -e 'return rex.plugin.restart("dev.rexreviewer")'
```

## Legacy prototype only

The original `probe.lua` sandbox compares `reviewer.lua` with `346fa89`.
The following notes apply **only** to that prototype, not to `dev.lua`.
Use a separate socket and state directory with `--config "$PWD/probe.lua"`.
See [experiments A–D](EXPERIMENTS.md) for disposable feedback receivers.

```sh
dev block types
dev block ls -s reviewer-sandbox
# Replace SHELL_ID with the sandbox shell's ID from the listing.
dev block new dev.rexreviewer.review -s reviewer-sandbox -b SHELL_ID
```

### Prototype smoke test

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

### Prototype API notes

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
