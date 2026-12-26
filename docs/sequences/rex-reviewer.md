# Sequencing: Rex Reviewer

Numbers give shipping order. Arrows show dependencies, not every step in the sequence.

```mermaid
flowchart LR
  S1["1. Review uncommitted changes"]
  S2["2. Comment on code"]
  S3["3. Send feedback"]
  S4["4. Review the branch"]
  S5["5. Review the last turn"]
  S6["6. Show code from an agent"]
  S7["7. Explain code in context"]
  S8["8. Ask about a selection"]
  S9["9. Refresh automatically"]
  S10["10. Navigate like Vim"]
  S11["11. Explore the full source"]
  S12["12. Resume a review"]
  S13["13. Edit and return"]
  S14["14. Find files and code"]
  S15["15. Review commits"]
  S16["16. Review what changed since"]
  S1 --> S2
  S2 --> S3
  S1 --> S4
  S3 --> S5
  S1 --> S6
  S6 --> S7
  S3 --> S8
  S6 --> S8
  S2 --> S9
  S2 --> S10
  S6 --> S11
  S10 --> S11
  S9 --> S12
  S11 --> S13
  S11 --> S14
  S4 --> S15
  S9 --> S16
  S12 --> S16
```

## Milestone 1 — Review and send feedback

### Slice 1 — Review uncommitted changes

Open a focused reviewer from the invoking terminal, browse changed files on the left, and read unified, syntax-highlighted diffs with basic navigation and manual refresh.

Builds on: nothing — ships first

### Slice 2 — Comment on code

Select lines or ranges across files and add, edit, delete, or copy pending comments.

Builds on: Slice 1

### Slice 3 — Send feedback

Choose an agent working in the same worktree and paste the batch without submitting it, retaining drafts if delivery fails.

Builds on: Slice 2

### Slice 4 — Review the branch

Switch between uncommitted and branch changes with automatic base detection and a manual override.

Builds on: Slice 1

### Slice 5 — Review the last turn

Choose an agent and inspect worktree changes since its latest turn began without requiring a commit or continuous UI refresh.

Builds on: Slice 3

## Milestone 2 — Native agent collaboration

### Slice 6 — Show code from an agent

Let an agent open a file at a specific line range without stealing focus, with history to return to the previous location.

Builds on: Slice 1

### Slice 7 — Explain code in context

Let an agent highlight code and attach a temporary explanation distinct from pending review comments.

Builds on: Slice 6

### Slice 8 — Ask about a selection

Use an optional shortcut to submit a question about selected code and focus the agent without sending pending comments.

Builds on: Slice 3, Slice 6

## Milestone 3 — Make daily reviews comfortable

### Slice 9 — Refresh automatically

Follow edits while keeping the reader’s place and marking comments stale when the underlying code changes.

Builds on: Slice 2

### Slice 10 — Navigate like Vim

Add motions, numeric prefixes, local search, change navigation and yanking so reading stays keyboard-driven.

Builds on: Slice 2

### Slice 11 — Explore the full source

Toggle between patch and source at the same location, inspect surrounding code and comment on unchanged lines.

Builds on: Slice 6, Slice 10

### Slice 12 — Resume a review

Toggle the reviewer and restore worktree review state, including pending comments, after reopening.

Builds on: Slice 9

### Slice 13 — Edit and return

Open the configured editor at the current file and line, then return to the updated reviewer.

Builds on: Slice 11

## Milestone 4 — Complete the review experience

### Slice 14 — Find files and code

Browse files, fuzzy-find by name and search the worktree to investigate related code.

Builds on: Slice 11

### Slice 15 — Review commits

Select a commit or range and review its changes.

Builds on: Slice 4

### Slice 16 — Review what changed since

Mark files reviewed and inspect later changes separately from the full diff.

Builds on: Slice 9, Slice 12
