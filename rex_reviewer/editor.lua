local git = require "rex_reviewer.git"
local editor = {}

-- The plugin may not inherit the user's interactive shell environment.
-- Split simple flags without globbing or evaluating the variable as code.
-- The line and path are separate arguments, never part of the script.
local default_command = { "/bin/sh", "-c", [=[
set -f
for editor in "$VISUAL" "$EDITOR" vi; do
  case "$editor" in
    *[![:space:]]*) exec $editor "$@" ;;
  esac
done
]=], "review-editor", "+{line}", "--", "{file}" }

function editor.configure(args)
  if args == nil then return default_command end
  assert(type(args) == "table" and type(args[1]) == "string" and args[1] ~= "",
    "editor must be a program and argument list")
  local command = { args[1] }
  local file, line
  for i = 2, #args do
    local arg = args[i]
    assert(type(arg) == "string", "editor arguments must be strings")
    file = file or arg:find("{file}", 1, true)
    line = line or arg:find("{line}", 1, true)
    command[i] = arg
  end
  assert(file and line, "editor arguments must include {file} and {line}")
  return command
end

-- Keep the command as argv throughout. A path can itself contain braces,
-- percent signs, spaces or shell metacharacters; substitute it only once.
local function expand(template, path, line)
  local values = { file = path, line = tostring(line) }
  local command = { template[1] }
  for i = 2, #template do
    command[i] = template[i]:gsub("{(%a+)}", values)
  end
  return command
end

function editor.target(c, root)
  local page = c.source or c
  local row = page.rows and page.rows[page.cursor]
  assert(row and (row.new or row.old), "Move to a numbered line first")
  if c.source then
    assert(not (page.origin and page.origin.blob), "Snapshot is read-only · open a worktree line")
  else
    assert(not (c.scope and c.scope.tip), "Commit is read-only · u for worktree changes")
  end
  assert(row.new, "Deleted line · choose a worktree line")
  local path = page.path or c.files[c.index].path
  local text = git.source(root, path)
  if text ~= "" and text:sub(-1) ~= "\n" then text = text .. "\n" end
  local lines = text:gmatch("([^\n]*)\n")
  for _ = 1, row.new - 1 do lines() end
  assert(lines() == row.text, "Source changed · r refresh before editing")
  return root .. "/" .. path, row.new
end

local function open(self, session)
  local c = self.cache
  local root = self.options.root
  local path, line = editor.target(c, root)
  local blocks = assert(session.list_blocks {}).blocks
  local window, existing
  for _, block in ipairs(blocks) do
    if block.block_id == self.id then window = block.window_id end
    if block.block_id == self.state.editor_id then existing = block end
  end
  assert(window, "Open the reviewer before editing")
  if existing then
    assert(existing.window_id == window, "Editor already open elsewhere")
    assert(session.focus_block { block_id = existing.block_id })
    return
  end

  -- Rex owns the layer's lifetime and focus restoration. Never swap panes
  -- or focus the reviewer asynchronously after the user has moved away.
  local result, err = session.new_layer {
    window_id = window, focus = true, bounds = { 0.05, 0.05, 0.9, 0.9 },
    layout = rex.layout.block {
      flavor = "com.superlogical.terminal.shell", label = "Review editor",
      options = {
        cwd = root, interactive = self.options.editor == nil,
        command = expand(editor.configure(self.options.editor), path, line),
        exit = { on_completion = true },
      },
    },
  }
  assert(result, tostring(err))
  self.state.editor_id = result.block_ids[1]
  -- Resume normal refresh even when editing started from a selection.
  local page = c.source or c
  page.anchor, c.notice = nil, nil
end

function editor.open(self, session)
  local c = self.cache
  if c.pending or c.refreshing or c.prompting or c.opening_editor then return end
  c.opening_editor = true
  local ok, err = pcall(open, self, session)
  c.opening_editor = nil
  if not ok then c.notice = tostring(err):gsub("^.-%.lua:%d+: ", "") end
end

return editor
