local git = require "rex_reviewer.git"
local patch = require "rex_reviewer.patch"
local navigation = {}

local function location(root, args, previous)
  local first, last = args.line, args.end_line or args.line
  assert(type(first) == "number" and first >= 1 and first % 1 == 0, "Expected a positive line number")
  assert(type(last) == "number" and last >= first and last % 1 == 0, "Invalid end line")
  local text = git.source(root, args.path)
  if previous and previous.text == text then return previous end
  local original = text
  if text ~= "" and text:sub(-1) ~= "\n" then text = text .. "\n" end
  local rows = {}
  for line in text:gmatch("([^\n]*)\n") do
    assert(#rows < 20000, "Source exceeds 20,000 lines")
    rows[#rows + 1] = { new = #rows + 1, mark = " ", text = line }
  end
  if previous and #rows > 0 then
    first, last = math.min(first, #rows), math.min(last, #rows)
  end
  assert(last <= #rows, "Range exceeds the end of the file")
  return { path = args.path, text = original, line = first, end_line = last, rows = rows, cursor = first, offset = 0 }
end

-- Leave the diff (including its scope, selection and scroll) intact underneath.
-- Older jumps keep coordinates, not copies of whole source files.
local function display(self, source)
  local c = self.cache
  c.source, c.notice, c.refresh_error = source, nil, nil
  local step = patch.colorize(source.path, source.rows, "")
  local function paint()
    if c.source ~= source then return end
    if step() then self:after(0.01, paint) end
    self:redraw()
  end
  paint()
end

function navigation.show(self, args)
  local c = self.cache
  assert(not (c.pending or c.history or c.picker or c.sending or c.refreshing or c.prompting), "Reviewer is busy")
  local note = args.explanation
  if note ~= nil then
    assert(type(note) == "string" and note:match("%S") and #note <= 500, "Use a short explanation (1–500 bytes)")
  end
  local source = location(self.options.root, args)
  c.prefix, c.count = nil, nil
  source.highlight, source.explanation = true, note
  c.jumps = c.jumps or {}
  local old = c.source
  if old then
    if #c.jumps == 20 then table.remove(c.jumps, 1) end
    c.jumps[#c.jumps + 1] = {
      path = old.path, line = old.line, end_line = old.end_line,
      cursor = old.cursor, offset = old.offset, anchor = old.anchor, query = old.query,
    }
  end
  display(self, source)
  return { path = source.path, line = source.line, end_line = source.end_line }
end

local function restore(self, saved)
  local ok, source = pcall(location, self.options.root, saved)
  if not ok then return false, tostring(source) end
  source.cursor = math.min(saved.cursor, #source.rows)
  source.offset, source.query = saved.offset, saved.query
  if saved.anchor and saved.anchor <= #source.rows then source.anchor = saved.anchor end
  display(self, source)
  return true
end

-- Highlights belong to this visit only, never to history or pending feedback.
function navigation.dismiss(self)
  local c = self.cache
  if c.source and not c.pending then
    c.source.highlight, c.source.explanation, c.notice = nil, nil, nil
  end
end

function navigation.back(self)
  local c = self.cache
  if not c.source or c.pending then return end
  while #c.jumps > 0 do
    if restore(self, table.remove(c.jumps)) then return end
  end
  c.source, c.notice, c.refresh_error = nil, nil, nil
  self:redraw()
end

function navigation.refresh(self, automatic)
  local c = self.cache
  local old = c.source
  local ok, source = pcall(location, self.options.root, old, old)
  if c.source ~= old or (automatic and old.anchor) then return end
  if not ok then
    c.refresh_error = "Source unavailable · showing previous version · Ctrl+O back"
    return
  end
  c.refresh_error = nil
  if old == source then
    if not automatic then navigation.dismiss(self) end
    return
  end
  source.cursor = patch.relocate(old.rows, old.cursor, source.rows)
  source.offset, source.query = old.offset, old.query
  display(self, source)
end

return navigation
