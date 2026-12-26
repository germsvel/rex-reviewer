local scanner = require "rex_reviewer.highlight"
local patch = {}

function patch.parse(text)
  local rows = {}
  local old, new
  for line in text:gmatch("([^\n]*)\n") do
    local a, count, b = line:match("^@@ %-(%d+),?(%d*) %+(%d+),?%d* @@")
    if a then
      old, new = tonumber(a), tonumber(b)
      rows[#rows + 1] = { mark = "@", text = line, start = count == "0" and old + 1 or old }
    elseif old then
      local mark = line:sub(1, 1)
      local row = { mark = mark, text = line:sub(2) }
      if mark == " " or mark == "-" then row.old, old = old, old + 1 end
      if mark == " " or mark == "+" then row.new, new = new, new + 1 end
      rows[#rows + 1] = row
    end
  end
  return rows
end

function patch.nearest(rows, side, line)
  if not line then return end
  local nearest, gap
  for i, row in ipairs(rows) do
    if row[side] then
      local distance = math.abs(row[side] - line)
      if distance == 0 then return i, 0 end
      if not gap or distance < gap then nearest, gap = i, distance end
    end
  end
  return nearest, gap
end

-- Follow the nearest matching line on the same side. If it was edited,
-- prefer its line number to the old screen row (hunks may have changed).
function patch.relocate(previous, cursor, rows)
  local old = previous[cursor]
  if not old then return math.min(2, #rows) end
  local side = old.new and "new" or "old"
  local best, distance
  for i, row in ipairs(rows) do
    local delta = math.abs(i - cursor)
    if old[side] and row[side] then
      delta = math.abs(row[side] - old[side])
    end
    if row.text == old.text and row.mark == old.mark and (not distance or delta < distance) then
      best, distance = i, delta
    end
  end
  return best or patch.nearest(rows, side, old[side]) or math.min(cursor, #rows)
end

-- Unchanged lines omitted by Git are identical on both sides. Consume them
-- from the original blob to carry syntax state across hunk boundaries.
function patch.colorize(path, rows, original)
  local before, after = scanner(path), scanner(path)
  local next_line = original:gmatch("([^\n]*)\n")
  local number, index = 1, 1
  return function()
    local deadline = rex.time.monotonic() + 0.008
    while rows[index] do
      local row = rows[index]
      if row.start and number < row.start then
        local hidden = next_line() or ""
        before(hidden)
        after(hidden)
        number = number + 1
      else
        if row.old then
          row.tokens = before(row.text)
          next_line()
          number = number + 1
        end
        if row.new then row.tokens = after(row.text) end
        index = index + 1
      end
      if rex.time.monotonic() >= deadline then return true end
    end
    return false
  end
end

return patch
