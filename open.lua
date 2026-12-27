-- Looks for an office beside the pane this runs in, by its label, and closes it. Prints "closed" or "none".
local view, err = rex.call("session.view", { session_id = rex.session_id })
if err ~= nil then error(err, 0) end
local found = "none"
for _, window in ipairs(view.windows or {}) do
  local here, offices = false, {}
  for _, layer in ipairs(window.layers or {}) do
    for _, block in ipairs(layer.blocks or {}) do
      if block.block_id == rex.args.block then here = true end
      if block.label == rex.args.label then offices[#offices + 1] = block.block_id end
    end
  end
  for _, id in ipairs(here and offices or {}) do
    local _, failed = rex.call("block.close", { session_id = rex.session_id, block_id = id })
    if failed ~= nil then error(failed, 0) end
    found = "closed"
  end
end
print(found)
