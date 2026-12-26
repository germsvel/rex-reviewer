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

function git.changes(root)
  local base = run(root, { "rev-parse", "--verify", "--quiet", "HEAD" }, 1):match("%x+")
  if not base then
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
  return { files = files, base = base }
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
