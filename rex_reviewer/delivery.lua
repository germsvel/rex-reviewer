local agents = require "rex_reviewer.agents"
local comments = require "rex_reviewer.comments"
local drafts = require "rex_reviewer.drafts"
local feedback = require "rex_reviewer.feedback"
local git = require "rex_reviewer.git"
local delivery = {}

local function unchanged(self)
  local store = self.cache.store
  local ok, current = pcall(drafts.load, self.options.root)
  return ok and current.path == store.path and current.raw == store.raw
end

local function choose(self, selection)
  local c = self.cache
  if c.sending or c.refreshing then return end
  c.picker = nil
  feedback.reset(c)
  if not selection then
    if not c.store or #c.store.items == 0 then c.notice = "No pending comments · r refresh"; return end
    if not unchanged(self) then c.notice = "Drafts changed or unreadable · r refresh"; return end
    feedback.check(self)
  end
  local result = rex.session.list_blocks {}
  if not result then c.notice = "Cannot list agents"; return end
  local path = selection and git.draft_path(self.options.root) or c.store.path
  local targets = agents.list(path, self.options.agents, result.blocks, rex.block.call)
  if #targets == 0 then c.notice = "No agents in this worktree"; return end
  c.picker = { targets = targets, index = 1, selection = selection, path = path }
end

function delivery.choose(self)
  choose(self, nil)
end

function delivery.ask(self)
  local selection = feedback.selection(self.cache)
  if selection then choose(self, selection) end
end

function delivery.refresh(self)
  choose(self, self.cache.picker.selection)
end

local function submit_question(self, picker, target, call, focus)
  local question = self:input { title = "Submit question to " .. target.label }
  if not question or not question:match("%S") then return end
  local text = comments.question(picker.selection, question)
  local sent, reason = agents.deliver(target, picker.path, self.options.agents, text, call, "question")
  if not sent then return reason end
  local ok, result = pcall(focus, { block_id = target.block_id })
  if not ok or not result then return "Question submitted · could not focus agent" end
  return "Question submitted · " .. target.label
end

local function paste_feedback(self, target, call)
  local c = self.cache
  if not unchanged(self) then return "Drafts changed or unreadable · r refresh" end
  local text = comments.batch(c.store.items)
  local sent, reason = agents.deliver(target, c.store.path, self.options.agents, text, call, "feedback")
  if not sent then return reason .. " · drafts kept" end
  if not pcall(drafts.save, c.store, {}) then return "Pasted! Drafts not cleared · check before retrying" end
  c.choice, c.pending, c.stale, c.stale_count = 1, nil, nil, 0
  return "Pasted, not submitted · " .. target.label
end

function delivery.confirm(self, call, focus)
  local c = self.cache
  local picker = c.picker
  local target = picker.targets[picker.index]
  c.picker, c.sending = nil, true
  local ok, notice
  if picker.selection then
    ok, notice = pcall(submit_question, self, picker, target, call, focus)
  else
    ok, notice = pcall(paste_feedback, self, target, call)
  end
  if not ok then notice = "Check agent: delivery failed · drafts kept" end
  c.notice, c.sending = notice, nil
  self:redraw()
end

return delivery
