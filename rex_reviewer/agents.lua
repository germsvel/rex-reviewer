local git = require "rex_reviewer.git"
local agents = {}
local terminal = "com.superlogical.terminal"
local known = { pi = true, claude = true, codex = true, gemini = true, opencode = true }

-- OSC app names are self-reported. Also require a matching foreground program
-- and an owner supplied by Rex. Never accept a bare shell or interpreter.
local function matches(app, process, extra)
  if extra and extra[app] then
    return (process.script or process.path) == extra[app]
  end
  if not known[app] then return false end
  if process.name == app then return true end
  local script = process.script
  -- Node agents can set their process title (argv0), leaving Rex no script
  -- path. Never let that title override a conflicting script or a bare shell.
  if not script then return process.name == "node" and process.argv0 == app end
  local name = script:match("([^/]+)$")
  if name == app or name == app .. ".js" then return true end
  return app == "pi" and script:match("/pi%-coding%-agent/dist/cli%.js$") ~= nil
end

local function identify(block, extra, call)
  local args = { block_id = block.block_id }
  local status = call(terminal, "program_status", args)
  local records = status and status.records
  if not records or #records ~= 1 then return end
  local record = records[1]
  local owner = record.owner
  if not owner or not record.app then return end
  local info = call(terminal, "process", args)
  local proc = info and info.foreground
  if not proc or not proc.cwd or proc.pid ~= owner.pid or proc.name ~= owner.name then return end
  local app = record.app:lower()
  if not matches(app, proc, extra) then return end
  return {
    block_id = block.block_id, label = block.label or app, app = app,
    pid = proc.pid, name = proc.name, program = proc.script or proc.path,
    state = record.state, updated = record.updated_at, cwd = proc.cwd,
  }
end

function agents.list(path, extra, blocks, call)
  local targets = {}
  for _, block in ipairs(blocks) do
    if block.creator_name == terminal and not block.host and block.placement == "placed" then
      -- A pane can disappear or leave its repository while we enumerate it.
      local ok, target = pcall(function()
        local candidate = identify(block, extra, call)
        if candidate and git.draft_path(candidate.cwd) == path then return candidate end
      end)
      if ok and target then targets[#targets + 1] = target end
    end
  end
  table.sort(targets, function(a, b)
    if a.label == b.label then return a.block_id < b.block_id end
    return a.label < b.label
  end)
  return targets
end

function agents.deliver(target, path, extra, text, call, mode)
  -- Finish the Git subprocess before rechecking the live terminal.
  if git.draft_path(target.cwd) ~= path then return nil, "Agent worktree changed" end
  local now = identify(target, extra, call)
  if not now or now.cwd ~= target.cwd or now.pid ~= target.pid or now.name ~= target.name or now.app ~= target.app
      or now.program ~= target.program or now.updated ~= target.updated then
    return nil, "Agent changed or unavailable"
  end
  if now.state ~= "idle" and now.state ~= "done" then return nil, "Agent not ready" end
  local result = call(terminal, "modes", { block_id = target.block_id })
  local bracketed = false
  for _, mode in ipairs(result and result.modes or {}) do
    if mode.name == "bracketed_paste" then bracketed = mode.set end
  end
  if not bracketed then return nil, "Bracketed paste unavailable" end
  -- Only an explicit question can add a submission key. Keep the text on
  -- one physical line even if the terminal changes modes during the call.
  assert(mode == "feedback" or mode == "question")
  assert(text ~= "" and not text:find("%c"))
  local parts = { { paste = text } }
  if mode == "question" then parts[2] = { key = "enter" } end
  local receipt = call(terminal, "input", { block_id = target.block_id, parts = parts })
  -- Two six-byte bracket markers and, for a question, one Return.
  local expected = #text + 12 + (mode == "question" and 1 or 0)
  if not receipt or receipt.bytes_written ~= expected then return nil, "Check agent: delivery uncertain" end
  return true
end

return agents
