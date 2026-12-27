local comments = require "rex_reviewer.comments"
local view = {}
local style = rex.tui.style
local accent = style { fg = "#8bd5ca", bold = true }
local muted = style { fg = "#909ab9" }
local header = style { fg = "#8aadf4", bold = true }
local active = style { fg = "#ffffff", bg = "#394666", bold = true }
local inactive = style { fg = "#cad3f5", bg = "#313849" }
local match = style { fg = "#181926", bg = "#eed49f", bold = true }
local plus = style { fg = "#a6da95" }
local minus = style { fg = "#ed8796" }
local status = { A = plus, ["?"] = plus, D = minus, M = header }

-- Compose colors once. Selection uses the gutter, never replaces syntax colors.
local palette = {}
for mark, bg in pairs({ ["+"] = "#203b32", ["-"] = "#442932", [" "] = "", pointed = "#263b55" }) do
  local colors = {}
  for kind, fg in pairs({
    normal = "#cad3f5", keyword = "#c6a0f6", keyword2 = "#8bd5ca",
    ["function"] = "#8aadf4", string = "#a6da95", comment = "#9da8c9",
    literal = "#f5a97f", number = "#f5a97f", operator = "#f5bde6",
  }) do
    colors[kind] = style { fg = fg, bg = bg ~= "" and bg or nil }
  end
  palette[mark] = colors
end

local function clean(text)
  return (text:gsub("\t", "    "):gsub("%c", " "))
end

local function first(cursor, count, height)
  return math.max(1, math.min(count - height + 1, cursor - math.floor(height / 2)))
end

local function highlight(frame, row, x, y, offset, query)
  if not query then return end
  local start = row.text:find(query, 1, true)
  if not start then return end
  local column = rex.text.width(clean(row.text:sub(1, start - 1)))
  if column < offset then return end
  x = x + column - offset
  if x <= frame.width then frame:print(x, y, match(rex.text.truncate(clean(query), frame.width - x + 1))) end
end

local function draw_line(frame, row, x, y, offset, focused, selected, marks, pointed, query)
  local marked = (row.new and marks[row.new .. ":+" .. row.text])
    or (row.old and marks[row.old .. ":-" .. row.text])
  local gutter = string.format("%s%4s%5s%s", focused and ">" or " ", row.old or "", row.new or "", marked and "*" or " ")
  local paint = (focused or selected) and active or (pointed and inactive or (marked and accent or muted))
  frame:print(x, y, paint(gutter))
  x = x + #gutter
  if row.mark == "@" or row.mark == "\\" then
    frame:print(x, y, header(clean(row.text)))
    if focused then highlight(frame, row, x, y, 0, query) end
    return
  end
  local colors = pointed and palette.pointed or palette[row.mark] or palette[" "]
  if pointed or row.mark ~= " " then
    frame:print(x, y, colors.normal(string.rep(" ", frame.width - x + 1)))
  end
  frame:print(x, y, (row.mark == "+" and plus or minus)(row.mark))
  x = x + 2
  local origin, pan = x, offset
  local tokens = row.tokens or { "normal", row.text }
  for i = 1, #tokens, 2 do
    if x > frame.width then break end
    local text = clean(tokens[i + 1])
    local width = rex.text.width(text)
    if width > offset then
      if offset > 0 then text = rex.text.truncate_left(text, width - offset) end
      local paint = colors[tokens[i]] or colors.normal
      frame:print(x, y, paint(rex.text.truncate(text, frame.width - x + 1)))
      x, offset = x + width - offset, 0
    else
      offset = offset - width
    end
  end
  if focused and query then highlight(frame, row, origin, y, pan, query) end
end

local function footer(c, help, width)
  local message = c.refresh_error or c.notice
  local prefix = (c.stale_count or 0) > 0 and (c.stale_count .. " stale [p]  ") or ""
  if not message then
    if not (c.source or c).anchor then prefix = prefix .. "/ search  " end
    message = help
    if width then
      for _, hint in ipairs({ "  q hide", "  r refresh" }) do
        if #prefix + #message + #hint < width then message = message .. hint end
      end
    end
  end
  return accent(" " .. clean(prefix .. message))
end

