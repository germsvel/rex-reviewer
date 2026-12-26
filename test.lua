-- Run from this checkout with `rex do ./test.lua` on a local development server.
local git = require "rex_reviewer.git"
local patch = require "rex_reviewer.patch"

local function exec(argv, cwd)
  local result, err = rex.exec(argv, { cwd = cwd, timeout = 5, env = {
    GIT_CONFIG_GLOBAL = "/dev/null", GIT_CONFIG_NOSYSTEM = "1", GIT_DIR = false,
    GIT_WORK_TREE = false, GIT_INDEX_FILE = false,
  } })
  assert(result and result.ok, err or result.stderr)
  return result.stdout
end

local root = exec({ "mktemp", "-d" }):gsub("\n$", "")
assert(root:match("^/"))
local function write(path, contents)
  assert(rex.fs.write(root .. "/" .. path, contents))
end

local function review()
  local changes = git.changes(root)
  local by_path = {}
  for _, file in ipairs(changes.files) do
    local diff, source = git.patch(root, changes.base, file)
    if diff then
      file.rows = patch.parse(diff)
      local more = patch.colorize(file.path, file.rows, source)
      while more() do end
    else
      file.message = source
    end
    assert(not by_path[file.path], file.path)
    by_path[file.path] = file
  end
  return by_path
end

local function test()
  exec({ "git", "init", "-q" }, root)
  assert(#git.changes(root).files == 0)
  local context = "--[[\n1\n2\n3\n4\n5\n"
  local tail = "\n]]\n" .. ("-- gap\n"):rep(10)
  write("sample.lua", context .. "removed" .. tail .. "local one = 1\n")
  write("deleted.ex", "def gone(), do: :ok\n")
  write(".gitignore", "ignored\n")
  exec({ "git", "add", "." }, root)
  assert(review()["sample.lua"].status == "A")
  exec({ "git", "-c", "user.name=Fixture", "-c", "user.email=test@example.org", "commit", "-qm", "Fixture" }, root)
  assert(#git.changes(root).files == 0)

  write("sample.lua", context .. "added" .. tail .. "local one = 1\n")
  write("staged.ts", "interface User {}\n")
  exec({ "git", "add", "." }, root)
  write("sample.lua", context .. "added" .. tail .. "local two = 2\n")
  exec({ "git", "rm", "-q", "deleted.ex" }, root)
  write("ignored", "private")
  write("-file [1] café.txt", "--- plain text")
  write("image.bin", "binary\0data")
  write("blank", "")
  local files = review()
  assert(not files.ignored)
  assert(files["image.bin"].message == "Binary file")
  assert(files.blank.message:find("Empty"))
  local other = files["-file [1] café.txt"]
  assert(other.status == "?" and other.rows[2].text == "--- plain text")
  assert(other.rows[2].new == 1 and not other.rows[2].old and not other.rows[2].tokens)
  local deleted = files["deleted.ex"].rows[2]
  assert(deleted.old == 1 and not deleted.new and deleted.tokens[1] == "keyword")
  assert(files["staged.ts"].rows[2].tokens[3] == "keyword2")

  local scan = require("rex_reviewer.highlight")("example.ex")
  scan('~H"""')
  local expression = scan('<p>{greet(@user.name)}</p>')
  local kinds = {}
  for i = 1, #expression, 2 do kinds[expression[i + 1]] = expression[i] end
  assert(kinds.p == "function" and kinds.greet == "function" and kinds["@user"] == "keyword2")
  scan('"""')
  assert(scan("def next(), do: :ok")[1] == "keyword")
  local found = {}
  for _, row in ipairs(files["sample.lua"].rows) do found[row.text] = row end
  assert(found.removed.tokens[1] == "comment" and found.added.tokens[1] == "comment")
  assert(found["local two = 2"].new == 19 and found["local two = 2"].tokens[1] == "keyword")
end

local function cleanup(dir)
  for _, entry in ipairs(assert(rex.fs.list(dir))) do
    local path = dir .. "/" .. entry.name
    if entry.kind == "directory" then cleanup(path) else assert(rex.fs.remove(path)) end
  end
  assert(rex.fs.remove(dir))
end

local ok, err = pcall(test)
cleanup(root)
assert(ok, tostring(err))
return "Review checks passed"
