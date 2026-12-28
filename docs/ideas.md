# Future ideas

## Review features to consider after installation and distribution

- **Last-turn review:** What changed during the most recent agent turn?
  Show those edits even without a commit. Investigate how to capture a
  reliable starting point without requiring an agent-specific extension,
  especially when several agents share a worktree. See the
  [turn boundary experiments](experiments.md#l-what-starts-a-last-turn-review).
- **Changes since review** (formerly Slice 15): What changed since I last
  reviewed this file? Let the reviewer mark a file as reviewed, flag
  subsequent edits and show just those changes alongside the full diff.
  This comparison can span multiple turns and commits.

## A native Rex block for `/show-me`

Give Pi's existing `/show-me` skill a companion pane for diagrams, call trees and visual explanations. Keep it separate from the code reviewer: “show me how registration works” could draw the flow, while “show me the code” opens the actual source. Explore making a diagram node jump to the corresponding line in the reviewer, with a way back. Not part of the initial reviewer scope.
