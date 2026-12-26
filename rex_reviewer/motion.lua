local comments = require "rex_reviewer.comments"
local feedback = require "rex_reviewer.feedback"
local review = require "rex_reviewer.review"
local motion = {}

-- Each list owns its search. Only the focused list supplies candidates.
local function current(c)
  if c.history then return c.history.entries, c.history.index, c.history end
  if c.pending then return c.store.items, c.choice, c.pending_search end
  if not c.source and c.focus == "files" then return c.files or {}, c.index, c.file_search end
  local page = c.source or c
  return page.rows or {}, page.cursor, page
end

local function jump(self, index)
  local c = self.cache
  if c.history then c.history.index = index
  elseif c.pending then c.choice = index
  elseif c.source then c.source.cursor = index
  elseif c.focus == "diff" then c.cursor = index
  elseif index ~= c.index then review.file(self, index) end
end

function motion.edge(self, last, count)
  local c = self.cache
  feedback.reset(c)
  local rows = current(c)
  if #rows == 0 then return end
  jump(self, math.min(count or (last and #rows or 1), #rows))
end

local function searchable(c, item)
  if c.history then return item.id .. " " .. item.date .. " " .. item.subject end
  if c.pending then return comments.location(item) .. " " .. item.note .. "\n" .. item.snippet end
  return item.text or item.path
end

function motion.search(self, prompt, direction, count)
  local c = self.cache
  feedback.reset(c)
  local rows, cursor, page = current(c)
  if #rows == 0 then return end
  if prompt then
    c.prompting = true
    local query = self:input { title = "Search this view /" }
    c.prompting = nil
    if not query then return end
    if query ~= "" then page.query = query end
  end
  local query = page.query
  if not query then c.notice = "No search in this view · / search"; return end
  local matches = {}
  for step = 1, #rows do
    local i = (cursor - 1 + direction * step) % #rows + 1
    if searchable(c, rows[i]):find(query, 1, true) then matches[#matches + 1] = i end
  end
  if #matches == 0 then c.notice = "Not found: " .. query; return end
  local target = matches[(count - 1) % #matches + 1]
  jump(self, target)
  if rows[target].text then
    local text = rows[target].text
    local start = text:find(query, 1, true)
    local prefix = text:sub(1, start - 1):gsub("\t", "    ")
    local width = c.code_width or 20
    local column = rex.text.width(prefix)
    page.offset = column + rex.text.width(query) <= width and 0 or math.max(0, column - math.floor(width / 3))
  end
  local label = #matches == 1 and " matching row" or " matching rows"
  c.notice = "/" .. query .. " · " .. #matches .. label .. " · n/N next/previous"
end

local function changed(row)
  return row and (row.mark == "+" or row.mark == "-")
end

function motion.change(self, direction, count)
  local c = self.cache
  feedback.reset(c)
  if c.source or c.pending or c.history or c.focus ~= "diff" then
    c.notice = "Open a diff to jump between changes"
    return
  end
  local i = c.cursor
  while count > 0 do
    i = i + direction
    if not c.rows[i] then c.notice = "No more changes"; return end
    if changed(c.rows[i]) and not changed(c.rows[i - 1]) then count = count - 1 end
  end
  c.cursor = i
end

function motion.yank(self, count)
  local c = self.cache
  if c.pending then return feedback.copy(self, false) end
  feedback.reset(c)
  if not c.source and c.focus ~= "diff" then c.notice = "Open code to yank"; return end
  local page = c.source or c
  local cursor = page.cursor
  local other = page.anchor or math.min(#page.rows, cursor + count - 1)
  local lines = {}
  for i = math.min(cursor, other), math.max(cursor, other) do
    local row = page.rows[i]
    if not row or not (row.old or row.new) then c.notice = "Yank numbered lines within one hunk"; return end
    lines[#lines + 1] = row.text
  end
  self:copy(table.concat(lines, "\n"))
  page.anchor = nil
  c.notice = #lines == 1 and "Yanked 1 line" or "Yanked " .. #lines .. " lines"
end

return motion
