-- A disposable placement probe, separate from the reading prototype.
local function swap(a, b)
  local result, err = rex.session.swap_blocks { block_id = a, other_block_id = b }
  assert(result, tostring(err))
end

local function read_line(self)
  local file = assert(rex.fs.read(self.options.root .. "/experiments/sample.txt"))
  local index = 0
  for row in file:gmatch("([^\n]*)\n") do
    index = index + 1
    if index == self.state.line then self.cache.text = row; return end
  end
  self.cache.text = nil
end

local function edit(self)
  if self.cache.editor then return end
  local line = self.state.line or 1
  local session = rex.session.view{}.session_id
  local window, err = rex.session.new_window {
    focus = false,
    window_label = "Parked reviewer",
    layout = rex.layout.block {
      flavor = "com.superlogical.terminal.shell",
      options = {
        cwd = self.options.root,
        command = { "nvim", "--clean", "-n", "-i", "NONE", "+" .. line, "--", "experiments/sample.txt" },
        exit = { on_completion = false },
      },
    },
  }
  assert(window, tostring(err))
  local editor = window.block_ids[1]
  self.cache.editor = editor
  swap(self.id, editor)
  rex.session.focus_block { block_id = editor }
  local function poll()
    local process = rex.block.call("com.superlogical.terminal", "process", { block_id = editor })
    if process and not process.last_exit then
      self:after(0.3, poll)
      return
    end
    self.cache.editor = nil
    if not process then return end
    swap(self.id, editor)
    rex.session.focus_block { block_id = self.id }
    local closed, failure = rex.call("block.close", { session_id = session, block_id = editor })
    assert(closed, tostring(failure))
    read_line(self)
    self.state.returned = true
    self:redraw()
  end
  self:after(0.3, poll)
end

rex.block_type {
  name = "dev.reviewprobe.view",
  title = "Review Probe",
  methods = {
    show = {
      title = "Show Location", keys = "g",
      args = { line = "number?" },
      run = function(self, args)
        local line = args.line or 1
        assert(type(line) == "number" and line >= 1 and line <= 3 and line % 1 == 0)
        self.state.line = line
        read_line(self)
        self:redraw()
        return { line = line }
      end,
    },
    edit = { title = "Edit Sample", keys = "i", run = edit },
  },
  draw = function(self, frame)
    frame:print(1, 1, self.options.root or "no root")
    frame:print(1, 2, "sample.txt:" .. (self.state.line or 1))
    if self.cache.text then frame:print(1, 4, self.cache.text) end
    if self.state.returned then frame:print(1, 3, "Back from editor") end
  end,
}
