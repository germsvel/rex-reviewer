local placement = require "rex_reviewer.placement"
local editor = require "rex_reviewer.editor"

local function setup(options)
  options = options or {}
  local command = editor.configure(options.editor)
  rex.plugin { name = "dev.rexreviewer", module = "rex_reviewer.block" }
  rex.action {
    name = "review_changes", title = "Toggle Review Changes",
    run = function(ctx) return placement.toggle(ctx, options.agents, command) end,
  }
  if options.key then rex.bind(options.key, "review_changes") end
  if options.ask_key then rex.bind(options.ask_key, "dev.rexreviewer.ask") end
end

return { setup = setup }
