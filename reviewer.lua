local heading = rex.tui.style { fg = "#8bd5ca", bold = true }
local hint = rex.tui.style { fg = "#a5adcb" }

rex.block_type {
  name = "dev.rexreviewer.review",
  title = "Reviewer",
  keys = {
    j = function(self)
      self.state.selection = (self.state.selection or 1) + 1
    end,
    k = function(self)
      self.state.selection = math.max(1, (self.state.selection or 1) - 1)
    end,
    q = function(self)
      self:close()
    end,
  },
  draw = function(self, frame)
    local selection = self.state.selection or 1
    if frame.height < 3 or frame.width < 24 then
      frame:print(1, 1, heading("#" .. selection))
      return
    end

    frame:print(1, 1, heading("Hello from rex-reviewer!"))
    frame:print(1, math.ceil(frame.height / 2), "Current selection: " .. selection)
    frame:print(1, frame.height, hint("[j/k] Navigate  [q] Quit"))
  end,
}
