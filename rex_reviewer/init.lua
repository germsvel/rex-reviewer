local placement = require "rex_reviewer.placement"

local function setup(options)
  rex.plugin { name = "dev.rexreviewer", module = "rex_reviewer.block" }
  rex.action {
    name = "review_changes", title = "Toggle Review Changes",
    run = function(ctx) return placement.toggle(ctx, options and options.agents) end,
  }
  if options and options.key then rex.bind(options.key, "review_changes") end
  if options and options.ask_key then rex.bind(options.ask_key, "dev.rexreviewer.ask") end
end

return { setup = setup }
