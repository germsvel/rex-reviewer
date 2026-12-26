rex.plugin { name = "dev.reviewprobe", module = "view" }

rex.action {
  name = "open_review",
  title = "Open Review Probe",
  run = function(ctx)
    local proc = rex.block.call("com.superlogical.terminal", "process", { block_id = ctx.block_id })
    local cwd = assert(proc and proc.foreground and proc.foreground.cwd, "Focus a local terminal")
    local size = rex.block.call("com.superlogical.terminal", "size", { block_id = ctx.block_id })
    local wide = size.columns * size.cell_width_px >= size.rows * size.cell_height_px
    local git = rex.exec({ "git", "rev-parse", "--show-toplevel" }, { cwd = cwd })
    assert(git.ok, git.stderr)
    local root = git.stdout:gsub("\n$", "")
    local result, err = rex.session.new_split {
      anchor_id = ctx.block_id, direction = wide and "horizontal" or "vertical", side = "after", focus = true,
      layout = rex.layout.block { flavor = "dev.reviewprobe.view", label = "Reviewer", options = { root = root } },
    }
    assert(result, tostring(err))
    return result
  end,
}

rex.bind("ctrl+shift+r", "open_review")
rex.bind("z", "dev.reviewprobe.show")
