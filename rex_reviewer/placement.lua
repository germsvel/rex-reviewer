local placement = {}
local creator = "dev.rexreviewer"
local terminal = "com.superlogical.terminal"

local function call(id, method, args)
  local result, err = rex.block.call(creator, method, { block_id = id, args = args })
  if not result and tostring(err):find("method not found", 1, true) then
    error("Close the older reviewer block and reopen it to enable toggling", 0)
  end
  assert(result, tostring(err))
  return result
end

-- Older sessions can contain multiple views. Prefer the one in this tab,
-- then another placed reviewer, then the newest hidden one.
function placement.find(blocks, anchor, root, identify)
  local placed, hidden
  for _, block in ipairs(blocks) do
    if block.creator_name == creator and block.host_id == anchor.host_id then
      local info = identify(block.block_id, "identity")
      if info.root == root then
        if block.window_id == anchor.window_id then return block end
        if block.window_id then
          placed = block
        elseif not hidden or block.block_id > hidden.block_id then
          hidden = block
        end
      end
    end
  end
  return placed or hidden
end

local function lookup(ctx)
  local blocks = assert(rex.session.list_blocks {}).blocks
  local anchor
  for _, block in ipairs(blocks) do
    if block.block_id == ctx.block_id then anchor = block end
  end
  assert(anchor and anchor.window_id, "Focus a local terminal or reviewer")
  if anchor.creator_name == creator then return anchor end
  assert(anchor.creator_name == terminal and not anchor.host, "Run from a local worktree terminal")

  local args = { block_id = ctx.block_id }
  local process = rex.block.call(terminal, "process", args)
  local cwd = process and process.foreground and process.foreground.cwd
  assert(cwd, "Open the reviewer from a local terminal in a Git worktree")
  local result, err = rex.exec({ "git", "rev-parse", "--show-toplevel" }, { cwd = cwd, timeout = 5 })
  assert(result and result.ok, err or "No Git worktree at " .. cwd)
  local root = result.stdout:gsub("\n$", "")
  return anchor, placement.find(blocks, anchor, root, call), root
end

function placement.show(ctx, args)
  local anchor, view, root = lookup(ctx)
  assert(root, 'Run from the agent terminal with rex do -b "$REX_BLOCK" show_code')
  assert(view and view.window_id, "No open reviewer for " .. root .. " · ask the user to run rex do review_changes")
  local result = call(view.block_id, "show", args)
  result.block_id = view.block_id
  result.other_tab = view.window_id ~= anchor.window_id
  return result
end

function placement.toggle(ctx, agents, editor)
  local anchor, view, root = lookup(ctx)
  if anchor.creator_name == creator then return call(ctx.block_id, "hide") end
  if view and view.window_id then
    if view.window_id == anchor.window_id then return call(view.block_id, "hide") end
    assert(rex.session.focus_block { block_id = view.block_id })
    return { block_ids = { view.block_id } }
  end

  -- Rex names the layout axis, not the divider: horizontal puts us on the right.
  local direction = "horizontal"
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
