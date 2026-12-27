local editor = require "rex_reviewer.editor"
local resume = require "rex_reviewer.resume"
local motion = require "rex_reviewer.motion"
local git = require "rex_reviewer.git"
local review = require "rex_reviewer.review"
local view = require "rex_reviewer.view"
local feedback = require "rex_reviewer.feedback"
local delivery = require "rex_reviewer.delivery"
local navigation = require "rex_reviewer.navigation"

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
  if c.picker then return delivery.refresh(self, rex.session, rex.block.call) end
  if c.history then return open_history(self) end
  if c.source then
    feedback.reset(c)
    feedback.reload(self)
    if not c.store then c.pending = nil end
    return navigation.refresh(self)
  end
  review.load(self, c.scope)
end

local function uncommitted(self)
  if not self.cache.pending then review.load(self, nil) end
end

local function toggle_branch(self)
  local c = self.cache
  if c.pending then return end
  if c.against then review.load(self, nil)
  else review.load(self, { against = c.override }) end
end

local function choose_base(self)
  local c = self.cache
  if c.pending or c.refreshing then return end
  c.prompting = true
  local name = self:input { title = "Base branch (blank: auto)", text = c.override or "" }
  c.prompting = nil
  if not name then return end
  name = name:match("^%s*(.-)%s*$")
  review.load(self, { against = name ~= "" and name or nil })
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
    if index ~= c.index then review.file(self, index) end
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
    return review.load(self, git.selection(history.entries, history.anchor or history.index, history.index))
  end
  if self.cache.picker then return delivery.confirm(self, rex.block.call, rex.session.focus_block) end
  switch(self)
end

local function cancel(self)
  if self.cache.history then self.cache.history, self.cache.notice = nil, nil; return end
  if self.cache.picker then self.cache.picker = nil; return end
  local c = self.cache
  if c.source and not c.pending and not c.source.anchor then return navigation.back(self) end
  feedback.cancel(self)
end

local function review_only(action)
  return function(self, count, prefix)
    if not self.cache.history then action(self, count or 1, prefix) end
  end
end

local function begin(self, count, prefix)
  local c = self.cache
  feedback.reset(c)
  c.count, c.prefix = count, prefix
  c.notice = (count and tostring(count) or "") .. (prefix or "") .. " …"
end

