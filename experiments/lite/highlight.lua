package.path = package.path .. ";" .. rex.fs.script_dir() .. "/../../rex_reviewer/?.lua"
local syntax = require "core.syntax"
local tokenizer = require "vendor.lite.tokenizer"

-- Only load the reviewed modules distributed with this probe.
for _, name in ipairs({ "lua", "c", "css", "js", "md", "python", "xml" }) do
  require("vendor.lite.language_" .. name)
end
require "vendor.xl.language_elixir"
require "vendor.xl.language_ts"

local function grammar_for(file)
  for _, grammar in ipairs(syntax.items) do
    local files = grammar.files
    if type(files) == "string" then files = { files } end
    for _, pattern in ipairs(files) do
      if file:match(pattern) then return grammar end
    end
  end
end

local function append(spans, kind, text)
  -- Original Lite emits one token for Lite XL's multi-style TS declarations.
  if type(kind) == "table" then kind = kind[1] end
  text = text:gsub("\n$", "")
  if text ~= "" then spans[#spans + 1] = { kind = kind, text = text } end
end

-- A scanner belongs to one side of one file. Feed it even the hidden lines.
return function(file)
  local grammar = grammar_for(file)
  local embedded = file:match("%.heex$") and grammar_for("embedded.ex")
  local state
  return function(line)
    if not grammar then return { { kind = "normal", text = line } } end
    -- Lite's comment patterns expect the trailing newline, even at EOF.
    local tokens
    tokens, state = tokenizer.tokenize(grammar, line .. "\n", state)
    local spans = {}
    -- The stock template grammar treats text nodes as plain text. Reuse
    -- Elixir for standalone, single-line {...} nodes, not quoted attributes.
    for _, kind, text in tokenizer.each_token(tokens) do
      if embedded and kind == "normal" and text:match("^%s*%b{}%s*$") then
        local expression = tokenizer.tokenize(embedded, text .. "\n")
        for _, inner, part in tokenizer.each_token(expression) do
          append(spans, inner, part)
        end
      else
        append(spans, kind, text)
      end
    end
    return spans
  end
end
