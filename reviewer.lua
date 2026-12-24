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

local function rows(self)
  return self.cache[self.cache.rows or "diff"] or {}
end

local function move(self, by)
  local c = self.cache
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

local function draw(self, frame)
  local c = self.cache
  local list = rows(self)
  local cursor = c.cursor or 1
  frame:print(1, 1, accent(string.format("%s  /  %s   %d of %d", file, c.rows or "diff", cursor, #list)))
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
  frame:print(1, frame.height, c.notice or (c.diff and "j/k move   v range   f file/diff   r refresh   q quit" or "Press r to load the diff"))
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
    r = refresh,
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
