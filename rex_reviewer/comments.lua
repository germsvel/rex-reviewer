local comments = {}

-- Preserve both sides of a replacement. Never infer a continuous range from
-- the ends of two hunks or assign a deletion to a nearby new line.
function comments.capture(path, rows, anchor, cursor)
  local first, last = math.min(anchor, cursor), math.max(anchor, cursor)
  local draft = { path = path }
  local lines, removed = {}, false
  for i = first, last do
    local row = rows[i]
    if not row or not (row.new or row.old) then return nil, "Select code within one hunk" end
    if row.old then draft.old, draft.old_end = draft.old or row.old, row.old end
    if row.new then draft.new, draft.new_end = draft.new or row.new, row.new end
    if row.mark == "-" then removed = true end
    lines[#lines + 1] = row.mark .. row.text
  end
  if draft.new and not removed then draft.old, draft.old_end = nil, nil end
  draft.snippet = table.concat(lines, "\n")
  return draft
end

local function range(first, last)
  if first == last then return tostring(first) end
  return first .. "-" .. last
end

function comments.location(draft)
  local refs = {}
  if draft.old then refs[#refs + 1] = "old " .. range(draft.old, draft.old_end) end
  if draft.new then
    local label = draft.old and "new " or ""
    refs[#refs + 1] = label .. range(draft.new, draft.new_end)
  end
  local revision = draft.revision
  if not draft.new and draft.base then revision = draft.base:sub(1, 8) end
  local prefix = revision and ("[" .. revision .. "] ") or ""
  return prefix .. draft.path .. ":" .. table.concat(refs, ", ")
end

function comments.format(drafts)
  local items = {}
  for i, draft in ipairs(drafts) do
    items[i] = comments.location(draft) .. "\n" .. draft.snippet .. "\n" .. draft.note
  end
  return table.concat(items, "\n\n")
end

-- Keep each note readable, but quote the diff so physical newlines cannot
-- become Return keys if the receiving terminal leaves bracketed paste mode.
function comments.batch(drafts)
  local items = {}
  for i, draft in ipairs(drafts) do
    items[i] = string.format("%d) %s — %s (diff: %s)", i, comments.location(draft),
      draft.note, rex.json.encode(draft.snippet))
  end
  return "Review feedback: " .. table.concat(items, "  "):gsub("%c", " ")
end

function comments.question(selection, question)
  local text = string.format("Question about %s: %s (code: %s)", comments.location(selection),
    question, rex.json.encode(selection.snippet))
  return (text:gsub("%c", " "))
end

-- Mark only the original starting line, not unrelated text at that number.
function comments.markers(drafts, path, revision, stale, base)
  local marks = {}
  for _, draft in ipairs(drafts) do
    if draft.path == path and draft.revision == revision and not (stale and stale[draft]) then
      local first = draft.snippet:match("^[^\n]+")
      local old = not draft.new or first:sub(1, 1) == "-"
      if not old or not draft.base or draft.base == base then
        local number = old and draft.old or draft.new
        marks[number .. ":" .. (old and "-" or "+") .. first:sub(2)] = true
      end
    end
  end
  return marks
end

return comments
