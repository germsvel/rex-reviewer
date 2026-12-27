local placement = {}
local creator = "dev.rexreviewer"
local terminal = "com.superlogical.terminal"

-- Desktop shortcuts and palette actions start on the app's bundled server.
-- Run Git and use the editor/agent settings on the session's server instead.
function placement.on_session(name, run, request)
  return function(ctx, args)
    if not ctx.server then return run(ctx, args) end
    local reply, err = request("client.action", {
      action = name, session_id = ctx.session_id, block_id = ctx.block_id, args = args,
    })
    assert(reply, "Reviewer on " .. ctx.server .. ": " .. tostring(err))
    return reply.result
  end
end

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
function placement.find(blocks, anchor, root, identify, before)
  local placed, hidden
  for _, block in ipairs(blocks) do
    if block.creator_name == creator and block.host_id == anchor.host_id
        and (not before or block.block_id < before) then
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

local function locate(id)
  local blocks = assert(rex.session.list_blocks {}).blocks
  for _, block in ipairs(blocks) do
    if block.block_id == id then return block, blocks end
  end
end

local function lookup(ctx)
  local anchor, blocks = locate(ctx.block_id)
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
  assert(view and view.window_id, "No open reviewer for " .. root .. " · ask the user to run rex do open_review")
  local result = call(view.block_id, "show", args)
  result.block_id = view.block_id
  result.other_tab = view.window_id ~= anchor.window_id
  return result
end

-- Rex names the layout axis, not the divider.
local direction = "horizontal"

local function reuse(anchor, view, focus)
  if not view.window_id then
    local moved, failure = rex.session.move_block {
      block_id = view.block_id, anchor_block_id = anchor.block_id, direction = direction, side = "after",
    }
    assert(moved, tostring(failure))
    call(view.block_id, "resume")
  end
  if focus then assert(rex.session.focus_block { block_id = view.block_id }) end
  return { block_ids = { view.block_id } }
end

-- Rex runs create on restore too. Never consolidate existing reviews on
-- reload. A fresh split can yield only to an older block, never to itself.
local function redirect(self)
  local anchor, blocks = locate(self.id)
  if not anchor or not anchor.window_id then return end
  local view = placement.find(blocks, anchor, self.options.root, call, self.id)
  if not view then return end
  local session = assert(rex.session.view {})
  local focused = false
  for _, window in ipairs(session.windows) do
    if window.window_id == session.active_window_id then focused = window.focused_block_id == self.id end
  end
  reuse(anchor, view, focused)
  self:close()
end

function placement.created(self)
  if self.state.initialized then return end
  self.state.initialized = true
  if self.state.bookmark or self.state.hidden_in then return end
  self:after(0, redirect)
end

function placement.open(ctx, agents, editor, toggle)
  local anchor, view, root = lookup(ctx)
  if anchor.creator_name == creator then view = anchor end
  if view then
    if toggle and view.window_id == anchor.window_id then return call(view.block_id, "hide") end
    return reuse(anchor, view, true)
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
