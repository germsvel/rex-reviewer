local scan = require "lexer"
local palette = {
  plain = "#cad3f5", keyword = "#c6a0f6", call = "#8aadf4",
  attribute = "#8bd5ca", number = "#f5a97f", string = "#a6da95", comment = "#939ab7",
}
local styles = {}
for mark, bg in pairs({ ["+"] = "#203b32", ["-"] = "#442932" }) do
  styles[mark] = {}
  for kind, fg in pairs(palette) do
    styles[mark][kind] = rex.tui.style { fg = fg, bg = bg }
  end
end

-- Tokenize each side separately, including lines outside the displayed hunk.
local examples = {
  { "ex", 'def greet(name), do: "Hello"', 'def greet(name), do: welcome(name, :ok) # café' },
  { "heex", '<p class="old">{@name}</p>', '<.card id="user">{greet(@user.name)}</.card>' },
  { "lua", 'local value = 42', 'local value = read("a -- b") -- note' },
  { "ts", 'const user: string = "Ada";', 'export const user = lookup(42); // user' },
  { "ex", '  def inside()', '  def outside()', '  @doc """', '  # ordinary code' },
}

local rows = {}
for _, example in ipairs(examples) do
  for side, mark in ipairs({ "-", "+" }) do
    local state = {}
    if example[side + 3] then scan(example[1], example[side + 3], state) end
    local text = example[side + 1]
    local spans = scan(example[1], text, state)
    local parts = {}
    for i, span in ipairs(spans) do parts[i] = span.text end
    assert(table.concat(parts) == text)
    rows[#rows + 1] = { language = example[1], mark = mark, spans = spans }
  end
end
assert(rows[9].spans[1].kind == "string" and rows[10].spans[2].kind == "keyword")

-- Bounded stress test of the Rex callback budget, not a timing benchmark.
local function check(self, args)
  local copies = args.copies or 1
  assert(copies >= 1 and copies <= 40 and copies % 1 == 0)
  local source = assert(rex.fs.read(rex.fs.script_dir() .. "/../../reviewer.lua"))
  local state, count, tokens = {}, 0, 0
  for line in source:rep(copies):gmatch("([^\n]*)\n") do
    local spans = scan("lua", line, state)
    local parts = {}
    for i, span in ipairs(spans) do parts[i] = span.text end
    assert(table.concat(parts) == line)
    count, tokens = count + 1, tokens + #spans
  end
  return { lines = count, tokens = tokens }
end

rex.block_type {
  methods = { check = { args = { copies = "number?" }, run = check } },
  name = "dev.syntaxprobe.diff",
  title = "Pure Lua highlighting",
  draw = function(self, frame)
    for y, row in ipairs(rows) do
      if y > frame.height then break end
      local style = styles[row.mark]
      local prefix = string.format("%-4s %s ", row.language, row.mark)
      frame:print(1, y, style.plain(prefix))
      local x = #prefix + 1
      for _, span in ipairs(row.spans) do
        if x > frame.width then break end
        frame:print(x, y, style[span.kind](span.text))
        x = x + rex.text.width(span.text)
      end
    end
  end,
}
