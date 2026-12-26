local feedback = require "rex_reviewer.feedback"
local git = require "rex_reviewer.git"
local navigation = require "rex_reviewer.navigation"
local patch = require "rex_reviewer.patch"
local review = {}

local function colorize(self, path, rows, source)
  local step = patch.colorize(path, rows, source)
  local function paint()
    if self.cache.rows ~= rows then return end
    if step() then self:after(0.01, paint) end
    self:redraw()
  end
  paint()
end

local function display(self, file, text, source, keep_position)
  local c = self.cache
  if not keep_position then c.query = nil end
  if keep_position and text and c.patch == text then return end
  local rows = text and patch.parse(text) or {}
  if keep_position and #rows > 0 then
    c.cursor = patch.relocate(c.rows, c.cursor, rows)
  else
    c.cursor, c.offset = #rows > 1 and 2 or 1, 0
  end
  c.rows, c.patch, c.message = rows, text, nil
  if text then colorize(self, file.path, rows, source)
  else c.message = source end
end

function review.file(self, index)
  local c = self.cache
  local file = c.files[index]
  c.index, c.rows, c.patch, c.message = index, {}, nil, "Loading…"
  local ok, diff, source = pcall(git.patch, self.options.root, c.base, file)
  if file ~= c.files[c.index] then return end
  if not ok then diff, source = nil, tostring(diff) end
  display(self, file, diff, source, false)
  self:redraw()
end

local function read(root, scope, previous, index, cached)
  local result = git.changes(root, scope)
  if #result.files == 0 then return result end
  result.index = math.min(index or 1, #result.files)
  for i, file in ipairs(result.files) do
    if previous and file.path == previous.path then
      result.index = i
      result.same = true
      break
    end
  end
  local file = result.files[result.index]
  result.text, result.source = git.patch(root, result.base, file, result.same and cached)
  return result
end

local function paused(c)
  return c.picker or c.history or c.deleting or c.sending or c.prompting or (not c.pending and (c.source or c).anchor)
end

-- Read a complete comparison before replacing anything the user can see.
-- An automatic refresh never changes scope, reloads drafts, or closes a view.
function review.load(self, scope, automatic)
  local c = self.cache
  if c.refreshing or c.sending then return end
  c.refreshing = true
  if not automatic then feedback.reset(c) end
  local previous = c.files and c.files[c.index]
  local same_scope = scope == c.scope
  local ok, result = pcall(read, self.options.root, scope, previous, c.index, same_scope and c.patch)
  c.refreshing = false
  if automatic and (paused(c) or c.pending or c.source or (c.files and c.files[c.index] ~= previous)) then return end
  if not ok then
    if not c.files then c.message = tostring(result)
    elseif automatic then c.refresh_error = "Refresh failed: " .. tostring(result)
    else c.notice = tostring(result) end
    self:redraw()
    return
  end
  c.refresh_error = nil
  if not automatic or not c.files then
    feedback.reload(self)
    if not c.store then c.pending = nil end
    c.anchor = nil
    if c.files then c.source, c.jumps = nil, nil end
  end
  c.scope, c.against = scope, result.against
  if c.against then c.override = scope.against end
  c.files, c.base, c.index = result.files, result.base, result.index or 1
  if #c.files == 0 then
    c.query = nil
    c.rows, c.patch, c.cursor, c.offset, c.focus = {}, nil, 1, 0, "files"
    if c.against then c.message = "No branch changes"
    elseif scope then c.message = "No changes in selection"
    else c.message = "No uncommitted changes" end
  else
    display(self, c.files[c.index], result.text, result.source, same_scope and result.same)
  end
  self:redraw()
end

-- A toggle follows the reader. Back instead restores the original diff cursor.
function review.toggle(self)
  local c = self.cache
  if c.pending or c.refreshing then return end
  local source = c.source
  if not source then return navigation.full(self) end
  navigation.back(self)
  if not source.origin or c.anchor then return end

  -- Live source can move while the underlying patch is suspended.
  if source.origin.changed then review.load(self, c.scope, true) end
  local file = c.files[c.index]
  if not file or file.path ~= source.path then return end
  local side = source.origin.side
  local nearest, gap
  for i, row in ipairs(c.rows) do
    if row[side] then
      local distance = math.abs(row[side] - source.cursor)
      if not gap or distance < gap then nearest, gap = i, distance end
    end
  end
  if nearest then
    c.cursor, c.offset = nearest, source.offset
    if gap > 0 then c.notice = "Outside the patch · nearest visible line" end
  end
end

function review.poll(self)
  local c = self.cache
  if c.refreshing or paused(c) then return end
  feedback.check(self)
  if paused(c) then return end
  if not c.pending then
    if c.source then navigation.refresh(self, true)
    elseif not (c.scope and c.scope.tip) then return review.load(self, c.scope, true) end
  end
  self:redraw()
end

return review
