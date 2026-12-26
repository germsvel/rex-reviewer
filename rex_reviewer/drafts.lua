local git = require "rex_reviewer.git"
local drafts = {}

local function read(path)
  if not rex.fs.exists(path) then return nil end
  return assert(rex.fs.read(path))
end

local function valid_range(first, last)
  return type(first) == "number" and type(last) == "number" and first > 0 and last >= first
end

local function decode(raw)
  assert(raw:match("^%s*%["))
  local items = assert(rex.json.decode(raw))
  for _, item in ipairs(items) do
    assert(type(item.path) == "string" and type(item.note) == "string")
    assert(item.revision == nil or type(item.revision) == "string")
    assert(item.base == nil or (type(item.base) == "string" and item.base:match("^%x+$")))
    assert(type(item.snippet) == "string" and item.snippet:match("^[ +%-]"))
    if item.old then assert(valid_range(item.old, item.old_end)) end
    if item.new then assert(valid_range(item.new, item.new_end)) end
    local mark = item.snippet:sub(1, 1)
    if mark == "-" then assert(item.old)
    elseif mark == "+" then assert(item.new)
    else assert(item.new or item.old) end
  end
  return items
end

function drafts.load(root)
  local path = git.draft_path(root)
  local raw = read(path)
  local items = {}
  if raw then
    local ok, result = pcall(decode, raw)
    if not ok then error("Cannot read drafts: " .. path, 0) end
    items = result
  end
  return { path = path, raw = raw, items = items }
end

-- Commit a replacement list only after the disk write succeeds. mktemp
-- creates a private file beside the destination so rename is atomic.
function drafts.save(store, items)
  local raw = #items > 0 and rex.json.encode(items) or "[]"
  local temp, err = rex.exec({ "mktemp", store.path .. ".XXXXXX" }, { timeout = 5 })
  assert(temp and temp.ok, err or "Cannot create temporary draft file")
  local path = temp.stdout:gsub("\n$", "")
  local ok, failure = pcall(function()
    assert(rex.fs.write(path, raw))
    assert(read(store.path) == store.raw, "Drafts changed in another view. Refresh with r")
    assert(os.rename(path, store.path))
  end)
  if not ok then rex.fs.remove(path); error(failure, 0) end
  store.raw, store.items = raw, items
end

return drafts
