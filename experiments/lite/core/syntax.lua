-- Lite's bundled language modules call syntax.add at load time.
local syntax = { items = {} }

function syntax.add(grammar)
  table.insert(syntax.items, grammar)
end

return syntax