local methods = {
  identity = {
    description = "Return this reviewer's absolute worktree root and, when hidden, its previous window ID (hidden_in).",
    run = function(self) return { root = self.options.root, hidden_in = self.state.hidden_in } end,
  },
  resume = {
    description = "Refresh a reattached reviewer. Use rex do open_review from a terminal to open or resume one.",
    run = resume.show,
  },
  hide = { title = "Hide Reviewer", keys = "q", run = resume.hide },
  show = {
    description = "Show live worktree lines without taking focus. From the agent terminal prefer: "
      .. "rex do show_code path=src/app.lua line=12 end_line=15. "
      .. "For direct calls, use identity to verify the placed reviewer's root.",
    args = require "rex_reviewer.show_args",
    run = navigation.show,
  },
  edit = { title = "Edit Worktree Line", keys = "i", run = review_only(function(self)
    editor.open(self, rex.session)
  end) },
  source = { title = "Toggle Patch / Full Source", keys = "f", run = review_only(review.toggle) },
  dismiss = { title = "Dismiss Agent Highlight", keys = "x", run = review_only(navigation.dismiss) },
  back = { title = "Back to Previous Location", keys = "ctrl+o", run = review_only(navigation.back) },
  commits = { title = "Review Commits", keys = "m", run = review_only(open_history) },
  uncommitted = { title = "Review Uncommitted Changes", keys = "u", run = review_only(uncommitted) },
  branch = { title = "Toggle Branch / Uncommitted", keys = "b", run = review_only(toggle_branch) },
  base = { title = "Set Base Branch", keys = "shift+b", run = review_only(choose_base) },
  send = { title = "Choose Agent for Feedback", keys = "s", run = review_only(delivery.choose) },
  ask = { title = "Ask Agent About Selection", run = review_only(function(self)
    delivery.ask(self, rex.session, rex.block.call)
  end) },
  enter = { title = "Switch View or Paste to Agent", keys = "enter", run = enter },
  select_range = { title = "Select Range", keys = "v", run = select_range },
  comment = { title = "Comment on Code", keys = "c", run = review_only(function(self, count, prefix)
    if prefix == "]" or prefix == "[" then motion.change(self, prefix == "]" and 1 or -1, count)
    else feedback.add(self) end
  end) },
  pending = { title = "Pending Comments", keys = "p", run = review_only(feedback.pending) },
  edit_comment = { title = "Edit Comment", keys = "e", run = review_only(feedback.edit) },
  delete_comment = { title = "Delete Comment", keys = "d", run = review_only(feedback.delete) },
  copy_comment = { title = "Yank Code or Copy Comment", keys = "y", run = review_only(motion.yank) },
  copy_comments = { title = "Copy All Comments", keys = "shift+y", run = review_only(function(self) feedback.copy(self, true) end) },
  cancel = { title = "Cancel Selection or Return", keys = "escape", run = cancel },
  down = { title = "Move Down", keys = { "j", "down" }, repeats = true, run = function(self, count) move(self, count or 1) end },
  up = { title = "Move Up", keys = { "k", "up" }, repeats = true, run = function(self, count) move(self, -(count or 1)) end },
  half_down = { title = "Half Page Down", keys = "ctrl+d", run = function(self, count)
    move(self, count or math.ceil(self.cache.page / 2))
  end },
  half_up = { title = "Half Page Up", keys = "ctrl+u", run = function(self, count)
    move(self, -(count or math.ceil(self.cache.page / 2)))
  end },
  top = { title = "First Row (gg)", keys = "g", run = function(self, count, prefix)
    if prefix == "g" then motion.edge(self, false, count) else begin(self, count, "g") end
  end },
  bottom = { title = "Last Row", keys = "shift+g", run = function(self, count) motion.edge(self, true, count) end },
  forward = { title = "Next Change (]c)", keys = "]", run = function(self, count) begin(self, count, "]") end },
  backward = { title = "Previous Change ([c)", keys = "[", run = function(self, count) begin(self, count, "[") end },
  search = { title = "Search Current View", keys = "/", run = function(self, count) motion.search(self, true, 1, count or 1) end },
  next_match = { title = "Next Match", keys = "n", run = function(self, count) motion.search(self, false, 1, count or 1) end },
  previous_match = { title = "Previous Match", keys = "shift+n", run = function(self, count) motion.search(self, false, -1, count or 1) end },
  page_down = { title = "Page Down", keys = "pagedown", run = function(self) move(self, self.cache.page) end },
  page_up = { title = "Page Up", keys = "pageup", run = function(self) move(self, -self.cache.page) end },
  left = { title = "Scroll Left", keys = { "h", "left" }, run = function(self) scroll(self, -8) end },
  right = { title = "Scroll Right", keys = { "l", "right" }, run = function(self) scroll(self, 8) end },
  switch = { title = "Switch Files / Diff", keys = "tab", run = switch },
  refresh = { title = "Refresh Changes", keys = "r", run = refresh },
  close = { title = "Close Reviewer", keys = "shift+q", run = function(self) self:close() end },
}

for digit = 0, 9 do
  methods["digit_" .. digit] = {
    title = "Count " .. digit, keys = tostring(digit),
    run = function(self, count)
      if digit == 0 and not count then return scroll(self, -math.huge) end
      begin(self, math.min(99999, (count or 0) * 10 + digit))
    end,
  }
end

local picker_actions = {
  up = true, down = true, page_up = true, page_down = true,
  cancel = true, enter = true, refresh = true, hide = true, close = true,
}
local completion = { g = "top", ["]"] = "comment", ["["] = "comment" }

-- Consume a prefix exactly once, even if the next action opens another view.
for name, method in pairs(methods) do
  if method.keys or name == "ask" then
    local run = method.run
    method.run = function(self)
      local c = self.cache
      local count, prefix = c.count, c.prefix
      c.count, c.prefix = nil, nil
      if count or prefix then
        c.notice = nil
        if name == "cancel" then return end
        if prefix and completion[prefix] ~= name then return end
      end
      if (c.picker or c.sending) and not picker_actions[name] then return end
      local result = run(self, count, prefix)
      if name ~= "close" and name ~= "hide" then resume.save(self) end
      return result
    end
  end
end

rex.block_type {
  name = "dev.rexreviewer.changes",
  title = "Review Changes",
  description = "Git worktree reviewer. Use rex do open_review, not block new. Agents: rex do show_code path=src/app.lua line=12.",
  options = {
    type = "object", required = { "root" },
    properties = {
      root = { type = "string", pattern = "^/", description = "Absolute Git worktree root. Use rex do open_review to detect it." },
    },
  },
  create = require("rex_reviewer.placement").created,
  methods = methods,
  draw = function(self, frame)
    local c = self.cache
    if not c.focus then
      c.focus, c.message = "files", "Loading…"
      c.file_search, c.pending_search = {}, {}
      self:after(0, resume.start)
      self:every(2, function(block)
        if block.state.hidden_in then return end
        review.poll(block)
        resume.save(block)
      end)
    end
    c.page = math.max(1, frame.height - 3)
    view.draw(c, frame)
  end,
}
