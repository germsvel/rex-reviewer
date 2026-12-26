-- All paths come from Git and are passed back as literal argv entries.
local git = {}
local max_bytes = 1024 * 1024

local function run(root, args, allowed_exit)
  local argv = { "git", "--no-optional-locks", "--literal-pathspecs", "-c", "color.ui=false" }
  for _, arg in ipairs(args) do argv[#argv + 1] = arg end
  local result, err = rex.exec(argv, { cwd = root, timeout = 5, stdin = "", env = { LC_ALL = "C" } })
  if not result then error(err, 0) end
  if result.timed_out then error("Git timed out. Press r to retry.", 0) end
  if not result.ok and (not allowed_exit or result.code ~= allowed_exit) then
    error(result.stderr ~= "" and result.stderr or "Git command failed", 0)
  end
  return result.stdout
end

-- Unlike the common Git directory, this is unique to a linked worktree.
function git.draft_path(root)
  local dir = run(root, { "rev-parse", "--absolute-git-dir" }):gsub("\n$", "")
  return dir .. "/rex-reviewer.json"
end

local function default_ref(tips, defaults)
  if defaults.origin then return defaults.origin end
  local remote, target = next(defaults)
  if remote and not next(defaults, remote) then return target end
  for _, name in ipairs({ "main", "master" }) do
    local origin, local_ref = "refs/remotes/origin/" .. name, "refs/heads/" .. name
    if tips[origin] then return origin end
    if tips[local_ref] then return local_ref end
  end
  error("No default branch · Shift+B to set a base", 0)
end

-- User input is a lookup key, never a Git option or revision expression.
local function named_ref(tips, name)
  if tips[name] then return name end
  local local_ref, remote_ref = "refs/heads/" .. name, "refs/remotes/" .. name
  if tips[local_ref] and tips[remote_ref] then error("Ambiguous base · use refs/heads/ or refs/remotes/", 0) end
  if tips[local_ref] then return local_ref end
  if tips[remote_ref] then return remote_ref end
  error("Unknown base branch: " .. name, 0)
end

local function branch_base(root, head, override)
  if not head then error("Branch review needs a first commit", 0) end
  local refs = run(root, { "for-each-ref", "--format=%(refname) %(objectname) %(symref)", "refs/heads", "refs/remotes" })
  local tips, defaults = {}, {}
  for line in refs:gmatch("[^\n]+") do
    local ref, oid, target = line:match("^(%S+) (%x+) (.*)$")
    tips[ref] = oid
    local remote = ref:match("^refs/remotes/(.+)/HEAD$")
    if remote and target ~= "" then defaults[remote] = target end
  end

  local ref = override and named_ref(tips, override) or default_ref(tips, defaults)
  if not tips[ref] then error("Missing base · Shift+B to set a base", 0) end
  local name = ref:match("^refs/heads/(.+)$") or ref:match("^refs/remotes/(.+)$")
  local base = run(root, { "merge-base", head, tips[ref] }, 1):match("%x+")
  if not base then error("No common ancestor with " .. name .. " · Shift+B to change base", 0) end
  return base, name
end

local function head(root)
  return run(root, { "rev-parse", "--verify", "--quiet", "HEAD" }, 1):match("%x+")
end

local function empty_tree(root)
  return run(root, { "hash-object", "-t", "tree", "--stdin" }):match("%x+")
end

-- Follow the first parent so neighboring rows always form a linear range.
-- Pin the next page to a commit, even if HEAD moves while browsing.
function git.history(root, start)
  start = start or head(root)
  if not start then return {} end
  local log = run(root, { "log", "--first-parent", "--no-show-signature", "-101", "--format=%H%x09%as%x09%s", start, "--" })
  local entries = {}
  for line in log:gmatch("[^\n]+") do
    local id, date, subject = line:match("^(%x+)\t([^\t]*)\t(.*)$")
    assert(id, "Unexpected Git log entry")
    if #entries == 100 then return entries, id end
    entries[#entries + 1] = { id = id, date = date, subject = subject }
  end
  return entries
end

function git.selection(entries, anchor, cursor)
  local newest = entries[math.min(anchor, cursor)].id
  local oldest = entries[math.max(anchor, cursor)].id
  local label = newest:sub(1, 8)
  if oldest ~= newest then label = oldest:sub(1, 8) .. " through " .. label end
  return { oldest = oldest, tip = newest, label = label }
end

local function comparison(root, scope)
  if scope and scope.tip then
    -- Read the actual first parent: a shallow boundary is not a root commit.
    local commit = run(root, { "cat-file", "commit", scope.oldest })
    local parent = commit:match("^tree %x+\nparent (%x+)\n")
    return parent or empty_tree(root), scope.tip
  end
  if scope then
    local base, against = branch_base(root, head(root), scope.against)
    return base, nil, against
  end
  return head(root) or empty_tree(root)
end

function git.changes(root, scope)
  local base, tip, against = comparison(root, scope)
  local files = {}
  local args = { "diff", "--no-ext-diff", "--no-textconv", "--no-renames", "--raw", "--no-abbrev", "-z", base }
  if tip then args[#args + 1] = tip end
  args[#args + 1] = "--"
  local raw = run(root, args)
  local fields = raw:gmatch("[^%z]+")
  for header in fields do
    local mode, target, blob, after, status = header:match("^:(%d+) (%d+) (%x+) (%x+) (%u)")
    assert(status, "Unexpected Git status: " .. header)
    files[#files + 1] = { path = fields(), status = status, blob = blob, tip = tip, after = after,
      submodule = mode == "160000" or target == "160000" }
  end
  if not tip then
    local others = run(root, { "ls-files", "--others", "--exclude-standard", "-z" })
    for path in others:gmatch("[^%z]+") do
      files[#files + 1] = { path = path, status = "?" }
    end
  end
  table.sort(files, function(a, b) return a.path < b.path end)
  return { files = files, base = base, against = against }
end

function git.patch_text(root, base, file)
  if file.submodule or file.path:sub(-1) == "/" then return nil, "Nested repository" end
  if file.tip then
    if not file.after:match("^0+$") and tonumber(run(root, { "cat-file", "-s", file.after })) > max_bytes then
      return nil, "File exceeds 1 MiB"
    end
  else
    local stat = rex.fs.stat(root .. "/" .. file.path)
    if stat and stat.kind == "directory" then return nil, "Directory or nested repository" end
    if stat and stat.size > max_bytes then return nil, "File exceeds 1 MiB" end
  end
  local blob = file.blob
  if blob and not blob:match("^0+$") then
    local size = run(root, { "cat-file", "-s", blob })
    if tonumber(size) > max_bytes then return nil, "Original file exceeds 1 MiB" end
  end
  local args = { "diff", "--no-color", "--no-renames", "--no-ext-diff", "--no-textconv", "--unified=3" }
  local untracked = file.status == "?"
  local tail = { base, "--", file.path }
  if file.tip then tail = { base, file.tip, "--", file.path }
  elseif untracked then tail = { "--no-index", "--", "/dev/null", file.path } end
  for _, arg in ipairs(tail) do args[#args + 1] = arg end
  local patch = run(root, args, untracked and 1 or nil)
  if patch == "" then return nil, "No changes left. Press r to refresh." end
  if patch:find("\nBinary files ", 1, true) or patch:find("\0", 1, true) then return nil, "Binary file" end
  if not patch:find("\n@@ ", 1, true) then
    return nil, patch:match("old mode [^\n]+\nnew mode [^\n]+") or "Empty file or metadata-only change"
  end
  local _, lines = patch:gsub("\n", "")
  if lines > 20000 then return nil, "Diff exceeds 20,000 lines" end
  return patch
end

function git.patch(root, base, file, previous)
  local text, reason = git.patch_text(root, base, file)
  if not text or text == previous then return text, reason end
  if not file.blob or file.blob:match("^0+$") then return text, "" end
  return text, run(root, { "cat-file", "blob", file.blob })
end

-- Only the reviewer supplies blob IDs, taken from the pinned raw diff.
function git.blob(root, id)
  assert(tonumber(run(root, { "cat-file", "-s", id })) <= max_bytes, "File exceeds 1 MiB")
  local text = run(root, { "cat-file", "blob", id })
  assert(not text:find("%z"), "Binary file")
  return text
end

-- An agent may point outside the current diff, but not outside the worktree
-- or into ignored files. Resolve symlinks before asking Git about the path.
function git.source(root, path)
  assert(type(path) == "string" and path ~= "" and not path:find("%c") and path:sub(1, 1) ~= "/",
    "Use a worktree-relative file path")
  for part in path:gmatch("[^/]+") do
    assert(part ~= "." and part ~= "..", "Use a worktree-relative file path")
  end
  local dir = assert(rex.fs.realpath(root))
  local full = dir .. "/" .. path
  assert(rex.fs.realpath(full) == full, "Missing file or symlink")
  local stat = rex.fs.stat(full)
  assert(stat and stat.kind == "file", "Expected a regular file")
  assert(stat.size <= max_bytes, "File exceeds 1 MiB")
  local listed = run(root, { "ls-files", "--cached", "--others", "--exclude-standard", "-z", "--", path })
  assert(listed:match("^([^%z]+)") == path, "File is ignored or outside this worktree")
  local text = assert(rex.fs.read(full))
  assert(not text:find("%z"), "Binary file")
  return text
end

return git
