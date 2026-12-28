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

-- The fake terminal never calls Rex input. Only the worktrees and drafts are real.
local function test_delivery(block)
  local agents = require "rex_reviewer.agents"
  local delivery = require "rex_reviewer.delivery"
  local drafts = require "rex_reviewer.drafts"
  local c = block.cache
  local proc = { name = "node", script = "/bin/pi", pid = 42, cwd = root }
  local record = { app = "pi", owner = { name = "node", pid = 42 }, state = "done", updated_at = "before" }
  local terminal = "com.superlogical.terminal"
  local panes = {
    { block_id = "agent", creator_name = terminal, placement = "placed" },
    { block_id = "remote", creator_name = terminal, placement = "placed", host = "remote" },
  }
  local bracketed, acknowledged, writes = true, false, 0
  local submitted, focused
  local function call(creator, method, args)
    assert(creator == terminal and (args.block_id == "agent" or args.block_id == "other"))
    if method == "program_status" then return { records = { record } } end
    if method == "process" then return { foreground = proc } end
    if method == "modes" then return { modes = { { name = "bracketed_paste", set = bracketed } } } end
    if #args.parts == 2 then
      submitted = args.parts
      return { bytes_written = #args.parts[1].paste + 13 }
    end
    writes = writes + 1
    assert(method == "input" and #args.parts == 1)
    local part = args.parts[1]
    assert(not part.text and not part.key and not part.paste:find("%c"))
    assert(part.paste:find("Keep it.", 1, true) and part.paste:find("Why?", 1, true))
    assert(part.paste:find("-removed\\n+added", 1, true))
    if acknowledged then return { bytes_written = #part.paste + 12 } end
  end
  local function list() return agents.list(c.store.path, nil, panes, call) end
  proc.cwd = root .. "/linked"
  assert(#list() == 0)
  proc.cwd = root
  assert(#list() == 1)
  proc.argv0, proc.script = "pi", "/bin/server.js"
  assert(#list() == 0) -- a title cannot override a conflicting script
  proc.script, proc.path = nil, "/bin/node"
  proc.argv0 = "node"
  assert(#list() == 0)
  proc.argv0 = "pi"
  record.owner.pid = 99
  assert(#list() == 0)
  record.owner.pid = proc.pid
  proc.name, record.owner.name = "zsh", "zsh"
  assert(#list() == 0)
  proc.name, record.owner.name = "node", "node"
  local targets = list()
  assert(#targets == 1)
  function block:redraw() end
  local function focus(args) focused = args.block_id; return {} end
  local function attempt(count, expected_writes, focus_block)
    c.picker = { targets = targets, index = 1 }
    delivery.confirm(block, call, focus_block or focus)
    if count > 0 then assert(not focused) end
    assert(writes == expected_writes and not c.picker and not c.sending)
    assert(#drafts.load(root).items == count and #c.store.items == count)
  end
  proc.argv0 = "server"
  attempt(2, 0) -- the foreground title changed after opening the picker
  proc.argv0 = "pi"
  local other = drafts.load(root)
  drafts.save(other, { other.items[1] })
  c.picker = { targets = targets, index = 1 }
  delivery.confirm(block, call, focus)
  assert(not focused and writes == 0 and #drafts.load(root).items == 1)
  drafts.save(other, c.store.items)
  c.store = drafts.load(root)
  local prompts, listings = 0, 0
  local session = {
    list_blocks = function()
      assert(not c.prompting and prompts > 0)
      listings = listings + 1
      return { blocks = panes }
    end,
    focus_block = focus,
  }
  function block:input()
    assert(c.prompting and not c.picker)
    prompts = prompts + 1
    return self.answer
  end
  c.pending = nil
  c.source = { path = "other.lua", anchor = 1, cursor = 2, rows = {
    { new = 5, mark = " ", text = "a" }, { new = 6, mark = " ", text = "b" },
  } }
  local function ask(answer)
    block.answer = answer
    delivery.ask(block, session, call)
    assert(not c.prompting)
  end
  local raw = c.store.raw
  ask(nil)
  ask("  ")
  assert(listings == 0 and not submitted and not focused and not c.picker)
  local original = panes
  panes = {}
  ask("Anyone?")
  assert(c.notice:find("No agents") and not submitted and not c.picker)
  panes = original
  record.state = "blocked"
  ask("Explain this")
  assert(not submitted and not focused)
  attempt(2, 0)
  record.state = "done"
  ask("Explain this")
  assert(focused == "agent" and submitted[2].key == "enter")
  assert(submitted[1].paste == 'Question about other.lua:5-6: Explain this (code: " a\\n b")')
  assert(not c.picker and c.store.raw == raw and drafts.load(root).raw == raw)
  submitted, focused = nil, nil
  panes[3] = { block_id = "other", creator_name = terminal, placement = "placed" }
  ask("Why?")
  assert(c.picker and #c.picker.targets == 2 and not submitted and not focused)
  local composed = prompts
  c.picker.index = 2
  delivery.confirm(block, call, session.focus_block)
  assert(prompts == composed and focused == "other" and submitted[1].paste:find("Why?", 1, true))
  submitted, focused = nil, nil
  ask("Still there?")
  panes[3] = nil
  delivery.refresh(block, session, call)
  assert(#c.picker.targets == 1 and not submitted and not focused)
  delivery.confirm(block, call, session.focus_block)
  assert(focused == "agent" and submitted[1].paste:find("Still there?", 1, true))
  assert(c.store.raw == raw and drafts.load(root).raw == raw)
  submitted, focused, c.source = nil, nil, nil
  proc.pid, record.owner.pid = 43, 43
  attempt(2, 0)
  proc.pid, record.owner.pid = 42, 42
  proc.cwd = root .. "/linked"
  attempt(2, 0)
  proc.cwd, bracketed = root, false
  attempt(2, 0)
  bracketed = true
  attempt(2, 1) -- no receipt, no automatic retry
  acknowledged = true
  local batch = c.store.items
  attempt(0, 2)
  assert(not submitted and focused == "agent")

  -- Losing the pane after a confirmed paste must not encourage a retry.
  focused = nil
  drafts.save(c.store, batch)
  attempt(0, 3, function() error("pane closed") end)
  assert(not submitted and c.notice:find("Pasted, not submitted") and c.notice:find("could not focus"))
end

local function test_comments(files)
  local comments = require "rex_reviewer.comments"
  local drafts = require "rex_reviewer.drafts"
  local feedback = require "rex_reviewer.feedback"
  local modified = files["sample.lua"]
  local rows = modified.rows
  local index
  for i, row in ipairs(rows) do if row.text == "added" then index = i end end
  assert(not comments.capture(modified.path, rows, 1, 1))
  assert(not comments.capture(modified.path, rows, index, #rows))

  -- Drive the same handlers as the block, replacing only input and clipboard.
  local c = { focus = "diff", files = { modified, files["deleted.ex"] }, index = 1, rows = rows, cursor = index }
  local block = { cache = c, options = { root = root } }
  function block:input(options) self.initial = options.text; return self.answer end
  function block:copy(text) self.clipboard = text end
  feedback.select(block)
  c.cursor = index - 1
  feedback.add(block)
  assert(#drafts.load(root).items == 0 and c.anchor == index)
  block.answer = "Keep this?"
  feedback.add(block)
  assert(not c.anchor and #c.store.items == 1)
  local stale = drafts.load(root)
  c.index, c.rows, c.cursor = 2, files["deleted.ex"].rows, 2
  block.answer = "Why?"
  feedback.add(block)
  assert(not pcall(drafts.save, stale, {}))

  -- A fresh view can manage saved feedback even with no visible changes.
  c = {}
  block.cache = c
  feedback.pending(block)
  assert(#c.store.items == 2 and c.stale_count == 0)
  write("deleted.ex", "def gone(), do: :ok\n")
  feedback.check(block)
  assert(c.stale[c.store.items[2]] and not c.stale[c.store.items[1]])
  assert(rex.fs.remove(root .. "/deleted.ex"))
  feedback.check(block)
  assert(c.stale_count == 0)
  block.answer = "Keep it."
  feedback.edit(block)
  assert(block.initial == "Keep this?")
  feedback.copy(block, false)
  local expected = "sample.lua:old 7, new 7\n-removed\n+added\nKeep it."
  assert(block.clipboard == expected)
  feedback.copy(block, true)
  assert(block.clipboard == expected .. "\n\ndeleted.ex:old 1\n-def gone(), do: :ok\nWhy?")
  feedback.delete(block)
  feedback.cancel(block)
  assert(c.pending and #drafts.load(root).items == 2)
  local batch = c.store.items
  feedback.delete(block)
  feedback.delete(block)
  assert(#drafts.load(root).items == 1 and c.store.items[1].path == "deleted.ex")

  exec({ "git", "worktree", "add", "--detach", "-q", "linked" }, root)
  assert(#drafts.load(root .. "/linked").items == 0)
  assert(#drafts.load(root).items == 1)
  feedback.delete(block)
  feedback.delete(block)
  assert(#drafts.load(root).items == 0)
  drafts.save(c.store, batch)
  test_delivery(block)
  write(".git/rex-reviewer.json", "invalid")
  assert(not pcall(drafts.load, root))
  assert(rex.fs.read(c.store.path) == "invalid")
end

local function source_block(dir, files, index, base, scope)
  local file = files[index]
  local c = { focus = "diff", files = files, index = index, base = base, scope = scope,
    rows = file.rows or patch.parse(git.patch(dir, base, file)), cursor = 2, offset = 0 }
  local block = { cache = c, options = { root = dir } }
  function block:redraw() end
  function block:after(_, run) run() end
  function block:input() return "Check context" end
  return block
end

local function test_history(dir)
  local history = git.history(dir)
  assert(#history == 2 and history[1].subject == "Feature")
  assert(history[2].subject == "Common ancestor")
  local single = git.selection(history, 1, 1)
  local changes = git.changes(dir, single)
  assert(#changes.files == 2 and changes.files[2].path == "committed")
  assert(changes.base == history[2].id and changes.files[1].status == "M")
  local diff, original = git.patch(dir, changes.base, changes.files[1])
  assert(original == "return 1\n" and diff:find("+return 2", 1, true))
  assert(not diff:find("return 3", 1, true))

  local navigation = require "rex_reviewer.navigation"
  local review = require "rex_reviewer.review"
  local feedback = require "rex_reviewer.feedback"
  local editor = require "rex_reviewer.editor"
  local block = source_block(dir, changes.files, 1, changes.base, single)
  local c = block.cache
  review.toggle(block)
  assert(c.source.rows[1].text == "return 1" and c.source.rows[1].old == 1)
  local old = feedback.selection(c)
  assert(old.old == 1 and not old.new and old.revision == single.label)
  review.toggle(block)
  assert(not c.source and c.cursor == 2)
  c.cursor = 3
  assert(not pcall(editor.target, c, dir))
  review.toggle(block)
  navigation.refresh(block, true)
  assert(not pcall(editor.target, c, dir))
  assert(c.source.rows[1].text == "return 2" and c.source.rows[1].new == 1)
  assert(feedback.selection(c).revision == single.label)
  navigation.show(block, { path = "code.lua", line = 1 })
  assert(c.source.rows[1].text == "return 3" and not feedback.selection(c).revision)
  assert(editor.target(c, dir) == dir .. "/code.lua")
  navigation.back(block)
  assert(c.source.rows[1].text == "return 2" and feedback.selection(c).revision == single.label)
  review.toggle(block)
  assert(not c.source and c.cursor == 3)

  local initial = git.changes(dir, git.selection(history, 2, 2))
  assert(#initial.files == 1 and initial.files[1].status == "A")
  local range = git.selection(history, 2, 1)
  assert(range.label == git.selection(history, 1, 2).label)
  local both = git.changes(dir, range)
  assert(#both.files == 2 and both.files[1].status == "A")
  local combined, before = git.patch(dir, both.base, both.files[1])
  assert(before == "" and combined:find("+return 2", 1, true))

  local comments = require "rex_reviewer.comments"
  local item = { path = "code.lua", revision = range.label, new = 1, new_end = 1,
    snippet = "+return 2", note = "Why?" }
  assert(comments.batch({ item }):find(range.label, 1, true))
  assert(not next(comments.markers({ item }, item.path)))
  assert(next(comments.markers({ item }, item.path, range.label)))

  -- The selected range stays fixed even after the working tree is committed.
  exec({ "git", "add", "." }, dir)
  exec({ "git", "-c", "user.name=Fixture", "-c", "user.email=test@example.org", "commit", "-qm", "Later" }, dir)
  assert(#git.changes(dir, range).files == 2)
  assert(git.history(dir)[1].subject == "Later")
  exec({ "git", "-c", "user.name=Fixture", "-c", "user.email=test@example.org", "merge", "-q", "--no-edit", "trunk" }, dir)
  local merged = git.history(dir)
  assert(#merged == 4 and merged[2].subject == "Later")
  local merge = git.changes(dir, git.selection(merged, 1, 1))
  assert(#merge.files == 1 and merge.files[1].path == "upstream")
end

local function test_full_source(files)
  local navigation = require "rex_reviewer.navigation"
  local review = require "rex_reviewer.review"
  local feedback = require "rex_reviewer.feedback"
  local drafts = require "rex_reviewer.drafts"
  local comments = require "rex_reviewer.comments"
  local base = git.changes(root).base
  local block = source_block(root, { files["sample.lua"], files["deleted.ex"] }, 1, base)
  local c = block.cache
  local added
  for i, row in ipairs(c.rows) do if row.text == "added" then added = i end end
  c.cursor, c.offset = added, 8
  review.toggle(block)
  assert(c.source.cursor == 7 and c.source.offset == 8 and #c.source.rows == 19)
  assert(c.source.rows[7].tokens[1] == "comment")
  feedback.add(block)
  local marks = comments.markers(c.store.items, "sample.lua")
  assert(marks["7:+added"]) -- a source comment also marks the patch
  c.source.cursor = 1
  feedback.select(block)
  c.source.cursor = 2
  feedback.add(block)
  local item = drafts.load(root).items[2]
  assert(item.new == 1 and item.new_end == 2 and item.snippet == " --[[\n 1" and not item.old)
  assert(c.stale_count == 0)
  review.toggle(block)
  assert(not c.source and c.rows[c.cursor].new == 4 and c.notice:find("nearest"))
  review.toggle(block)
  c.source.cursor = 8
  review.toggle(block)
  assert(c.rows[c.cursor].new == 8)

  c.cursor = added - 1
  review.toggle(block)
  assert(c.source.rows[7].text == "removed" and c.source.rows[7].mark == "-")
  c.source.cursor = 1
  feedback.add(block)
  local context = drafts.load(root).items[3]
  assert(context.old == 1 and not context.new and context.base == base and context.snippet == " --[[")
  navigation.back(block)
  assert(c.cursor == added - 1 and not c.source)

  c.index, c.rows, c.cursor = 2, files["deleted.ex"].rows, 2
  review.toggle(block)
  assert(c.source.rows[1].old == 1 and feedback.selection(c).snippet == "-def gone(), do: :ok")
  review.toggle(block)
  assert(c.cursor == 2 and not c.source)
  drafts.save(c.store, {})
end

local function test_navigation()
  local navigation = require "rex_reviewer.navigation"
  local c = { focus = "diff", cursor = 3, anchor = 2, offset = 8, scope = { label = "historic" } }
  local block = { cache = c, options = { root = root } }
  function block:redraw() end
  function block:after(_, run) run() end
  navigation.show(block, { path = "sample.lua", line = 7, end_line = 8, explanation = "Look here" })
  assert(c.source.highlight and c.source.explanation == "Look here" and not c.store)
  assert(c.source.rows[7].tokens[1] == "comment" and c.source.end_line == 8)
  c.source.cursor, c.source.offset = 9, 16
  local other = "-file [1] café.txt"
  navigation.show(block, { path = other, line = 1, explanation = "Second" })
  navigation.dismiss(block)
  assert(not c.source.explanation and not c.source.highlight)
  assert(c.source.rows[1].text == "--- plain text")
  assert(not pcall(navigation.show, block, { path = other, line = 1, explanation = ("a"):rep(501) }))
  for _, path in ipairs({ "/etc/passwd", "../sample.lua", "ignored", ".git/config", "image.bin", "blank", "missing" }) do
    assert(not pcall(navigation.show, block, { path = path, line = 1 }), path)
  end
  for _, last in ipairs({ 0, 1.5, 2 }) do
    assert(not pcall(navigation.show, block, { path = other, line = 1, end_line = last }))
  end
  assert(c.source.path == other and #c.jumps == 1)
  navigation.back(block)
  assert(c.source.path == "sample.lua" and c.source.cursor == 9 and c.source.offset == 16)
  assert(not c.source.explanation and not c.source.highlight)
  navigation.back(block)
  assert(not c.source and c.cursor == 3 and c.offset == 8 and c.anchor == 2 and c.scope.label == "historic")
end

local function test_branch()
  local dir = root .. "/branch"
  exec({ "git", "init", "-q", "-b", "trunk", dir }, root)
  local function commit(message)
    exec({ "git", "add", "." }, dir)
    exec({ "git", "-c", "user.name=Fixture", "-c", "user.email=test@example.org", "commit", "-qm", message }, dir)
  end
  assert(not pcall(git.changes, dir, {}))
  write("branch/code.lua", "return 1\n")
  commit("Common ancestor")
  local fork = git.changes(dir).base
  assert(not pcall(git.changes, dir, {})) -- no known default
  assert(#git.changes(dir, { against = "trunk" }).files == 0)
  exec({ "git", "branch", "feature" }, dir)
  write("branch/upstream", "base-only change\n")
  commit("Advance trunk")
  exec({ "git", "switch", "-q", "feature" }, dir)
  write("branch/code.lua", "return 2\n")
  write("branch/committed", "feature change\n")
  commit("Feature")
  exec({ "git", "branch", "main" }, dir)
  assert(git.changes(dir, {}).against == "main")
  exec({ "git", "update-ref", "refs/remotes/origin/trunk", "trunk" }, dir)
  exec({ "git", "symbolic-ref", "refs/remotes/origin/HEAD", "refs/remotes/origin/trunk" }, dir)
  write("branch/code.lua", "return 3\n")
  write("branch/untracked", "not committed\n")
  local local_changes = git.changes(dir)
  assert(#local_changes.files == 2 and not local_changes.against)
  local changes = git.changes(dir, {})
  assert(changes.against == "origin/trunk" and changes.base == fork)
  assert(#changes.files == 3 and changes.files[1].path == "code.lua")
  assert(changes.files[2].path == "committed" and changes.files[3].status == "?")
  local diff, original = git.patch(dir, changes.base, changes.files[1])
  assert(original == "return 1\n" and diff:find("+return 3", 1, true))
  assert(git.changes(dir, { against = "main" }).base == local_changes.base)
  assert(git.changes(dir, { against = "origin/trunk" }).base == fork)
  exec({ "git", "branch", "origin/trunk" }, dir)
  assert(not pcall(git.changes, dir, { against = "origin/trunk" }))
  assert(git.changes(dir, { against = "refs/remotes/origin/trunk" }).base == fork)
  assert(git.changes(dir, { against = "refs/heads/origin/trunk" }).base == local_changes.base)
  assert(not pcall(git.changes, dir, { against = "main~1" }))
  assert(not pcall(git.changes, dir, { against = "--help" }))
  test_history(dir)
end

local function test_motions()
  local motion = require "rex_reviewer.motion"
  local rows = patch.parse("@@ -1,3 +1,3 @@\n-old.foo\n+new.foo\n same\n-last\n+end.foo\n@@ -9 +9 @@\n-x\n+y\n")
  local c = { focus = "diff", cursor = 1, rows = rows, file_search = {}, pending_search = {} }
  local block = { cache = c }
  function block:input() assert(c.prompting); return self.answer end
  function block:copy(text) self.copied = text end

  motion.change(block, 1, 2)
  assert(c.cursor == 5) -- adjacent deletions and additions form one change
  motion.change(block, 1, 1)
  assert(c.cursor == 8)
  motion.change(block, -1, 2)
  assert(c.cursor == 2)
  motion.edge(block, true)
  assert(c.cursor == #rows)
  motion.edge(block, false, 4)
  assert(c.cursor == 4)
  motion.edge(block, false)
  assert(c.cursor == 1)

  block.answer = ".foo"
  motion.search(block, true, 1, 1)
  assert(c.cursor == 2 and not c.prompting)
  motion.search(block, false, -1, 1)
  assert(c.cursor == 6)
  motion.search(block, false, 1, 2)
  assert(c.cursor == 3)
  block.answer = nil
  motion.search(block, true, 1, 1)
  assert(c.cursor == 3 and c.query == ".foo")

  c.source = { cursor = 1, rows = { { text = "same", new = 1 }, { text = "a.foo", new = 2 } } }
  motion.search(block, false, 1, 1)
  assert(c.source.cursor == 1 and c.notice:find("No search"))
  block.answer = "old.foo"
  motion.search(block, true, 1, 1)
  assert(c.notice:find("Not found") and c.cursor == 3)
  motion.yank(block, 2)
  assert(block.copied == "same\na.foo")
  c.source = nil
  c.focus, c.files, c.index = "files", { { path = "only.lua" } }, 1
  motion.search(block, true, 1, 1)
  assert(c.notice:find("Not found") and c.file_search.query == "old.foo")
  c.focus = "diff"
  motion.search(block, false, 1, 1)
  assert(c.cursor == 6 and c.query == ".foo")

  c.anchor, c.cursor = 4, 2
  motion.yank(block, 1)
  assert(block.copied == "old.foo\nnew.foo\nsame" and not c.anchor)
  c.anchor = 8
  block.copied = nil
  motion.yank(block, 1)
  assert(not block.copied and c.anchor == 8) -- don't join separate hunks

  c.pending, c.choice = true, 1
  c.store = { items = {
    { path = "a", new = 1, new_end = 1, snippet = "+one", note = "First" },
    { path = "b", new = 2, new_end = 2, snippet = "+two", note = "Second" },
  } }
  block.answer = "Second"
  motion.search(block, true, 1, 1)
  motion.yank(block, 1)
  assert(c.choice == 2 and block.copied:find("Second") and not block.copied:find("First"))
  assert(c.anchor == 8 and c.cursor == 2)
  c.pending = nil
  c.history = { index = 1, entries = {
    { id = "1234", date = "2026-01-01", subject = "Latest" },
    { id = "4567", date = "2025-12-31", subject = "Earlier" },
  } }
  block.answer = "Earlier"
  motion.search(block, true, 1, 1)
  assert(c.history.index == 2 and c.query == ".foo")
end

local function test_refresh()
  local review = require "rex_reviewer.review"
  local feedback = require "rex_reviewer.feedback"
  local navigation = require "rex_reviewer.navigation"
  local dir = root .. "/refresh"
  exec({ "git", "init", "-q", "-b", "main", dir }, root)
  local c = { focus = "files" }
  local block = { cache = c, options = { root = dir } }
  function block:redraw() end
  function block:after(_, run) run() end
  function block:input() return "Review this" end
  review.load(block, nil)
  assert(#c.files == 0)
  local body = "local a = 1\nlocal b = 2\nreturn a + b\n"
  write("refresh/b.lua", body)
  review.poll(block)
  assert(c.files[c.index].path == "b.lua")
  c.focus, c.cursor, c.offset = "diff", 3, 8
  feedback.select(block)
  c.cursor = 4
  feedback.add(block)
  local draft = c.store.items[1]
  local saved = c.store.raw
  local rows = c.rows
  review.poll(block)
  assert(c.rows == rows and not c.stale[draft])

  review.toggle(block)
  write("refresh/b.lua", "-- heading\n" .. body)
  review.poll(block)
  assert(c.source.cursor == 4)
  review.toggle(block)
  assert(c.rows[c.cursor].new == 4 and c.rows[c.cursor].text == "return a + b")
  write("refresh/b.lua", body)
  review.poll(block)
  rows = c.rows

  write("refresh/a.lua", "-- new file\n")
  write("refresh/b.lua", "-- inserted\n" .. body)
  feedback.select(block)
  review.poll(block)
  assert(c.rows == rows and c.anchor == 4)
  feedback.cancel(block)
  review.poll(block)
  assert(c.index == 2 and c.files[2].path == "b.lua" and c.focus == "diff")
  assert(c.cursor == 5 and c.rows[c.cursor].text == "return a + b" and c.offset == 8)
  assert(c.stale[draft] and c.stale_count == 1 and rex.fs.read(c.store.path) == saved)
  write("refresh/b.lua", body)
  review.poll(block)
  assert(c.cursor == 4 and not c.stale[draft])
  write("refresh/b.lua", body:gsub("%+", "-"))
  review.poll(block)
  assert(c.stale[draft] and c.rows[4].text == "return a - b") -- same size, second line of selection
  write("refresh/b.lua", body)
  exec({ "git", "add", "." }, dir)
  exec({ "git", "-c", "user.name=Fixture", "-c", "user.email=test@example.org", "commit", "-qm", "Snapshot" }, dir)
  review.poll(block)
  assert(#c.files == 0 and not c.stale[draft])

  review.load(block, git.selection(git.history(dir), 1, 1))
  rows = c.rows
  write("refresh/b.lua", "-- replaced\n")
  review.poll(block)
  assert(c.rows == rows and c.stale_count == 1)
  navigation.show(block, { path = "b.lua", line = 1, explanation = "Read this" })
  review.poll(block)
  assert(c.source.explanation == "Read this")
  write("refresh/b.lua", "-- above\n-- replaced\n")
  review.poll(block)
  assert(c.source.cursor == 2 and not c.source.explanation)
  navigation.back(block)
  assert(c.rows == rows)
end

local function test_editor(files)
  local editor = require "rex_reviewer.editor"
  local review = require "rex_reviewer.review"
  assert(not pcall(editor.configure, "nvim +{line} {file}"))
  assert(not pcall(editor.configure, { "vi", "{file}" }))
  assert(not pcall(editor.configure, { "vi", "+{line}" }))

  local block = source_block(root, { files["sample.lua"] }, 1, git.changes(root).base)
  block.id, block.state = "reviewer", {}
  block.options.editor = editor.configure({ "my-editor", "--goto", "{file}:{line}" })
  local c = block.cache
  local blocks = { { block_id = block.id, window_id = "original" } }
  local layer, focused
  local session = {
    list_blocks = function() return { blocks = blocks } end,
    new_layer = function(opts) layer = opts; return { block_ids = { "editor" } } end,
    focus_block = function(opts) focused = opts.block_id; return {} end,
  }
  for i, row in ipairs(c.rows) do if row.text == "removed" then c.cursor = i end end
  editor.open(block, session)
  assert(not layer and c.notice:find("Deleted"))
  review.toggle(block)
  editor.open(block, session)
  assert(not layer and c.notice:find("read%-only"))
  review.toggle(block)
  c.cursor = c.cursor + 1
  c.anchor = c.cursor
  editor.open(block, session)
  assert(layer.focus and layer.window_id == "original" and not c.anchor)
  local options = layer.layout.block.options
  assert(options.cwd == root and options.exit.on_completion)
  assert(#options.command == 3 and options.command[3] == root .. "/sample.lua:7")
  blocks[2] = { block_id = "editor", window_id = "original" }
  layer = nil
  editor.open(block, session)
  assert(not layer and focused == "editor")
  blocks[2].window_id, focused = "another", nil
  editor.open(block, session)
  assert(not layer and not focused and c.notice:find("elsewhere"))
  blocks[2] = nil

  local path = "-a file %1 {line} $(test).lua"
  write(path, "first\nsecond")
  require("rex_reviewer.navigation").show(block, { path = path, line = 2 })
  editor.open(block, session)
  assert(layer.layout.block.options.command[3] == root .. "/" .. path .. ":2")
  -- Directly created blocks may predate the configured editor option.
  block.options.editor, layer = nil, nil
  editor.open(block, session)
  local command = layer.layout.block.options.command
  assert(layer.layout.block.options.interactive)
  -- Stand in for vi without ever launching a real editor in the test.
  exec({ "ln", "-s", "/bin/echo", "vi" }, root)
  local function launched(visual, editor_value)
    local result = assert(rex.exec(command, { cwd = root, timeout = 5, env = {
      PATH = root, VISUAL = visual, EDITOR = editor_value,
    } }))
    assert(result.ok, result.stderr)
    return result.stdout
  end
  local expected = "+2 -- " .. root .. "/" .. path .. "\n"
  assert(launched("/bin/echo visual", "/bin/echo editor") == "visual " .. expected)
  assert(launched("  ", "/bin/echo editor") == "editor " .. expected)
  assert(launched(false, false) == expected)
  assert(rex.fs.remove(root .. "/vi"))
  layer = nil
  write(path, "first\nchanged")
  editor.open(block, session)
  assert(not layer and c.notice:find("Source changed"))
  review.poll(block)
  session.new_layer = function() return nil, "Cannot start terminal" end
  c.source.anchor = 1
  editor.open(block, session)
  assert(c.notice:find("Cannot start terminal") and c.source.anchor == 1 and not c.opening_editor)
  assert(rex.fs.remove(root .. "/" .. path))
end

local function test_placement()
  local placement = require "rex_reviewer.placement"
  local function local_action(ctx) return ctx.block_id end
  local function remote_action(method, request)
    assert(method == "client.action" and request.action == "show_code")
    assert(request.session_id == "session" and request.block_id == "agent")
    assert(not request.server and request.args.path == "sample.lua")
    return { result = { block_id = "remote-review" } }
  end
  local show = placement.on_session("show_code", local_action, remote_action)
  assert(show({ block_id = "local" }) == "local")
  local ctx = { server = "sandbox", session_id = "session", block_id = "agent" }
  assert(show(ctx, { path = "sample.lua" }).block_id == "remote-review")
  local open = placement.on_session("open_review", local_action, function() return nil, "not installed" end)
  local ok, err = pcall(open, ctx)
  assert(not ok and err:find("not installed"))

  local find = placement.find
  local function view(id, window)
    return { block_id = id, creator_name = "dev.rexreviewer", host_id = "local",
      window_id = window, placement = window and "placed" or "detached" }
  end
  local anchor = { window_id = "one", host_id = "local" }
  local visible, other = view("visible", "one"), view("other", "two")
  local hidden, second = view("hidden"), view("second")
  local wrong = view("wrong", "one")
  local function identify(id)
    return { root = id == "wrong" and "/different" or "/project" }
  end
  assert(not find({ anchor, wrong }, anchor, "/project", identify))
  assert(find({ anchor, other, wrong, second, hidden }, anchor, "/project", identify) == other)
  assert(find({ anchor, hidden, other, visible }, anchor, "/project", identify) == visible)
  assert(find({ anchor, wrong, second, hidden }, anchor, "/project", identify) == second)
  assert(find({ anchor, visible, wrong }, anchor, "/different", identify) == wrong)

  -- A new reviewer must not redirect to itself or to a competing newer split.
  local fresh, later = view("002", "one"), view("003", "one")
  local older = view("001")
  assert(not find({ fresh, later }, fresh, "/project", identify, fresh.block_id))
  assert(find({ fresh, later, older }, fresh, "/project", identify, fresh.block_id) == older)

  local checks = 0
  local block = { state = {}, after = function() checks = checks + 1 end }
  placement.created(block)
  placement.created(block)
  assert(checks == 1)
  for _, state in ipairs({ { bookmark = "{}" }, { hidden_in = "one" } }) do
    placement.created({ state = state, after = block.after })
  end
  assert(checks == 1)
end

local function test_resume()
  local review = require "rex_reviewer.review"
  local resume = require "rex_reviewer.resume"
  local feedback = require "rex_reviewer.feedback"
  local dir = root .. "/resume"
  exec({ "git", "init", "-q", "-b", "main", dir }, root)
  write("resume/b.lua", "return 1\n")
  exec({ "git", "add", "." }, dir)
  exec({ "git", "-c", "user.name=Fixture", "-c", "user.email=test@example.org", "commit", "-qm", "Base" }, dir)
  write("resume/b.lua", "-- extra\nreturn 2\n")
  local block = { options = { root = dir }, state = {} }
  function block:redraw() end
  function block:after(_, run) run() end
  function block:input() return "Pending note" end
  local function restart()
    block.cache = { focus = "files" }
    resume.start(block)
    return block.cache
  end
  local c = restart()
  c.focus, c.cursor, c.offset = "diff", #c.rows, 8
  feedback.add(block)
  feedback.pending(block)
  resume.save(block)
  assert(not block.state.bookmark:find("Pending note") and not block.state.bookmark:find("return 2"))
  write("resume/a.lua", "-- sorts first\n")
  c = restart()
  assert(c.index == 2 and c.focus == "diff" and c.rows[c.cursor].new == 2 and c.offset == 8)
  assert(c.pending and c.store.items[c.choice].note == "Pending note")
  feedback.pending(block)
  review.toggle(block)
  c.source.cursor = 1
  require("rex_reviewer.navigation").show(block, { path = "a.lua", line = 1, explanation = "Transient" })
  resume.save(block)
  c = restart()
  assert(c.source.cursor == 1 and c.source.path == "b.lua" and c.source.offset == 8)
  assert(not c.source.explanation)
  exec({ "git", "restore", "b.lua" }, dir)
  c = restart()
  assert(not c.source and c.files[c.index].path == "a.lua" and c.focus == "files")
  assert(#c.store.items == 1 and c.stale_count == 1)

  review.load(block, {})
  resume.save(block)
  c = restart()
  assert(c.against == "main" and not c.override)
  exec({ "git", "branch", "temporary" }, dir)
  review.load(block, { against = "temporary" })
  resume.save(block)
  c = restart()
  assert(c.against == "temporary" and c.override == "temporary")
  exec({ "git", "branch", "-D", "temporary" }, dir)
  c = restart()
  assert(not c.scope and not c.override and c.notice:find("unavailable") and #c.store.items == 1)

  local pinned = git.selection(git.history(dir), 1, 1)
  review.load(block, pinned)
  review.toggle(block)
  resume.save(block)
  block.state.hidden_in = "one"
  c = restart()
  assert(not c.files)
  resume.show(block)
  assert(not block.state.hidden_in and c.scope.tip == pinned.tip and c.source.rows[1].text == "return 1")
end

local function test()
  exec({ "git", "init", "-q" }, root)
  assert(#git.history(root) == 0)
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
  test_navigation()
  test_full_source(files)
  test_editor(files)
  test_comments(files)
  test_branch()
  test_refresh()
  test_motions()
  test_placement()
  test_resume()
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
