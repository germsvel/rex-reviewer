local comments = require "rex_reviewer.comments"
local drafts = require "rex_reviewer.drafts"
local feedback = {}

function feedback.reset(c)
  c.notice, c.deleting = nil, nil
end

function feedback.reload(self)
  local c = self.cache
  local ok, store = pcall(drafts.load, self.options.root)
  if not ok then
    c.store, c.notice = nil, tostring(store)
    return
  end
  c.store = store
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
  if not c.deleting then c.pending, c.anchor = nil, nil end
  feedback.reset(c)
end

local function on_code(c)
  if not c.pending and c.focus == "diff" and c.rows then
    local row = c.rows[c.cursor]
    if row and (row.old or row.new) then return true end
  end
  c.notice = "Move to a numbered diff line first"
end

function feedback.select(self)
  local c = self.cache
  feedback.reset(c)
  if c.anchor then c.anchor = nil
  elseif on_code(c) then c.anchor = c.cursor end
end

local function save(c, items, notice)
  local ok, err = pcall(drafts.save, c.store, items)
  if not ok then c.notice = tostring(err); return end
  c.choice = math.max(1, math.min(c.choice, #items))
  c.anchor, c.notice = nil, notice
end

local function prompt(self, draft, editing)
  local c = self.cache
  local note = self:input { title = editing and "Edit comment" or "Comment", text = draft.note or "" }
  if not note or not note:match("%S") then return end
  local items = { unpack(c.store.items) }
  draft.note = note
  if editing then
    items[c.choice] = draft
    save(c, items, "Comment updated")
  else
    items[#items + 1] = draft
    c.choice = #items
    save(c, items, "Saved · p pending · dd to delete there")
  end
end

function feedback.add(self)
  local c = self.cache
  feedback.reset(c)
  if not on_code(c) then return end
  local draft, err = comments.capture(c.files[c.index].path, c.rows, c.anchor or c.cursor, c.cursor)
  if not draft then c.notice = err; return end
  draft.revision = c.scope and c.scope.label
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
  save(c, items, "Comment deleted")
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
