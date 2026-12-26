local comments = require "rex_reviewer.comments"
local drafts = require "rex_reviewer.drafts"
local staleness = require "rex_reviewer.staleness"
local feedback = {}

function feedback.reset(c)
  c.notice, c.deleting = nil, nil
end

function feedback.check(self)
  local c = self.cache
  local items = c.store and c.store.items or {}
  local stale = staleness.check(self.options.root, items)
  local count = 0
  for _, draft in ipairs(items) do
    if stale[draft] then count = count + 1 end
  end
  c.stale, c.stale_count = stale, count
end

function feedback.reload(self)
  local c = self.cache
  local ok, store = pcall(drafts.load, self.options.root)
  if not ok then
    c.store, c.notice, c.stale, c.stale_count = nil, tostring(store), nil, 0
    return
  end
  c.store = store
  feedback.check(self)
  c.choice = math.max(1, math.min(c.choice or 1, #store.items))
end

function feedback.pending(self)
  local c = self.cache
  feedback.reset(c)
  if c.pending then
    c.pending = nil
  else
    feedback.reload(self)
    c.pending = c.store ~= nil
  end
end

function feedback.cancel(self)
  local c = self.cache
  if not c.deleting then
    local page = c.source or c
    c.pending, page.anchor = nil, nil
  end
  feedback.reset(c)
end

local function on_code(c)
  local page = c.source or c
  if not c.pending and (c.source or c.focus == "diff") and page.rows then
    local row = page.rows[page.cursor]
    if row and (row.old or row.new) then return true end
  end
  c.notice = "Move to a numbered line first"
end

function feedback.select(self)
  local c = self.cache
  feedback.reset(c)
  local page = c.source or c
  if page.anchor then page.anchor = nil
  elseif on_code(c) then page.anchor = page.cursor end
end

local function save(self, items, notice)
  local c = self.cache
  local ok, err = pcall(drafts.save, c.store, items)
  if not ok then c.notice = tostring(err); return end
  feedback.check(self)
  c.choice = math.max(1, math.min(c.choice, #items))
  local page = c.source or c
  page.anchor, c.notice = nil, notice
end

local function prompt(self, draft, editing)
  local c = self.cache
  c.prompting = true
  local note = self:input { title = editing and "Edit comment" or "Comment", text = draft.note or "" }
  c.prompting = nil
  if not note or not note:match("%S") then return end
  local items = { unpack(c.store.items) }
  draft.note = note
  if editing then
    items[c.choice] = draft
    save(self, items, "Comment updated")
  else
    items[#items + 1] = draft
    c.choice = #items
    save(self, items, "Saved · p pending · dd to delete there")
  end
end

function feedback.selection(c)
  feedback.reset(c)
  if not on_code(c) then return end
  local page = c.source or c
  local path = page.path or c.files[c.index].path
  local draft, err = comments.capture(path, page.rows, page.anchor or page.cursor, page.cursor)
  if not draft then c.notice = err; return end
  if c.source then
    draft.revision = c.source.origin and c.source.origin.revision
  else
    draft.revision = c.scope and c.scope.label
  end
  if draft.old and not draft.revision then draft.base = c.base end
  return draft
end

function feedback.add(self)
  local c = self.cache
  local draft = feedback.selection(c)
  if not draft then return end
  feedback.reload(self)
  if c.store then prompt(self, draft, false) end
end

local function chosen(c)
  if c.pending and c.store then return c.store.items[c.choice] end
end

function feedback.edit(self)
  local c = self.cache
  feedback.reset(c)
  local item = chosen(c)
  if not item then return end
  local draft = {}
  for k, v in pairs(item) do draft[k] = v end
  prompt(self, draft, true)
end

function feedback.delete(self)
  local c = self.cache
  local item = chosen(c)
  if not item then
    if not c.pending then c.notice = "Press p, then dd on a pending comment" end
    return
  end
  if c.deleting ~= item then
    c.deleting, c.notice = item, "d again to delete · Esc cancel"
    return
  end
  feedback.reset(c)
  local items = { unpack(c.store.items) }
  table.remove(items, c.choice)
  save(self, items, "Comment deleted")
end

function feedback.copy(self, all)
  local c = self.cache
  feedback.reset(c)
  local item = chosen(c)
  if not item then return end
  self:copy(comments.format(all and c.store.items or { item }))
  c.notice = all and "Copied all comments" or "Copied comment"
end

return feedback
