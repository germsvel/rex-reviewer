-- Both the terminal action and direct block method expose this schema to Rex.
return {
  type = "object", additionalProperties = false, required = { "path", "line" },
  properties = {
    path = { type = "string", description = "File relative to the Git worktree root." },
    line = { type = "integer", minimum = 1, description = "First line, one-based." },
    end_line = { type = "integer", minimum = 1, description = "Last line, inclusive. Defaults to line." },
    explanation = { type = "string", description = "Temporary note, up to 500 bytes. Not saved as feedback." },
  },
}