local function pending(c, frame)
  local items, w, h = c.store.items, frame.width, frame.height
  frame:print(1, 1, accent(" Pending comments · " .. #items))
  if #items == 0 then
    frame:print(1, 3, muted(" No pending comments"))
  else
    local height = math.max(1, math.floor((h - 2) / 2))
    local top = first(c.choice, #items, height)
    for i = top, math.min(#items, top + height - 1) do
      local item = items[i]
      local paint = i == c.choice and active or muted
      local label = rex.text.truncate_left(clean(comments.location(item)), math.floor(w / 2))
      local warning = c.stale[item] and "[stale] " or ""
      frame:print(1, i - top + 2, paint((i == c.choice and "> " or "  ") .. warning .. label .. "  " .. clean(item.note)))
    end
    local item = items[c.choice]
    local y = math.min(height, #items) + 3
    if y < h then frame:print(2, y, header(clean(comments.location(item)))) end
    for _, line in ipairs(rex.text.wrap(clean(item.note), w - 2)) do
      y = y + 1
      if y >= h then break end
      frame:print(2, y, line)
    end
    for line in item.snippet:gmatch("[^\n]+") do
      y = y + 1
      if y >= h then break end
      frame:print(2, y, muted(clean(line)))
    end
  end
  local help = "s send  j/k move  e edit  dd delete  y copy  Y copy all  Esc back"
  if w < 68 then help = "dd delete  e edit  y/Y copy  s send  Esc back" end
  frame:print(1, h, accent(" " .. clean(c.notice or help)))
end

local function picker(c, frame)
  local targets, index = c.picker.targets, c.picker.index
  local asking = c.picker.selection ~= nil
  local title = asking and " Ask about " .. clean(comments.location(c.picker.selection))
    or " Paste feedback · " .. #c.store.items .. " pending · no submission"
  if not asking and c.stale_count > 0 then title = " " .. c.stale_count .. " stale ·" .. title end
  frame:print(1, 1, accent(title))
  local top = first(index, #targets, frame.height - 2)
  for i = top, math.min(#targets, top + frame.height - 3) do
    local target = targets[i]
    local label = string.format("%s %s · %s · %s · %s", i == index and ">" or " ",
      target.block_id:sub(-6), target.state, target.app, clean(target.label))
    frame:print(1, i - top + 2, (i == index and active or muted)(label))
  end
  local action = asking and "Enter compose question" or "Enter paste"
  frame:print(1, frame.height, accent(" " .. action .. "  Esc cancel  j/k choose  r refresh"))
end

local function history_view(c, frame)
  local history = c.history
  local index, entries = history.index, history.entries
  local anchor = history.anchor or index
  local low, high = math.min(anchor, index), math.max(anchor, index)
  local title = " Commits · first parent"
  if history.anchor then title = string.format(" %d selected · inclusive range", high - low + 1) end
  frame:print(1, 1, accent(title))
  local top = first(index, #entries, frame.height - 2)
  for i = top, math.min(#entries, top + frame.height - 3) do
    local entry = entries[i]
    local selected = i >= low and i <= high
    local marker = i == index and "> " or (selected and "* " or "  ")
    local date = frame.width >= 52 and (entry.date .. "  ") or ""
    local label = marker .. entry.id:sub(1, 8) .. "  " .. date .. clean(entry.subject)
    frame:print(1, i - top + 2, (selected and active or muted)(label))
  end
  frame:print(1, frame.height, accent(" " .. clean(c.notice or "Enter review  v range  Esc back  j/k move  r refresh")))
end

local function source_view(c, frame, drafts)
  local source = c.source
  c.code_width = frame.width - 13
  local range = tostring(source.line)
  if source.end_line ~= source.line then range = range .. "-" .. source.end_line end
  local origin = source.origin
  local label = "Worktree"
  if origin then
    label = origin.revision or (origin.blob and c.base:sub(1, 8)) or label
    if origin.side == "old" then label = label .. " · old" end
    range = tostring(source.cursor)
  end
  local title = " " .. label .. " · " .. clean(source.path) .. ":" .. range
  frame:print(1, 1, accent(rex.text.truncate_left(title, frame.width)))
  local marks = comments.markers(drafts, source.path, origin and origin.revision, c.stale, c.base)
  local height = frame.height - 2
  if source.explanation then
    local lines = rex.text.wrap("Agent: " .. clean(source.explanation), frame.width - 3)
    local count = math.min(#lines, math.max(1, math.floor(height / 3)))
    for i = 1, count do
      local suffix = i == count and #lines > count and "…" or ""
      frame:print(2, frame.height - count + i - 1, header(lines[i] .. suffix))
    end
    height = height - count
  end
  local top = first(source.cursor, #source.rows, height)
  for i = top, math.min(#source.rows, top + height - 1) do
    local selected = source.anchor and i >= math.min(source.anchor, source.cursor) and i <= math.max(source.anchor, source.cursor)
    local pointed = source.highlight and i >= source.line and i <= source.end_line
    draw_line(frame, source.rows[i], 1, i - top + 2, source.offset, i == source.cursor, selected, marks, pointed, source.query)
  end
  local help = source.highlight and "Ctrl+O back  x dismiss" or "Ctrl+O back"
  if origin then help = "f patch  Ctrl+O back" end
  if not (origin and origin.blob) then help = help .. "  i edit" end
  help = help .. "  j/k move  v range  c comment  p pending  r refresh"
  if source.anchor then help = "VISUAL  y yank  c comment  Esc cancel" end
  frame:print(1, frame.height, footer(c, help))
end

function view.draw(c, frame)
  local w, h = frame.width, frame.height
  if w < 18 or h < 4 then frame:print(1, 1, "Enlarge reviewer"); return end
  if c.history then return history_view(c, frame) end
  if c.picker then return picker(c, frame) end
  if c.pending then return pending(c, frame) end
  local drafts = c.store and c.store.items or {}
  if c.source then return source_view(c, frame, drafts) end
  local files, rows = c.files or {}, c.rows or {}
  local browsing = c.focus == "files"
  local sidebar = math.min(42, math.floor(w * 0.32))
  if w < 62 then sidebar = browsing and #files > 0 and w or 0 end
  local revision = c.scope and c.scope.label
  local scope = revision or (c.against and ("Branch vs " .. clean(c.against)) or "Uncommitted")
  if sidebar > 0 then
    local title = string.format(" %s · %d", scope, #files)
    if rex.text.width(title) >= sidebar then
      if revision then title = " " .. revision:gsub(" through ", "…")
      elseif c.against then title = " Branch …" .. rex.text.truncate_left(scope, sidebar - 10)
      else title = " Uncommitted" end
    end
    frame:print(1, 1, (browsing and accent or muted)(title))
    local top = first(c.index or 1, #files, h - 2)
    for y = 2, h - 1 do
      local i = top + y - 2
      local file = files[i]
      if file then
        local path = clean(file.path)
        if rex.text.width(path) > sidebar - 5 then path = "…" .. rex.text.truncate_left(path, sidebar - 6) end
        local paint = i == c.index and (browsing and active or inactive) or (status[file.status] or muted)
        frame:print(1, y, paint(" " .. file.status .. " " .. path))
      end
      if sidebar < w then frame:print(sidebar, y, muted("│")) end
    end
  end
  if sidebar < w then
    local x = sidebar + 1
    c.code_width = w - sidebar - 13
    local current = files[c.index]
    local title = current and clean(current.path) or "Changes"
    if sidebar == 0 then title = scope .. " · " .. title end
    frame:print(x, 1, (browsing and header or accent)(" " .. title))
    if c.message then
      frame:print(x, 3, muted(" " .. clean(c.message)))
    else
      local top = first(c.cursor, #rows, h - 2)
      local marks = comments.markers(drafts, current.path, revision, c.stale, c.base)
      for i = top, math.min(#rows, top + h - 3) do
        local selected = c.anchor and i >= math.min(c.anchor, c.cursor) and i <= math.max(c.anchor, c.cursor)
        draw_line(frame, rows[i], x, i - top + 2, c.offset, not browsing and i == c.cursor, selected, marks, nil, c.query)
      end
    end
  end
  local edit = revision and "" or "  i edit"
  local help = browsing and "Enter diff" or "f source" .. edit .. "  v range  c comment"
  local scopes = "m commits  " .. (revision and "u local  b branch" or (c.against and "u local" or "b branch"))
  if c.anchor then
    help = "VISUAL  y yank  c comment  Esc cancel"
  elseif w < 62 then
    help = help .. "  " .. scopes .. "  p pending"
  else
    if w >= 112 then help = browsing and "j/k files  Enter diff" or help .. "  Tab files" end
    local actions = "p pending (" .. #drafts .. ")  s send"
    help = scopes .. "  B base  " .. actions .. "  " .. help
  end
  frame:print(1, h, footer(c, help, not c.anchor and w))
end

return view
