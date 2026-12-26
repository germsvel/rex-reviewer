local view = {}
local style = rex.tui.style
local accent = style { fg = "#8bd5ca", bold = true }
local muted = style { fg = "#909ab9" }
local header = style { fg = "#8aadf4", bold = true }
local active = style { fg = "#ffffff", bg = "#394666", bold = true }
local inactive = style { fg = "#cad3f5", bg = "#313849" }
local plus = style { fg = "#a6da95" }
local minus = style { fg = "#ed8796" }
local status = { A = plus, ["?"] = plus, D = minus, M = header }

-- Compose colors once. Selection uses the gutter, never replaces syntax colors.
local palette = {}
for mark, bg in pairs({ ["+"] = "#203b32", ["-"] = "#442932", [" "] = "" }) do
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

local function draw_line(frame, row, x, y, offset, focused)
  local gutter = string.format("%s%4s%5s ", focused and ">" or " ", row.old or "", row.new or "")
  frame:print(x, y, (focused and active or muted)(gutter))
  x = x + #gutter
  if row.mark == "@" or row.mark == "\\" then
    frame:print(x, y, header(clean(row.text)))
    return
  end
  local colors = palette[row.mark] or palette[" "]
  if row.mark ~= " " then
    frame:print(x, y, colors.normal(string.rep(" ", frame.width - x + 1)))
  end
  frame:print(x, y, (row.mark == "+" and plus or minus)(row.mark))
  x = x + 2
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
end

function view.draw(c, frame)
  local w, h = frame.width, frame.height
  if w < 18 or h < 4 then frame:print(1, 1, "Enlarge reviewer"); return end
  local files, rows = c.files or {}, c.rows or {}
  local browsing = c.focus == "files"
  local sidebar = math.min(42, math.floor(w * 0.32))
  if w < 62 then sidebar = browsing and #files > 0 and w or 0 end
  if sidebar > 0 then
    local title = string.format(" Changes · %d", #files)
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
    local current = files[c.index]
    local title = current and clean(current.path) or "Uncommitted changes"
    frame:print(x, 1, (browsing and header or accent)(" " .. title))
    if c.message then
      frame:print(x, 3, muted(" " .. clean(c.message)))
    else
      local top = first(c.cursor, #rows, h - 2)
      for i = top, math.min(#rows, top + h - 3) do
        draw_line(frame, rows[i], x, i - top + 2, c.offset, not browsing and i == c.cursor)
      end
    end
  end
  local help = browsing and "j/k files  Enter diff" or "j/k lines  h/l pan  Tab files"
  if w < 52 then help = browsing and "Enter diff" or "Tab files" end
  frame:print(1, h, accent(" " .. help .. "  r refresh  q quit"))
end

return view
