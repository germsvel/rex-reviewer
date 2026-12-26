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

-- A branch scope includes committed work and the same local edits as the
-- default scope. Pin the merge base for both the file list and lazy patches.
function git.changes(root, branch)
  local base = run(root, { "rev-parse", "--verify", "--quiet", "HEAD" }, 1):match("%x+")
  local against
  if branch then
    base, against = branch_base(root, base, branch.against)
  elseif not base then
    -- Git recognizes the empty tree without writing an object, including in SHA-256 repos.
    base = run(root, { "hash-object", "-t", "tree", "--stdin" }):match("%x+")
  end
  local files = {}
  local raw = run(root, { "diff", "--no-ext-diff", "--no-textconv", "--no-renames", "--raw", "--no-abbrev", "-z", base, "--" })
  local fields = raw:gmatch("[^%z]+")
  for header in fields do
    local mode, target, blob, status = header:match("^:(%d+) (%d+) (%x+) %x+ (%u)")
    assert(status, "Unexpected Git status: " .. header)
    files[#files + 1] = { path = fields(), status = status, blob = blob,
      submodule = mode == "160000" or target == "160000" }
  end
  local others = run(root, { "ls-files", "--others", "--exclude-standard", "-z" })
  for path in others:gmatch("[^%z]+") do
    files[#files + 1] = { path = path, status = "?" }
  end
  table.sort(files, function(a, b) return a.path < b.path end)
  return { files = files, base = base, against = against }
end

function git.patch(root, base, file)
  if file.submodule or file.path:sub(-1) == "/" then return nil, "Nested repository" end
  local stat = rex.fs.stat(root .. "/" .. file.path)
  if stat and stat.kind == "directory" then return nil, "Directory or nested repository" end
  if stat and stat.size > max_bytes then return nil, "File exceeds 1 MiB" end
  local blob = file.blob
  if blob and not blob:match("^0+$") then
    local size = run(root, { "cat-file", "-s", blob })
    if tonumber(size) > max_bytes then return nil, "Original file exceeds 1 MiB" end
  end
  local args = { "diff", "--no-color", "--no-renames", "--no-ext-diff", "--no-textconv", "--unified=3" }
  local untracked = file.status == "?"
  local tail = untracked and { "--no-index", "--", "/dev/null", file.path } or { base, "--", file.path }
  for _, arg in ipairs(tail) do args[#args + 1] = arg end
  local patch = run(root, args, untracked and 1 or nil)
  if patch == "" then return nil, "No changes left. Press r to refresh." end
  if patch:find("\nBinary files ", 1, true) or patch:find("\0", 1, true) then return nil, "Binary file" end
  if not patch:find("\n@@ ", 1, true) then
    return nil, patch:match("old mode [^\n]+\nnew mode [^\n]+") or "Empty file or metadata-only change"
  end
  local _, lines = patch:gsub("\n", "")
  if lines > 20000 then return nil, "Diff exceeds 20,000 lines" end
  local original = ""
  if blob and not blob:match("^0+$") then original = run(root, { "cat-file", "blob", blob }) end
  return patch, original
end

return git
