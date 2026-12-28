# Technical notes

These notes explain decisions that are easy to miss when changing the plugin.
Rex-specific observations are from macOS, Rex Server `1.1.0-preview.4` (API 69).
See the [reviewer guide](guide.md) for usage and [Contributing](../CONTRIBUTING.md)
for an isolated test setup.

## Rex lifecycle and placement

**Reloading config, restarting the plugin and reopening a block are different.**
`rex config reload` reloads actions and bindings. A change in a required Lua
module can leave the old code running. Check `dev.rexreviewer` in
`rex server status --json`: `update_pending: true` means the program changed
on disk. [Restart the plugin](guide.md#update-or-uninstall) to load it.
Recreate a block if its method schema changed: existing blocks can retain
old method metadata across restarts.

- On Mac, desktop actions run on the bundled server, even for a remote
  session. When `ctx.server` is set, [placement.lua](../rex_reviewer/placement.lua)
  forwards the action to the session server without forwarding the server
  selector again. Otherwise Git could run on the wrong machine.
- Rex calls a left/right split `horizontal`. Hidden blocks have no window ID.
  Match reviewers by host and worktree root across tabs, not by pane label.
- Rex validates block options and runs `create` on restore too. A new required
  option can break existing blocks. Default optional settings and keep duplicate
  detection from closing restored views. A new split may yield only to an older
  block so two simultaneous opens cannot close each other.
- `self.cache` is transient. [resume.lua](../rex_reviewer/resume.lua) saves
  coordinates in `self.state`, then rebuilds the view from Git. Drafts live
  separately in the worktree’s Git directory so they survive closing the block.
- The plugin process may not inherit `$VISUAL` or `$EDITOR`. Resolve them in
  the editor terminal’s interactive shell. Pass paths as arguments, never as
  shell source. Rex manages the floating layer and restores focus on exit.

## Highlighting and refresh

Rex’s file viewer can display source, but API 69 exposed no way to obtain
syntax tokens for arbitrary patch rows. The [Lite XL tokenizer](../rex_reviewer/vendor/xlcore/README.md)
lets the reviewer combine syntax colors with its own diff backgrounds,
comment markers and selections without starting an editor.

- Tokenize each side independently, including unchanged lines Git omits.
  A line inside a multiline string on one side may be code on the other.
  [patch.lua](../rex_reviewer/patch.lua) splits that work across callbacks;
  keep Git queries and tokenization out of `draw`.
- Grammars are executable Lua. Load only audited, bundled definitions, never
  grammars from the reviewed worktree. Rex lacks the upstream regex engine
  and rejects the tokenizer’s `goto`. Byte offsets are not display columns;
  use `rex.text.width` for layout. HEEx nesting uses delimiter rules, not a
  full parser. If lexical state becomes unreliable, fall back to plain text.
- Compare patch content, not just size or timestamps. Move the reading cursor
  with edits, but check drafts against their **original** positions and text.
  A staged deletion followed by recreation can appear as both a deletion and
  an untracked file. Check the path on disk before trusting the deletion.

## Agent discovery and delivery

An app label is self-reported. [agents.lua](../rex_reviewer/agents.lua)
checks the worktree and matches the status owner’s PID and name against the
foreground process. For example, Rex reported Pi as `node` with `argv0 = pi`
and no script. Only use that fallback for a recognized Node agent without a
script; never let a title override a conflicting script or identify a shell.

Recheck identity, readiness and bracketed paste immediately before writing.
Rex cannot check and write atomically or tell whether a prompt is empty.
Without bracketed paste, newlines can become Return keys. Keep the payload on
one physical line. Only explicit questions append Return.

A confirmed write is the payload’s byte length plus 12 bytes for the two paste
markers, plus one for a question. It means Rex queued the bytes, not that the
agent processed them. On an uncertain write, keep drafts and focus; never
retry automatically. After a confirmed paste, failure to focus the pane is
not a delivery failure. Test with [disposable receivers](../CONTRIBUTING.md#test-agent-delivery-manually).

## Last-turn review

This is an [open design question](ideas.md), not a supported comparison.
A useful baseline must precede the first edit. Rex status events can arrive
late, and a blocked agent can resume the same request. A worktree snapshot
also includes concurrent edits by people or other agents; it defines a time
window, not authorship.

Pi 1.11.0 illustrates why the boundary matters. Source inspection, not a live
hook test, showed that one request can span multiple model turns, retries and
continuations. The last turn may only summarize earlier edits.

- For a whole run, `before_agent_start` is awaited before the first model
  request. Retain that baseline through `agent_settled`, including aborts.
- For a delivered user message, `message_start` can catch queued follow-ups
  that do not trigger another `before_agent_start`. Enqueue time is not
  delivery time, and several messages can precede one response.

Neither is a universal agent interface. Before adopting a boundary, test
concurrent writers, dirty and untracked files, and missed or failed captures.
Never silently reuse an older baseline when a capture fails.
