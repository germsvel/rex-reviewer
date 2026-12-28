-- Load this checkout on a disposable Rex server.
require("rex_reviewer").setup {
  key = "ctrl+shift+r",
  ask_key = "a",
  -- Only this development config accepts the disposable test receiver.
  agents = { ["review-probe"] = rex.fs.script_dir() .. "/test/receiver.py" },
}
