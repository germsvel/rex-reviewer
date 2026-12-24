-- Sandbox: review this file against the first prototype, even after committing.
local root = rex.fs.script_dir()
local file = "reviewer.lua"
local path = root .. "/" .. file
local accent = rex.tui.style { fg = "#8bd5ca", bold = true }
local added = rex.tui.style { fg = "#a6da95" }
local removed = rex.tui.style { fg = "#ed8796" }
local selected = rex.tui.style { bg = "#494d64", fg = "#ffffff" }

local function lines(text)
  local rows = {}
  for line in text:gmatch("([^\n]*)\n") do
    rows[#rows + 1] = line
  end
  return rows
end

local function refresh(self)
  local cache = self.cache
  local source, err = rex.fs.read(path)
  if not source then cache.notice = err; return end
  local result, failure = rex.exec({
    "git", "diff", "--no-ext-diff", "--no-textconv", "--no-color", "346fa89", "--", file,
  }, { cwd = root, timeout = 3 })
  if not result or not result.ok then
    cache.notice = failure or result.stderr
    return
  end

  cache.source = lines(source)
  cache.diff = lines(result.stdout)
  cache.locations = {}
  local line
  for i, row in ipairs(cache.diff) do
    local hunk = row:match("^@@ .- %+(%d+)")
    if hunk then
      line = tonumber(hunk)
    elseif line and (row:match("^%+") or row:match("^ ")) then
      cache.locations[i] = line
      line = line + 1
    end
  end
  cache.notice = nil
  cache.anchor = nil
  local list = cache.rows == "source" and cache.source or cache.diff
  cache.cursor = math.max(1, math.min(cache.cursor or 1, #list))
  cache.previous = math.min(cache.previous or 1, math.max(1, #cache.diff))
end

local activity = {}
rex.on("terminal.program_status_changed", function(ctx, event)
  local record = event.record
  if record and record.app == "review-probe" then
    local turn = activity[ctx.block_id] or {}
    if record.state == "working" and turn.status ~= "working" then
      turn.before = rex.fs.read(path)
      turn.changed = nil
    elseif record.state == "idle" and turn.before then
      local after = rex.fs.read(path)
      if after then turn.changed = turn.before ~= after end
      turn.before = nil
    end
    turn.status = record.state
    activity[ctx.block_id] = turn
  end
end)

local function watch(self)
  local c = self.cache
  local stat = rex.fs.stat(path)
  c.mtime = stat and stat.mtime
  refresh(self)
  if c.timer then return end
  c.timer = self:every(1, function()
    local current = rex.fs.stat(path)
    local modified = current and current.mtime
    if modified ~= c.mtime then
      c.mtime = modified
      refresh(self)
      self:redraw()
    end
  end)
end

local function rows(self)
  return self.cache[self.cache.rows or "diff"] or {}
end

local function move(self, by)
  local c = self.cache
  if c.targets then
    c.choice = math.max(1, math.min(#c.targets, c.choice + by))
    return
  end
  c.notice = nil
  c.cursor = math.max(1, math.min(#rows(self), (c.cursor or 1) + by))
end

local function toggle(self)
  local c = self.cache
  if not c.diff then refresh(self); return end
  c.anchor = nil
  if c.rows == "source" then
    c.rows, c.cursor = "diff", c.previous
  else
    c.previous = c.cursor
    c.rows, c.cursor = "source", c.locations[c.cursor] or 1
  end
end

local function range(c)
  local a = c.anchor or c.cursor
  return math.min(a, c.cursor), math.max(a, c.cursor)
end

local terminal = "com.superlogical.terminal"

local function receiver(id)
  local status = rex.block.call(terminal, "program_status", { block_id = id })
  if not status or #status.records ~= 1 then return end
  local record = status.records[1]
  if record.app == "review-probe" then return record end
end

local function comment(self)
  local c = self.cache
  if c.targets or not c.cursor then return end
  local first, last = range(c)
  local from, to = first, last
  if c.rows ~= "source" then
    from, to = c.locations[first], c.locations[last]
    if not from or not to or to - from ~= last - first then
      c.notice = "Select consecutive numbered lines"
      return
    end
  end
  local snippet = table.concat(c.source, "\n", from, to)
  local note = self:input { title = "Comment" }
  if not note or not note:match("%S") then return end
  self.state.draft = string.format("%s:%d-%d\n%s\n%s", file, from, to, snippet, note)
  c.notice = "Draft saved • s choose receiver"
end

local function choose(self)
  local c = self.cache
  if not self.state.draft then c.notice = "Use c to comment first"; return end
  local targets = {}
  for _, b in ipairs(rex.session.list_blocks{}.blocks) do
    if b.creator_name == terminal then
      local record = receiver(b.block_id)
      if record then
        targets[#targets + 1] = { id = b.block_id, label = b.label, status = record.state, event = activity[b.block_id] }
      end
    end
  end
  if #targets == 0 then c.notice = "No test receivers"; return end
  c.targets, c.choice = targets, 1
end

local function deliver(self)
  local c = self.cache
  if not c.targets then return end
  local target = c.targets[c.choice]
  c.targets = nil
  local record = receiver(target.id)
  local modes = record and rex.block.call(terminal, "modes", { block_id = target.id })
  local paste = false
  for _, mode in ipairs(modes and modes.modes or {}) do
    if mode.name == "bracketed_paste" then paste = mode.set end
  end
  if not paste or record.state ~= "idle" then
    c.notice = "Receiver unavailable or busy • draft kept"
    return
  end
  local result, err = rex.block.call(terminal, "input", {
    block_id = target.id, parts = { { paste = self.state.draft } },
  })
  if not result then c.notice = tostring(err); return end
  c.notice = "Pasted into " .. target.label
  self.state.draft = nil
end

local function draw(self, frame)
  local c = self.cache
  if c.targets then
    frame:print(1, 1, accent("Test receivers • j/k select • Enter paste • Esc cancel"))
    for i, target in ipairs(c.targets) do
      local label = target.label .. " / " .. target.status
      if target.event then
        label = label .. " (event: " .. target.event.status .. ")"
        if target.event.changed then label = label .. " • file changed" end
      end
      frame:print(1, i + 2, i == c.choice and selected("> " .. label) or "  " .. label)
    end
    return
  end
  local list = rows(self)
  local cursor = c.cursor or 1
  local draft = self.state.draft and "  • draft" or ""
  frame:print(1, 1, accent(string.format("%s  /  %s   %d of %d%s", file, c.rows or "diff", cursor, #list, draft)))
  if frame.height < 2 then return end
  local height = frame.height - 2
  local top = math.max(1, math.min(cursor - math.floor(height / 2), #list - height + 1))
  c.top, c.bottom = top, frame.height - 1
  for i = top, math.min(#list, top + height - 1) do
    local row = list[i]
    local number = c.rows == "source" and i or c.locations[i]
    local label = string.format("%s %4s  %s", i == cursor and ">" or " ", number or "", row)
    local first, last = range(c)
    if i >= first and i <= last then label = selected(label)
    elseif c.rows ~= "source" and row:match("^%+") then label = added(label)
    elseif c.rows ~= "source" and row:match("^%-") then label = removed(label)
    elseif row:match("^@@") then label = accent(label) end
    frame:print(1, i - top + 2, label)
  end
  frame:print(1, frame.height, c.notice or (c.diff and "j/k move  v range  f file  c comment  s send  r refresh  q quit" or "Press r to load the diff"))
end

rex.block_type {
  name = "dev.rexreviewer.review",
  title = "Reviewer",
  on = {
    mouse = function(self, ev)
      local c = self.cache
      if ev.button ~= "left" or not c.top or ev.y < 2 or ev.y > c.bottom then return end
      local index = c.top + ev.y - 2
      if index > #rows(self) then return end
      if ev.kind == "press" then
        c.cursor, c.anchor = index, nil
      elseif ev.kind == "drag" then
        c.anchor, c.cursor = c.anchor or c.cursor, index
      end
    end,
  },
  keys = {
    r = watch,
    c = comment,
    s = choose,
    enter = deliver,
    escape = function(self) self.cache.targets = nil end,
    j = function(self) move(self, 1) end,
    k = function(self) move(self, -1) end,
    v = function(self)
      local c = self.cache
      if c.anchor then c.anchor = nil else c.anchor = c.cursor end
    end,
    f = toggle,
    q = function(self) self:close() end,
  },
  draw = draw,
}
