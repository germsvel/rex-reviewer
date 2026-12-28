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

local function choose(self, question, session, call)
  local c = self.cache
  if c.sending or c.refreshing then return end
  c.picker = nil
  feedback.reset(c)
  if not question then
    if not c.store or #c.store.items == 0 then c.notice = "No pending comments · r refresh"; return end
    if not unchanged(self) then c.notice = "Drafts changed or unreadable · r refresh"; return end
    feedback.check(self)
  end
  local result = session.list_blocks {}
  if not result then c.notice = "Cannot list agents"; return end
  local path = question and git.draft_path(self.options.root) or c.store.path
  local targets = agents.list(path, self.options.agents, result.blocks, call)
  if #targets == 0 then c.notice = "No agents in this worktree"; return end
  c.picker = { targets = targets, index = 1, question = question, path = path }
end

function delivery.choose(self)
  choose(self, nil, rex.session, rex.block.call)
end

function delivery.ask(self, session, call)
  local c = self.cache
  if c.sending or c.refreshing or c.prompting then return end
  local selection = feedback.selection(c)
  if not selection then return end

  c.prompting = true
  local question = self:input { title = "Ask · Enter submits if only one agent" }
  c.prompting = nil
  if not question or not question:match("%S") then return end
  choose(self, {
    location = comments.location(selection),
    text = comments.question(selection, question),
  }, session, call)
  if c.picker and #c.picker.targets == 1 then
    delivery.confirm(self, call, session.focus_block)
  end
end

function delivery.refresh(self, session, call)
  -- Refreshing a list is never consent to submit, even if one agent remains.
  choose(self, self.cache.picker.question, session, call)
end

-- Once Rex acknowledges the write, a focus failure is not a delivery failure.
local function focus_agent(target, focus)
  local ok, result = pcall(focus, { block_id = target.block_id })
  if not ok or not result then return "could not focus agent" end
  return target.label
end

local function submit_question(self, picker, target, call, focus)
  local text = picker.question.text
  local sent, reason = agents.deliver(target, picker.path, self.options.agents, text, call, "question")
  if not sent then return reason end
  return "Question submitted · " .. focus_agent(target, focus)
end

local function paste_feedback(self, target, call, focus)
  local c = self.cache
  if not unchanged(self) then return "Drafts changed or unreadable · r refresh" end
  local text = comments.batch(c.store.items)
  local sent, reason = agents.deliver(target, c.store.path, self.options.agents, text, call, "feedback")
  if not sent then return reason .. " · drafts kept" end
  local destination = focus_agent(target, focus)
  if not pcall(drafts.save, c.store, {}) then return "Pasted! Drafts not cleared · check before retrying" end
  c.choice, c.pending, c.stale, c.stale_count = 1, nil, nil, 0
  return "Pasted, not submitted · " .. destination
end

function delivery.confirm(self, call, focus)
  local c = self.cache
  local picker = c.picker
  local target = picker.targets[picker.index]
  c.picker, c.sending = nil, true
  local ok, notice
  if picker.question then
    ok, notice = pcall(submit_question, self, picker, target, call, focus)
  else
    ok, notice = pcall(paste_feedback, self, target, call, focus)
  end
  if not ok then notice = "Check agent: delivery failed · drafts kept" end
  c.notice, c.sending = notice, nil
  self:redraw()
end

return delivery
