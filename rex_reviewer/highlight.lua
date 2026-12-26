-- Lite's definitions register themselves when required. Only load bundled
-- grammars; never execute a syntax definition from the reviewed worktree.
local grammars = {}
local previous = package.loaded["core.syntax"]
package.loaded["core.syntax"] = {
  add = function(grammar)
    local files = grammar.files
    if type(files) == "string" then files = { files } end
    for _, pattern in ipairs(files) do grammars[pattern] = grammar end
  end,
}
local xl = require "rex_reviewer.vendor.xlcore.tokenizer"
for _, name in ipairs({ "lua", "c", "css", "js", "md", "python", "xml" }) do
  require("rex_reviewer.vendor.lite.language_" .. name)
end
require "rex_reviewer.vendor.xl.language_elixir"
require "rex_reviewer.vendor.xl.language_ts"
package.loaded["core.syntax"] = previous

local function language(path)
  for pattern, grammar in pairs(grammars) do
    if path:match(pattern) then return grammar end
  end
end

-- Enter HEEx in a Phoenix sigil and switch back for embedded expressions.
local ex, heex = language(".ex"), language(".heex")
table.insert(heex.patterns, 1, { pattern = { "{", "}" }, syntax = ex, type = "operator" })
table.insert(ex.patterns, 1, { pattern = { '~H"""', '"""' }, syntax = heex, type = "string" })

-- Each side owns its lexical state. If a line is too expensive, stop coloring
-- that side rather than guessing the rest of a multiline token's boundaries.
return function(path)
  local grammar = language(path)
  local state
  return function(line)
    if not grammar then return end
    if #line > 4096 then grammar = nil; return end
    local ok, tokens, next_state, resume = pcall(xl.tokenize, grammar, line .. "\n", state)
    if not ok or resume then grammar = nil; return end
    state = next_state
    tokens[#tokens] = tokens[#tokens]:gsub("\n$", "")
    return tokens
  end
end
