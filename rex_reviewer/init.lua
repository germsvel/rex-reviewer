local placement = require "rex_reviewer.placement"
local editor = require "rex_reviewer.editor"

local function action(spec)
  spec.run = placement.on_session(spec.name, spec.run, rex.call)
  rex.action(spec)
end

local function setup(options)
  options = options or {}
  local command
  if options.editor ~= nil then command = editor.configure(options.editor) end
  rex.plugin { name = "dev.rexreviewer", module = "rex_reviewer.block" }
  action {
    name = "open_review", title = "Open Worktree Reviewer",
    description = "Open, resume or focus this worktree's reviewer. Safe to repeat. Use instead of block new.",
    run = function(ctx) return placement.open(ctx, options.agents, command) end,
  }
  action {
    name = "review_changes", title = "Toggle Review Changes",
    description = "Open, hide or focus the worktree reviewer. To show code without changing focus, use show_code instead.",
    run = function(ctx) return placement.open(ctx, options.agents, command, true) end,
  }
  action {
    name = "show_code", title = "Show Code in Worktree Reviewer",
    description = "Show live code in the calling terminal's open reviewer without changing focus. "
      .. "Example: rex do show_code path=src/app.lua line=12 end_line=15 explanation='Why this matters'",
    args = require "rex_reviewer.show_args",
    run = placement.show,
  }
  if options.key then rex.bind(options.key, "review_changes") end
  if options.ask_key then rex.bind(options.ask_key, "dev.rexreviewer.ask") end
end

return { setup = setup }
