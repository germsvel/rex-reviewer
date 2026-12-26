local git = require "rex_reviewer.git"
local patch = require "rex_reviewer.patch"
local view = require "rex_reviewer.view"

local function load_file(self)
  local c = self.cache
  local file = c.files[c.index]
  c.rows, c.cursor, c.offset, c.message = {}, 1, 0, "Loading…"
  local ok, diff, source = pcall(git.patch, self.options.root, c.base, file)
  if file ~= c.files[c.index] then return end
  if not ok or not diff then
    c.message = ok and source or tostring(diff)
    self:redraw()
    return
  end
  local rows = patch.parse(diff)
  c.rows, c.message = rows, nil
  local step = patch.colorize(file.path, rows, source)
  local function paint()
    if c.rows ~= rows then return end
    if step() then self:after(0.01, paint) end
    self:redraw()
  end
  paint()
end

local function refresh(self)
  local c = self.cache
  if c.refreshing then return end
  c.refreshing = true
  local previous = c.files and c.files[c.index]
  local ok, result = pcall(git.changes, self.options.root)
  c.refreshing = false
  c.files, c.rows, c.index, c.cursor, c.offset = {}, {}, 1, 1, 0
  if not ok then c.message = tostring(result); self:redraw(); return end
  c.files, c.base = result.files, result.base
  if #c.files == 0 then
    c.message = "No uncommitted changes"
    c.focus = "files"
    self:redraw()
    return
  end
  for i, file in ipairs(c.files) do
    if previous and file.path == previous.path then c.index = i end
  end
  load_file(self)
end

local function move(self, delta)
  local c = self.cache
  if c.refreshing or not c.files or #c.files == 0 then return end
  if c.focus == "files" then
    local index = math.max(1, math.min(#c.files, c.index + delta))
    if index ~= c.index then
      c.index = index
      load_file(self)
    end
  else
    c.cursor = math.max(1, math.min(#c.rows, c.cursor + delta))
  end
end

local function switch(self)
  local c = self.cache
  if c.files and #c.files > 0 then c.focus = c.focus == "files" and "diff" or "files" end
end

local function scroll(self, delta)
  local c = self.cache
  if c.focus == "diff" then c.offset = math.max(0, c.offset + delta) end
end

rex.block_type {
  name = "dev.rexreviewer.changes",
  title = "Uncommitted Changes",
  methods = {
    down = { title = "Move Down", keys = { "j", "down" }, repeats = true, run = function(self) move(self, 1) end },
    up = { title = "Move Up", keys = { "k", "up" }, repeats = true, run = function(self) move(self, -1) end },
    page_down = { title = "Page Down", keys = "pagedown", run = function(self) move(self, self.cache.page) end },
    page_up = { title = "Page Up", keys = "pageup", run = function(self) move(self, -self.cache.page) end },
    left = { title = "Scroll Left", keys = { "h", "left" }, run = function(self) scroll(self, -8) end },
    right = { title = "Scroll Right", keys = { "l", "right" }, run = function(self) scroll(self, 8) end },
    switch = { title = "Switch Files / Diff", keys = { "tab", "enter" }, run = switch },
    refresh = { title = "Refresh Changes", keys = "r", run = refresh },
    close = { title = "Close Reviewer", keys = "q", run = function(self) self:close() end },
  },
  draw = function(self, frame)
    local c = self.cache
    if not c.focus then
      c.focus, c.message = "files", "Loading…"
      self:after(0, refresh)
    end
    c.page = math.max(1, frame.height - 3)
    view.draw(c, frame)
  end,
}
