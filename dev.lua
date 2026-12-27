-- Load this checkout on a disposable Rex server.
require("rex_reviewer").setup {
  key = "ctrl+shift+r",
  ask_key = "a",
  editor = { "nvim", "--clean", "-n", "-i", "NONE", "+{line}", "--", "{file}" },
  -- Only this development config accepts the disposable test receiver.
  agents = { ["review-probe"] = rex.fs.script_dir() .. "/receiver.py" },
}
