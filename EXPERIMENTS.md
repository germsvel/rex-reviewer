# Rex block experiments

Observed on macOS, server 1.1.0-preview.4, API 69. See [README](README.md)
for the isolated server and CLI smoke tests.

## A. Git and files

No helper process is needed for a small Git query beyond Git itself. In a key
callback we ran `git status --short` and `git diff`, and read `probe.lua` with
`rex.fs.read`. Pass an argument list, not a shell string. Set `cwd` explicitly:
the default was not our checkout. `rex.fs.script_dir()` locates the plugin,
not necessarily the repository the user wants to review.

`rex.exec.start` returned a running handle. We read a file before `:wait()`
returned the status output. For one query `rex.exec` is simpler. Check both
launch failure (`nil, err`) and `result.ok`: a nonexistent ref returned code
128 and stderr. The viewer sets a three-second timeout. `on_exit` was ignored
with a log warning. See [Lua API](https://www.superlogical.com/rex/docs/reference/lua.md#rexexecargv-opts)
for streaming callbacks and timeout behavior. We haven't benchmarked large diffs
or established output limits. Keep I/O out of `draw`.

## B. Viewing changes

The block renders the visible slice of a unified Git patch. VT capture confirmed
addition/deletion colors and three highlighted lines after `v j j`. `f` on an
addition showed the matching source line and returned to the same diff row.
The mapping is deliberately new-side only. Lines are clipped, not wrapped.

`on.mouse` receives one-based coordinates; a synthetic `block.event` at x=4,
y=9 arrived as x=5, y=10. Use `kind` (`press`, `drag`), not `action`. This
tests line selection, not character selection or copying. `rex.tui` exposed
`style`, `field` and `text_view`, but no obvious syntax highlighter. Diff
colors aren't language highlighting. Test actual pointer gestures and long
Unicode lines before choosing a renderer.
