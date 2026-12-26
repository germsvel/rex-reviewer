local git = require "rex_reviewer.git"
local patch = require "rex_reviewer.patch"
local view = require "rex_reviewer.view"
local feedback = require "rex_reviewer.feedback"
local delivery = require "rex_reviewer.delivery"
local navigation = require "rex_reviewer.navigation"

local function load_file(self)
  local c = self.cache
  local file = c.files[c.index]
  c.rows, c.cursor, c.offset, c.message = {}, 1, 0, "Loading…"
  local ok, diff, source = pcall(git.patch, self.options.root, c.base, file)
  if file ~= c.files[c.index] then return end
  if not ok or not diff then
    c.message = ok and source or tostring(diff)
    self:redraw()
    return
  end
  local rows = patch.parse(diff)
  c.rows, c.message = rows, nil
  if rows[2] and (rows[2].old or rows[2].new) then c.cursor = 2 end
  local step = patch.colorize(file.path, rows, source)
  local function paint()
    if c.rows ~= rows then return end
    if step() then self:after(0.01, paint) end
    self:redraw()
  end
  paint()
end

local function load_changes(self, scope)
  local c = self.cache
  if c.refreshing or c.sending then return end
  c.refreshing = true
  feedback.reset(c)
  local ok, result = pcall(git.changes, self.options.root, scope)
  if not ok and scope ~= c.scope then
    -- A failed selection must not replace a working comparison.
    c.refreshing, c.notice = false, tostring(result)
    self:redraw()
    return
  end
  feedback.reload(self)
  if not c.store then c.pending = nil end
  c.anchor, c.refreshing = nil, false
  -- A show call may precede the first frame. Initialize the diff underneath it.
  if ok and c.files then c.source, c.jumps = nil, nil end
  local previous = c.files and c.files[c.index]
  c.files, c.rows, c.index, c.cursor, c.offset = {}, {}, 1, 1, 0
  if not ok then c.message = tostring(result); self:redraw(); return end
  c.scope, c.against = scope, result.against
  if c.against then c.override = scope.against end
  c.files, c.base = result.files, result.base
  if #c.files == 0 then
    if c.against then c.message = "No branch changes"
    elseif scope then c.message = "No changes in selection"
    else c.message = "No uncommitted changes" end
    c.focus = "files"
    self:redraw()
    return
  end
  for i, file in ipairs(c.files) do
    if previous and file.path == previous.path then c.index = i end
  end
  load_file(self)
end

local function open_history(self)
  local c = self.cache
  if c.pending or c.refreshing then return end
  feedback.reset(c)
  local ok, entries, more = pcall(git.history, self.options.root)
  if not ok then c.notice = tostring(entries); return end
  if #entries == 0 then c.notice = "No commits yet"; return end
  c.history = { entries = entries, more = more, index = 1 }
end

