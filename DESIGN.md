# Rex Reviewer: product decisions

Help someone steer a feature from implementation through PR revisions. They
review mostly when work finishes, sometimes while it runs, and may edit the
code themselves. A coordinator, QA and review agents, and a server often share
one worktree. Several features can be active at once.

## Workspace

- The Git worktree owns the review, not the branch, agent, tab or Rex session.
  Resolve the invoking terminal's directory to its worktree root. Don't assume
  one repository per session or treat every terminal as a potential recipient.
- Open on demand using a configurable shortcut. Split the invoking pane in the
  natural direction (prefer Rex best fit) and focus the reviewer. It normally
  stays open alongside the agent. Auto-opening is optional and must not steal
  focus, especially during scripted setup.
- Aim for one reviewer per tab. If invoked from another tab for the same
  worktree, prefer another view over moving the existing one or switching tabs.
  Keep position, selection, layout and scope local to the view. Drafts should
  outlive the pane and belong to the worktree. Defer live synchronization.
- What to do with an already visible reviewer, or a tab containing two
  worktrees, still needs a usability test. Never silently retarget drafts.

## Read, discuss, revise

- Start with Git boundaries: uncommitted, branch, and commit or range diffs.
  Defer last-turn review until daily use shows a need. Don't require a Pi or
  other agent-specific extension. A review can span many turns and commits.
  Tracking reviewed content and changes since review is a later goal.
- Default to a unified diff and a left file navigator. Use native Rex rendering
  with familiar Vim motions and visual selections. `/` searches the current
  view, never the whole worktree. Give project search a separate action.
  Split diffs, language navigation and `gd` can wait.
- Switch from patch to full source at the same line and back. Hand actual edits
  to the user's editor at that location. Return to the refreshed review without
  accumulating panes. Neovim is welcome but not required.
- `c` comments on the selection. `s` sends accumulated feedback to a chosen
  agent as a paste, without submitting it. Keep drafts on failure. Allow an
  explicit choice even with a preferred coordinator. Consider `a` only if it
  stays simple: submit one question, focus the agent for conversation, and
  leave pending comments alone.
- An explicit request like “show me the code” should navigate immediately,
  without a confirmation dialog. Let agents point to a range and attach a
  temporary explanation distinct from user comments. Preserve a way back.
  Don't let unrelated background work hijack the view. Guided tours and
  imported agent findings are later possibilities. See [IDEAS.md](IDEAS.md).

## Syntax highlighting

Ship syntax highlighting in Slice 1 using the Lite XL tokenizer adapted to
Rex's Lua runtime. Bundle compatible Lite and Lite XL definitions so users
need no separate highlighting tool. XL's nested grammars let us highlight
Elixir inside HEEx, including templates inside Elixir source.

Tokenize each side of a patch independently. Keep token spans separate from
Rex styles so the renderer can layer diff backgrounds and selections over
syntax colors. Fall back to plain text for unsupported languages. See
[experiment J](EXPERIMENTS.md#j-lite-xl-tokenizer-in-the-same-rex-runtime)
for the compatibility patch and remaining Unicode and regex limitations.

## Public plugin conventions

Separate actions from bindings. Prefer Rex shortcuts and palette integration,
with configurable defaults and no mandatory leader. Exact bindings beyond the
core review flow are provisional. Avoid dependencies on personal dotfiles or a
particular agent. The experiments in this checkout are disposable; see
[EXPERIMENTS.md](EXPERIMENTS.md) for what has actually been demonstrated.
