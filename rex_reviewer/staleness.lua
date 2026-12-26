local git = require "rex_reviewer.git"
local patch = require "rex_reviewer.patch"
local staleness = {}

-- Compare at the saved coordinates. The reading cursor may follow a moved
-- line, but a comment must never silently attach itself to a new location.
local function matches_source(draft, lines)
  local number = draft.new
  for line in draft.snippet:gmatch("[^\n]+") do
    if line:sub(1, 1) ~= "-" then
      if lines[number] ~= line:sub(2) then return false end
      number = number + 1
    end
  end
  return number == draft.new_end + 1
end

local function matches_deletions(draft, removed)
  local number = draft.old
  for line in draft.snippet:gmatch("[^\n]+") do
    local mark = line:sub(1, 1)
    if mark == "-" and removed[number] ~= line:sub(2) then return false end
    if mark ~= "+" then number = number + 1 end
  end
  return true
end

local function source_lines(root, path)
  local text = git.source(root, path)
  if text ~= "" and text:sub(-1) ~= "\n" then text = text .. "\n" end
  local lines = {}
  for line in text:gmatch("([^\n]*)\n") do lines[#lines + 1] = line end
  return lines
end

local function removed_lines(root, path, base)
  local text = git.patch_text(root, base, { path = path })
  local removed = {}
  if not text then return removed end
  -- After a staged deletion Git still reports the file as deleted even if
  -- another process has recreated it as an untracked file.
  if text:find("\ndeleted file mode ", 1, true) and rex.fs.exists(root .. "/" .. path) then return removed end
  for _, row in ipairs(patch.parse(text)) do
    if row.mark == "-" then removed[row.old] = row.text end
  end
  return removed
end

-- Check each commented file only once per pass. The result lives in the
-- view, not in the shared JSON file, and disappears if the code is restored.
function staleness.check(root, items)
  local sources, deletions, stale = {}, {}, {}
  for _, draft in ipairs(items) do
    if not draft.revision then
      local path = draft.path
      if draft.new then
        if not sources[path] then
          local ok, lines = pcall(source_lines, root, path)
          sources[path] = ok and lines or {}
        end
        if not matches_source(draft, sources[path]) then stale[draft] = true end
      end
      if draft.old then
        local base = draft.base or "HEAD"
        local key = base .. ":" .. path
        if not deletions[key] then
          local ok, removed = pcall(removed_lines, root, path, base)
          deletions[key] = ok and removed or {}
        end
        if not matches_deletions(draft, deletions[key]) then stale[draft] = true end
      end
    end
  end
  return stale
end

return staleness
