-- Small lexical grammars for the Rex experiment, not full language parsers.
local languages = {
  lua = { comment = "--", words = "local function end return if then else elseif do for in while repeat until break and or not nil true false" },
  ex = { comment = "#", words = "defmodule def defp defmacro do end if unless else case when with fn for in import alias use require and or not nil true false" },
  ts = { comment = "//", words = "export import from type interface function class extends async await return const let var new if else for of in true false null undefined string number boolean" },
}
for _, grammar in pairs(languages) do
  grammar.keywords = {}
  for word in grammar.words:gmatch("%S+") do grammar.keywords[word] = true end
end

local function scan(language, line, state)
  if #line > 4096 then return { { kind = "plain", text = line } } end
  local spans, i = {}, 1
  local function emit(kind, last)
    local previous = spans[#spans]
    if previous and previous.kind == kind then
      previous.last = last
    else
      spans[#spans + 1] = { kind = kind, first = i, last = last }
    end
    i = last + 1
  end
  local function open(kind, prefix, delimiter, escaped)
    state.kind, state.delimiter, state.escaped = kind, delimiter, escaped
    emit(kind, i + #prefix - 1)
  end
  local function finish()
    local at = i
    while true do
      local first, last = line:find(state.delimiter, at, true)
      if not first then emit(state.kind, #line); return end
      local back = first - 1
      while state.escaped and back >= i and line:sub(back, back) == "\\" do back = back - 1 end
      if (first - back) % 2 == 1 then
        emit(state.kind, last)
        state.delimiter = nil
        return
      end
      at = first + 1
    end
  end

  while i <= #line do
    local lang = state.depth and "ex" or language
    local grammar = languages[lang]
    local char = line:sub(i, i)
    local pair = line:sub(i, i + 1)
    local space = line:match("^%s+", i)
    if state.delimiter then
      finish()
    elseif space then
      emit("plain", i + #space - 1)
    elseif lang == "heex" and line:sub(i, i + 3) == "<!--" then
      open("comment", "<!--", "-->")
    elseif lang == "heex" and char == "{" then
      state.depth = 1
      emit("keyword", i)
    elseif lang == "heex" then
      local tag = line:match("^</?[.%w_:-]+", i)
      local attr = line:match("^[%w_:-]+=", i)
      if tag then emit("call", i + #tag - 1)
      elseif attr then emit("attribute", i + #attr - 1)
      elseif char == '"' or char == "'" then open("string", char, char)
      else emit("plain", i) end
    elseif state.depth and (char == "{" or char == "}") then
      state.depth = state.depth + (char == "{" and 1 or -1)
      if state.depth == 0 then state.depth = nil end
      emit("keyword", i)
    elseif lang == "lua" and line:sub(i, i + 3) == "--[[" then
      open("comment", "--[[", "]]")
    elseif lang == "lua" and pair == "[[" then
      open("string", pair, "]]")
    elseif lang == "ts" and pair == "/*" then
      open("comment", pair, "*/")
    elseif line:sub(i, i + #grammar.comment - 1) == grammar.comment then
      emit("comment", #line)
    elseif lang == "ex" and line:sub(i, i + 2) == '"""' then
      open("string", '"""', '"""', true)
    elseif char == '"' or char == "'" or (lang == "ts" and char == "`") then
      open("string", char, char, true)
    else
      local word = line:match("^[%a_][%w_]*", i)
      local number = line:match("^%d+", i)
      local atom = lang == "ex" and line:match("^[:@][%a_][%w_]*", i)
      if word then
        local last = i + #word - 1
        local kind = grammar.keywords[word] and "keyword" or line:match("^%s*%(", last + 1) and "call" or "plain"
        emit(kind, last)
      elseif atom then emit("attribute", i + #atom - 1)
      elseif number then emit("number", i + #number - 1)
      else emit("plain", i) end
    end
  end
  for _, span in ipairs(spans) do
    span.text = line:sub(span.first, span.last)
  end
  return spans
end

return scan