local function move_history(self, delta)
  local c = self.cache
  local history = c.history
  local index = math.max(1, history.index + delta)
  if index > #history.entries and history.more then
    local ok, entries, more = pcall(git.history, self.options.root, history.more)
    if not ok then c.notice = tostring(entries); return end
    for _, entry in ipairs(entries) do history.entries[#history.entries + 1] = entry end
    history.more = more
  end
  history.index = math.min(index, #history.entries)
end

local function refresh(self)
  local c = self.cache
  if c.picker then return delivery.refresh(self) end
  if c.history then return open_history(self) end
  if c.source then
    feedback.reset(c)
    feedback.reload(self)
    if not c.store then c.pending = nil end
    return navigation.refresh(self)
  end
  load_changes(self, c.scope)
end

local function uncommitted(self)
  if not self.cache.pending then load_changes(self, nil) end
end

local function toggle_branch(self)
  local c = self.cache
  if c.pending then return end
  if c.against then load_changes(self, nil)
  else load_changes(self, { against = c.override }) end
end

local function choose_base(self)
  local c = self.cache
  if c.pending or c.refreshing then return end
  local name = self:input { title = "Base branch (blank: auto)", text = c.override or "" }
  if not name then return end
  name = name:match("^%s*(.-)%s*$")
  load_changes(self, { against = name ~= "" and name or nil })
end

local function move(self, delta)
  local c = self.cache
  feedback.reset(c)
  if c.history then return move_history(self, delta) end
  if c.picker then
    local picker = c.picker
    picker.index = math.max(1, math.min(#picker.targets, picker.index + delta))
    return
  end
  if c.pending then
    c.choice = math.max(1, math.min(#c.store.items, c.choice + delta))
    return
  end
  if c.source then
    local source = c.source
    source.cursor = math.max(1, math.min(#source.rows, source.cursor + delta))
    return
  end
  if c.refreshing or not c.files or #c.files == 0 then return end
  if c.focus == "files" then
    local index = math.max(1, math.min(#c.files, c.index + delta))
    if index ~= c.index then
      c.index = index
      load_file(self)
    end
  else
    c.cursor = math.max(1, math.min(#c.rows, c.cursor + delta))
  end
end

local function switch(self)
  local c = self.cache
  if c.history or c.picker or c.sending then return end
  if c.pending then return feedback.pending(self) end
  if c.source then return navigation.back(self) end
  feedback.cancel(self)
  if c.files and #c.files > 0 then c.focus = c.focus == "files" and "diff" or "files" end
end

local function scroll(self, delta)
  local c = self.cache
  feedback.reset(c)
  if c.history or c.picker or c.pending then return end
  local page = c.source or c
  if c.source or c.focus == "diff" then page.offset = math.max(0, page.offset + delta) end
end

local function select_range(self)
  local history = self.cache.history
  if history then
    if history.anchor then history.anchor = nil else history.anchor = history.index end
  elseif not self.cache.picker and not self.cache.sending then
    feedback.select(self)
  end
end

local function enter(self)
  local history = self.cache.history
  if history then
    self.cache.history = nil
    return load_changes(self, git.selection(history.entries, history.anchor or history.index, history.index))
  end
  if self.cache.picker then return delivery.confirm(self, rex.block.call, rex.session.focus_block) end
  switch(self)
end

local function cancel(self)
  if self.cache.history then self.cache.history = nil; return end
  if self.cache.picker then self.cache.picker = nil; return end
  local c = self.cache
  if c.source and not c.pending and not c.source.anchor then return navigation.back(self) end
  feedback.cancel(self)
end

local function review_only(action)
  return function(self)
    if not self.cache.history and not self.cache.picker and not self.cache.sending then action(self) end
  end
end

rex.block_type {
  name = "dev.rexreviewer.changes",
  title = "Review Changes",
  methods = {
    show = {
      args = { path = "string", line = "number", end_line = "number?", explanation = "string?" },
      run = navigation.show,
    },
    dismiss = { title = "Dismiss Agent Highlight", keys = "x", run = review_only(navigation.dismiss) },
    back = { title = "Back to Previous Location", keys = "ctrl+o", run = review_only(navigation.back) },
    commits = { title = "Review Commits", keys = "g", run = review_only(open_history) },
    uncommitted = { title = "Review Uncommitted Changes", keys = "u", run = review_only(uncommitted) },
    branch = { title = "Toggle Branch / Uncommitted", keys = "b", run = review_only(toggle_branch) },
    base = { title = "Set Base Branch", keys = "shift+b", run = review_only(choose_base) },
    send = { title = "Choose Agent for Feedback", keys = "s", run = review_only(delivery.choose) },
    ask = { title = "Ask Agent About Selection", run = review_only(delivery.ask) },
    enter = { title = "Switch View or Paste to Agent", keys = "enter", run = enter },
    select_range = { title = "Select Range", keys = "v", run = select_range },
    comment = { title = "Comment on Code", keys = "c", run = review_only(feedback.add) },
    pending = { title = "Pending Comments", keys = "p", run = review_only(feedback.pending) },
    edit_comment = { title = "Edit Comment", keys = "e", run = review_only(feedback.edit) },
    delete_comment = { title = "Delete Comment", keys = "d", run = review_only(feedback.delete) },
    copy_comment = { title = "Copy Comment", keys = "y", run = review_only(function(self) feedback.copy(self, false) end) },
    copy_comments = { title = "Copy All Comments", keys = "shift+y", run = review_only(function(self) feedback.copy(self, true) end) },
    cancel = { title = "Cancel Selection or Return", keys = "escape", run = cancel },
    down = { title = "Move Down", keys = { "j", "down" }, repeats = true, run = function(self) move(self, 1) end },
    up = { title = "Move Up", keys = { "k", "up" }, repeats = true, run = function(self) move(self, -1) end },
    page_down = { title = "Page Down", keys = "pagedown", run = function(self) move(self, self.cache.page) end },
    page_up = { title = "Page Up", keys = "pageup", run = function(self) move(self, -self.cache.page) end },
    left = { title = "Scroll Left", keys = { "h", "left" }, run = function(self) scroll(self, -8) end },
    right = { title = "Scroll Right", keys = { "l", "right" }, run = function(self) scroll(self, 8) end },
    switch = { title = "Switch Files / Diff", keys = "tab", run = switch },
    refresh = { title = "Refresh Changes", keys = "r", run = refresh },
    close = { title = "Close Reviewer", keys = "q", run = function(self) self:close() end },
  },
  draw = function(self, frame)
    local c = self.cache
    if not c.focus then
      c.focus, c.message = "files", "Loading…"
      self:after(0, function(block) load_changes(block, nil) end)
    end
    c.page = math.max(1, frame.height - 3)
    view.draw(c, frame)
  end,
}
