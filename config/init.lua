-- Installed by rex-pixel-office/tools/switch.sh.
rex.plugin{ name = "pixel-office", module = "pixel-office" }

local OFFICE = "local.pixeloffice.office"

rex.action{
  name  = "pixel_office",
  title = "Pixel Office: Show or Hide Beside This Pane",
  description = "Show every coding agent as a character in a small office, next to what you're doing.",
  run   = function(ctx)
    local view, err = rex.session.view{}
    if err ~= nil then error(err, 0) end
    for _, window in ipairs(view.windows or {}) do
      if window.window_id == view.active_window_id then
        for _, layer in ipairs(window.layers or {}) do
          for _, block in ipairs(layer.blocks or {}) do
            if block.flavor == OFFICE then
              local _, failed = rex.call("block.close", { session_id = view.session_id, block_id = block.block_id })
              if failed ~= nil then error(failed, 0) end
              return
            end
          end
        end
      end
    end
    local _, failed = rex.session.new_split{
      anchor_id = ctx.block_id, direction = "horizontal", side = "after", ratio = 0.68, focus = false,
      layout = rex.layout.block{ flavor = OFFICE },
    }
    if failed ~= nil then error(failed, 0) end
  end,
}

rex.action{
  name  = "pixel_office_tab",
  title = "Pixel Office: Open in a New Tab",
  run   = function()
    local _, err = rex.session.new_window{ layout = rex.layout.block{ flavor = OFFICE } }
    if err ~= nil then error(err, 0) end
  end,
}
