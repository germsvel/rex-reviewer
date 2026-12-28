# rex-reviewer

Review Git changes in [Rex](https://www.superlogical.com/rex) alongside the
coding agent that made them. Read a diff, leave comments across files, then
paste the whole review into the agent’s prompt **without submitting it**.

![A Rex split showing three changed files and a syntax-highlighted Elixir diff. An asterisk marks a pending comment on line 6.](docs/review.svg)

The reviewer follows edits as you work. Switch from a patch to the full file,
ask an agent to show you a line, then jump back to where you were. You can
also review without an agent and copy your comments to the clipboard.

## Install

You need Git and a version of Rex that supports Lua block plugins. Tested on
macOS with Rex Server and CLI `1.1.0-preview.4` (API 69). The plugin runs in
Rex’s Lua runtime and includes its own syntax highlighter.

1. Clone outside your dotfiles and link the `rex_reviewer` module beside
   Rex’s `init.lua`. If you use a custom config, set `rex_dir` to the
   directory containing the file reported by `rex config check`.

   ```sh
   rex_dir="${XDG_CONFIG_HOME:-$HOME/.config}/rex"
   reviewer="${XDG_DATA_HOME:-$HOME/.local/share}/rex/plugins/rex-reviewer"
   git clone https://github.com/germsvel/rex-reviewer.git "$reviewer"
   mkdir -p "$rex_dir" && ln -s "$reviewer/rex_reviewer" "$rex_dir/"
   ```

   Already have a checkout? Set `reviewer` to its absolute path and skip the
   clone. Recreate the symlink on each machine instead of committing it to
   your dotfiles.

2. Add this to `$rex_dir/init.lua`, keeping your existing settings:

   ```lua
   require("rex_reviewer").setup {
     key = "ctrl+shift+r", -- optional toggle
     -- ask_key = "a",    -- opt in to submitting questions immediately
   }
   ```

3. Check and reload the config on the machine running Rex Server:

   ```sh
   rex config check && rex config reload
   ```

Using **Add Remote Host** on Mac? The CLI needs the plugin on the session
server. For shortcuts and palette actions, [install it on the Mac too](docs/guide.md#launch).
See also [update and uninstall instructions](docs/guide.md#update-or-uninstall).

## Your first review

From a Rex terminal in a Git worktree, run:

```sh
rex do open_review
```

The reviewer opens on the right. It starts with uncommitted changes. Press
`b` to review the branch or `m` to pick a commit or range. On a clean
checkout, try `m` followed by Enter to read the latest commit.

1. **Read.** Pick a file with `j` / `k` and press Enter. Jump between changes
   with `]c` / `[c`. Press `f` for the full file and `Ctrl+O` to jump back.
2. **Comment.** Press `c` on a line, or `v` then `j` to select a range and `c` to comment.
   In the example above, you might ask: “Should an order of exactly $50 ship
   free too?” Press Enter to save. The `*` marks your comment.
3. **Check your feedback.** Press `p` to see all pending comments. Use `e` to
   edit, `dd` to delete, or `Y` to copy the whole review.
4. **Hand it back.** Press `s`, choose a trusted agent in the same Rex session
   and worktree, and press Enter to paste. Inspect the prompt and submit it
   yourself. If the agent isn’t listed, [check how detection works](docs/guide.md#sending-feedback).

Press `q` to hide the reviewer. Run `rex do open_review` again to resume,
even from another tab. Drafts and code snippets stay in the worktree’s Git
metadata until deleted or successfully pasted. If the underlying code changes,
the reviewer flags stale comments and keeps the original snippet.

## Work with an agent

**Ask the agent to show you code.** For example, “Show me where we decide
whether shipping is free, in the reviewer.” An agent in the same worktree
can run this from its Rex terminal while you keep typing:

```sh
rex do show_code path=lib/shipping.ex line=6 end_line=7 explanation='The threshold excludes exactly $50.'
```

The reviewer highlights the lines without taking focus. Press `x` to clear
the note or `Ctrl+O` to go back. No agent-specific extension is required.

**Ask about a selection.** If you enabled `ask_key`, press `a` and type a
question. Unlike `s`, **this submits immediately** to a lone matching agent
or lets you choose among several. Check that the agent’s prompt is empty
first. Your pending comments stay separate.

## Learn more

- [Reviewer guide](docs/guide.md) — all keys, comparisons, editor configuration, agent delivery and troubleshooting.
- [Contributing](CONTRIBUTING.md) — run an isolated development server and the test suite.
- [Design decisions](DESIGN.md) and [future ideas](docs/ideas.md) — including last-turn review and changes since your last review.

## Credits and license

Inspired by [herdr-reviewr](https://github.com/persiyanov/herdr-reviewr).

rex-reviewer is [MIT licensed](LICENSE). The bundled [Lite language definitions](rex_reviewer/vendor/lite/README.md),
[Lite XL plugins](rex_reviewer/vendor/xl/README.md) and [Lite XL tokenizer](rex_reviewer/vendor/xlcore/README.md)
retain their original MIT notices.
