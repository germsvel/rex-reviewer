local feedback = require "rex_reviewer.feedback"
local patch = require "rex_reviewer.patch"
local review = require "rex_reviewer.review"
local resume = {}

-- Save coordinates in Rex's per-block state, never the patch, draft text,
-- agent destinations or an in-progress command.
function resume.save(self)
  local c = self.cache
  if not c.files or c.refreshing then return end
  local file = c.files[c.index]
  local row = c.rows[c.cursor]
  local source = c.source
  if source and not source.origin then source = c.jumps and c.jumps[1] end
  local saved = {
    scope = c.scope, override = c.override, path = file and file.path, index = c.index,
    focus = c.focus, cursor = c.cursor, offset = c.offset,
    old = row and row.old, new = row and row.new,
    source = source and source.origin and {
      cursor = source.cursor, offset = source.offset, side = source.origin.side,
    },
    pending = c.pending, choice = c.choice,
  }
  local raw = rex.json.encode(saved)
  if self.state.bookmark ~= raw then self.state.bookmark = raw end
end

local function restore_position(c, saved)
  local side = saved.new and "new" or "old"
  local nearest = patch.nearest(c.rows, side, saved[side])
  c.cursor = nearest or math.max(1, math.min(saved.cursor, #c.rows))
  c.focus, c.offset = saved.focus, saved.offset
end

function resume.start(self)
  local c = self.cache
  if self.state.hidden_in or c.files or c.refreshing then return end
  local saved = self.state.bookmark and rex.json.decode(self.state.bookmark)
  if not saved then return review.load(self, nil) end
  c.override, c.choice = saved.override, saved.choice
  review.load(self, saved.scope, false, saved)
  if not c.files and saved.scope then
    c.override = nil
    review.load(self, nil)
    if c.files and not c.notice then c.notice = "Saved comparison unavailable · showing uncommitted changes" end
  elseif c.files and c.files[c.index] and c.files[c.index].path == saved.path then
    restore_position(c, saved)
    local row = c.rows[c.cursor]
    if saved.source and row and (row.new and "new" or "old") == saved.source.side then
      review.toggle(self)
      if c.source then
        c.source.cursor = math.min(saved.source.cursor, #c.source.rows)
        c.source.offset = saved.source.offset
      end
    end
  end
  if saved.pending and c.store then c.pending = true end
  self:redraw()
end

function resume.hide(self)
  local c = self.cache
  assert(not (c.prompting or c.sending or c.refreshing or c.opening_editor), "Reviewer is busy")
  local blocks = assert(rex.session.list_blocks {}).blocks
  local window
  for _, block in ipairs(blocks) do
    if block.block_id == self.id then window = block.window_id end
  end
  assert(window, "Reviewer is not in a window")
  local sibling
  for _, block in ipairs(blocks) do
    if block.window_id == window and block.block_id ~= self.id then sibling = true end
  end
  if not sibling then
    c.notice = "Last pane · Shift+Q to close"
    return { hidden = false }
  end
  resume.save(self)
  self.state.hidden_in = window
  local result, err = rex.session.detach_block { block_id = self.id }
  if not result then self.state.hidden_in = nil; error(tostring(err)) end
  c.picker, c.history, c.prefix, c.count = nil, nil, nil, nil
  feedback.reset(c)
  return { hidden = true }
end

function resume.show(self)
  self.state.hidden_in = nil
  local c = self.cache
  if c.files then
    feedback.reload(self)
    if not c.store then c.pending = nil end
    review.poll(self)
  elseif c.focus then
    resume.start(self)
  end
  self:redraw()
  return { resumed = true }
end

return resume
