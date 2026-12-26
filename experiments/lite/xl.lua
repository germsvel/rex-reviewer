-- Compatibility shims are scoped to this disposable plugin's Lua runtime.
local syntax = require "core.syntax"
local lite = require "vendor.lite.tokenizer"
require "vendor.lite.language_lua"
require "vendor.xl.language_elixir"
require "vendor.xl.language_ts"
local lua, ex, heex, ts = unpack(syntax.items)

package.preload.core = function() return { warn = error, error = error } end
package.preload["core.config"] = function() return { fps = 60 } end
system = { get_time = rex.time.monotonic }
-- All offsets are byte-based in this probe, unlike Lite XL's UTF-8 library.
string.ufind, string.umatch, string.usub = string.find, string.match, string.sub
string.ubyte, string.ulen = string.byte, string.len
local xl = require "vendor.xlcore.tokenizer"

local function scan(engine, grammar, line, state)
  local tokens, after, resume = engine.tokenize(grammar, line .. "\n", state)
  local pauses = 0
  while resume do
    pauses = pauses + 1
    tokens, after, resume = engine.tokenize(grammar, line .. "\n", state, resume)
  end
  local parts = {}
  for _, _, value in engine.each_token(tokens) do parts[#parts + 1] = value end
  assert(table.concat(parts) == line .. "\n", "source changed")
  return tokens, after, pauses
end

local function bench(self, args)
  local engine = args.xl and xl or lite
  local source = assert(rex.fs.read(rex.fs.script_dir() .. "/../../reviewer.lua"))
  local count, spans, state = 0, 0, nil
  local start = rex.time.monotonic()
  for line in source:gmatch("([^\n]*)\n") do
    local tokens
    tokens, state = scan(engine, lua, line, state)
    spans = spans + #tokens / 2
    count = count + 1
  end
  return { lines = count, spans = spans, elapsed = rex.time.monotonic() - start }
end

-- Keep the stock definitions intact for comparison.
local function extend(grammar, first)
  local patterns = { first }
  for _, rule in ipairs(grammar.patterns) do patterns[#patterns + 1] = rule end
  return { patterns = patterns, symbols = grammar.symbols }
end

local template = extend(heex, { pattern = { "{", "}" }, syntax = ex, type = "operator" })
local phoenix = extend(ex, { pattern = { '~H"""', '"""' }, syntax = template, type = "string" })
local function examples()
  local state
  local function run(grammar, line)
    local tokens
    tokens, state = scan(xl, grammar, line, state)
    return tokens
  end
  local result = {}
  result.lua = run(lua, 'local value = read("a -- b") -- note')
  result.ts = run(ts, "interface User { id: number }")
  result.utf8 = run(ex, 'def hello(name), do: "café 你好" # 🪴')
  result.stock = run(heex, '<p>{greet(@user.name)}</p>')
  state = nil
  result.stock_sigil = run(ex, '~H"""')
  result.stock_body = run(ex, '<p>{greet(@user.name)}</p>')
  run(ex, '"""')
  state = nil
  result.enter = run(phoenix, '~H"""')
  result.body = run(phoenix, '<p>{greet(@user.name)}</p>')
  result.exit = run(phoenix, '"""')
  result.after = run(phoenix, 'def next(), do: :ok')
  assert(result.ts[3] == "keyword2" and result.ts[4] == "User")
  assert(result.stock_body[1] == "string" and result.after[1] == "keyword")
  local found = {}
  for _, kind, value in xl.each_token(result.body) do found[value] = kind end
  assert(found.p == "function" and found.greet == "function" and found["@user"] == "keyword2")
  return result
end

local function long_line()
  local line = ("read(123); "):rep(300)
  local tokens, _, pauses = scan(xl, lua, line)
  return { bytes = #line, spans = #tokens / 2, pauses = pauses }
end

local colors = {
  keyword = "#c6a0f6", keyword2 = "#8bd5ca", ["function"] = "#8aadf4",
  string = "#a6da95", comment = "#939ab7", number = "#f5a97f",
}
local styles = {}
for kind, color in pairs(colors) do styles[kind] = rex.tui.style { fg = color } end
local samples = examples()
local function draw(self, frame)
  for i, key in ipairs({ "lua", "ts", "utf8", "stock_body", "enter", "body", "exit", "after" }) do
    if i > frame.height then break end
    frame:print(1, i, key)
    local x = 14
    for _, kind, text in xl.each_token(samples[key]) do
      text = text:gsub("\n$", "")
      if x <= frame.width and text ~= "" then
        frame:print(x, i, styles[kind] and styles[kind](text) or text)
        x = x + rex.text.width(text)
      end
    end
  end
end

rex.block_type {
  name = "dev.xlprobe.diff", title = "XL",
  methods = {
    bench = { args = { xl = "boolean?" }, run = bench },
    examples = { run = examples },
    long_line = { run = long_line },
  },
  draw = draw,
}
