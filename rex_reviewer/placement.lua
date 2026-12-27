local placement = {}
local creator = "dev.rexreviewer"
local terminal = "com.superlogical.terminal"

local function call(id, method)
  local result, err = rex.block.call(creator, method, { block_id = id })
  if not result and tostring(err):find("method not found", 1, true) then
    error("Close the older reviewer block and reopen it to enable toggling", 0)
  end
  assert(result, tostring(err))
  return result
end

-- A detached view belongs to the window it left, not the active window.
-- Prefer a visible match and never move a view out of another window.
function placement.find(blocks, anchor, root, identify)
  local hidden, orphan
  local windows = {}
  for _, block in ipairs(blocks) do
    if block.window_id then windows[block.window_id] = true end
  end
  for _, block in ipairs(blocks) do
    if block.creator_name == creator and block.host_id == anchor.host_id and
      (block.window_id == anchor.window_id or block.placement == "detached") then
      local info = identify(block.block_id, "identity")
      if info.root == root then
        if block.window_id == anchor.window_id then return block end
        if info.hidden_in == anchor.window_id then hidden = block end
        if info.hidden_in and not windows[info.hidden_in] then orphan = block end
      end
    end
  end
  return hidden or orphan
end

function placement.toggle(ctx, agents, editor)
  local blocks = assert(rex.session.list_blocks {}).blocks
  local anchor
  for _, block in ipairs(blocks) do
    if block.block_id == ctx.block_id then anchor = block end
  end
  assert(anchor and anchor.window_id, "Focus a local terminal or reviewer")
  if anchor.creator_name == creator then return call(ctx.block_id, "hide") end

  local args = { block_id = ctx.block_id }
  local process = rex.block.call(terminal, "process", args)
  local cwd = process and process.foreground and process.foreground.cwd
  assert(cwd, "Open the reviewer from a local terminal in a Git worktree")
  local result, err = rex.exec({ "git", "rev-parse", "--show-toplevel" }, { cwd = cwd, timeout = 5 })
  assert(result and result.ok, err or "No Git worktree at " .. cwd)
  local root = result.stdout:gsub("\n$", "")
  local view = placement.find(blocks, anchor, root, call)
  if view and view.window_id then return call(view.block_id, "hide") end

  local size = rex.block.call(terminal, "size", args)
  local wide = not size or size.columns * (size.cell_width_px or 8) >= size.rows * (size.cell_height_px or 16)
  local direction = wide and "horizontal" or "vertical"
  if view then
    local moved, failure = rex.session.move_block {
      block_id = view.block_id, anchor_block_id = ctx.block_id, direction = direction, side = "after",
    }
    assert(moved, tostring(failure))
    call(view.block_id, "resume")
    assert(rex.session.focus_block { block_id = view.block_id })
    return { block_ids = { view.block_id } }
  end
  local split, failure = rex.session.new_split {
    anchor_id = ctx.block_id, direction = direction, side = "after", focus = true,
    layout = rex.layout.block {
      flavor = "dev.rexreviewer.changes", label = "Review",
      options = { root = root, agents = agents, editor = editor },
    },
  }
  assert(split, tostring(failure))
  return split
end

return placement
