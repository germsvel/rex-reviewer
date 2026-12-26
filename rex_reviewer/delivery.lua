local agents = require "rex_reviewer.agents"
local comments = require "rex_reviewer.comments"
local drafts = require "rex_reviewer.drafts"
local delivery = {}

local function unchanged(self)
  local store = self.cache.store
  local ok, current = pcall(drafts.load, self.options.root)
  return ok and current.path == store.path and current.raw == store.raw
end

function delivery.choose(self)
  local c = self.cache
  if c.sending or c.refreshing then return end
  c.picker, c.deleting, c.notice = nil, nil, nil
  if not c.store or #c.store.items == 0 then c.notice = "No pending comments · r refresh"; return end
  if not unchanged(self) then c.notice = "Drafts changed or unreadable · r refresh"; return end
  local result = rex.session.list_blocks {}
  if not result then c.notice = "Cannot list agents · drafts kept"; return end
  local targets = agents.list(c.store.path, self.options.agents, result.blocks, rex.block.call)
  if #targets == 0 then c.notice = "No agents in this worktree · drafts kept"; return end
  c.picker = { targets = targets, index = 1 }
end

function delivery.confirm(self, call)
  local c = self.cache
  local target = c.picker.targets[c.picker.index]
  c.picker = nil
  if not unchanged(self) then c.notice = "Drafts changed or unreadable · r refresh"; return end
  local text = comments.batch(c.store.items)
  c.sending = true
  local ok, sent, reason = pcall(agents.paste, target, c.store.path, self.options.agents, text, call)
  if not ok or not sent then
    c.notice = (reason or "Check agent: delivery failed") .. " · drafts kept"
  elseif pcall(drafts.save, c.store, {}) then
    c.choice, c.pending = 1, nil
    c.notice = "Pasted, not submitted · " .. target.label
  else
    c.notice = "Pasted! Drafts not cleared · check before retrying"
  end
  c.sending = nil
  self:redraw()
end

return delivery
