local scanner = require "highlight"

local examples = {
  -- The optional fourth column is a hidden line before this side of the hunk.
  { "ex", "-", "  def hello(name)", '  @doc """' },
  { "ex", "+", "  def hello(name), do: welcome(name, :ok) # café" },
  { "heex", "-", '<p class="old">{@name}</p>' },
  { "heex", "+", '<.card id="user">{greet(@user.name)}</.card>' },
  { "ts", "-", "interface User { id: number }" },
  { "ts", "+", "export const user = lookup(42); // user" },
  { "lua", "-", "local value = 42" },
  { "lua", "+", 'local value = read("a -- b") -- note' },
  { "py", "+", 'def greet(user): return "hello"' },
  { "js", "+", "const user = find(42);" },
  { "c", "+", "int main(void) { return 0; }" },
  { "css", "+", "body { color: #ffffff; }" },
  { "xml", "+", '<user id="42">Ada</user>' },
  { "md", "+", "# Heading" },
}

local function checked(scan, line)
  local spans = scan(line)
  local parts = {}
  for i, span in ipairs(spans) do parts[i] = span.text end
  assert(table.concat(parts) == line, "tokenization changed the source")
  return spans
end

local rows = {}
for i, example in ipairs(examples) do
  local scan = scanner("sample." .. example[1])
  if example[4] then scan(example[4]) end
  rows[i] = checked(scan, example[3])
end
assert(rows[1][1].kind == "string" and rows[2][1].kind == "keyword")
local function includes(row, kind, value)
  for _, token in ipairs(row) do
    if token.kind == kind and token.text == value then return true end
  end
  return false
end
assert(includes(rows[4], "function", "greet"))
assert(includes(rows[4], "keyword2", "@user"))
assert(includes(rows[8], "string", '"a -- b"'))
assert(includes(rows[8], "comment", "-- note"))

local colors = {
  normal = "#cad3f5", keyword = "#c6a0f6", keyword2 = "#8bd5ca",
  ["function"] = "#8aadf4", string = "#a6da95", comment = "#939ab7",
  literal = "#f5a97f", number = "#f5a97f", operator = "#f5bde6",
}
local styles = {}
for mark, bg in pairs({ ["+"] = "#203b32", ["-"] = "#442932" }) do
  styles[mark] = {}
  for kind, fg in pairs(colors) do
    styles[mark][kind] = rex.tui.style { fg = fg, bg = bg }
  end
end

local function check(self, args)
  local copies = args.copies or 1
  assert(copies >= 1 and copies <= 40 and copies % 1 == 0)
  local source = assert(rex.fs.read(rex.fs.script_dir() .. "/../../reviewer.lua"))
  local scan = scanner("reviewer.lua")
  local count, tokens = 0, 0
  for line in source:rep(copies):gmatch("([^\n]*)\n") do
    tokens = tokens + #checked(scan, line)
    count = count + 1
  end
  return { lines = count, tokens = tokens }
end

rex.block_type {
  name = "dev.liteprobe.diff",
  title = "Lite in Rex",
  methods = {
    check = { args = { copies = "number?" }, run = check },
    inspect_tokens = { run = function() return rows end },
  },
  draw = function(self, frame)
    for y, spans in ipairs(rows) do
      if y > frame.height then break end
      local extension, mark = examples[y][1], examples[y][2]
      local style = styles[mark]
      local prefix = string.format("%-4s %s ", extension, mark)
      frame:print(1, y, style.normal(prefix))
      local x = #prefix + 1
      for _, span in ipairs(spans) do
        if x > frame.width then break end
        local paint = style[span.kind] or style.normal
        frame:print(x, y, paint(span.text))
        x = x + rex.text.width(span.text)
      end
    end
  end,
}
