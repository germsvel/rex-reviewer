local terminal = "com.superlogical.terminal"

local function open(ctx, agents)
  local args = { block_id = ctx.block_id }
  local process = rex.block.call(terminal, "process", args)
  local cwd = process and process.foreground and process.foreground.cwd
  assert(cwd, "Open the reviewer from a local terminal in a Git worktree")
  local result, err = rex.exec({ "git", "rev-parse", "--show-toplevel" }, { cwd = cwd, timeout = 5 })
  assert(result and result.ok, err or "No Git worktree at " .. cwd)
  local root = result.stdout:gsub("\n$", "")
  local size = rex.block.call(terminal, "size", args)
  local wide = not size or size.columns * (size.cell_width_px or 8) >= size.rows * (size.cell_height_px or 16)
  local split, failure = rex.session.new_split {
    anchor_id = ctx.block_id,
    direction = wide and "horizontal" or "vertical",
    side = "after",
    focus = true,
    layout = rex.layout.block {
      flavor = "dev.rexreviewer.changes",
      label = "Review",
      options = { root = root, agents = agents },
    },
  }
  assert(split, tostring(failure))
  return split
end

local function setup(options)
  rex.plugin { name = "dev.rexreviewer", module = "rex_reviewer.block" }
  rex.action {
    name = "review_changes", title = "Review Changes",
    run = function(ctx) return open(ctx, options and options.agents) end,
  }
  if options and options.key then rex.bind(options.key, "review_changes") end
  if options and options.ask_key then rex.bind(options.ask_key, "dev.rexreviewer.ask") end
end

return { setup = setup }
