local config = require("imgpreview.config")
local renderer = require("imgpreview.renderer")

local M = {
  _setup = false,
}

local function ensure_setup()
  if M._setup then
    return
  end
  M.setup()
end

function M.setup(opts)
  if M._setup then
    return
  end

  renderer.setup(config.merge(opts))
  M._setup = true
end

function M.render_hovered_inline()
  ensure_setup()
  renderer.render_hovered_inline()
end

function M.render_hovered_popup()
  ensure_setup()
  renderer.render_hovered_popup()
end

function M.clear()
  ensure_setup()
  renderer.clear()
end

function M.debug_show(path)
  ensure_setup()
  local protocol = require("imgpreview.protocol")
  protocol.ensure_supported(function(supported)
    if not supported then
      return
    end

    local resolved = require("imgpreview.image").resolve_path(vim.api.nvim_get_current_buf(), path)
    if not resolved then
      vim.notify("Could not resolve image path: " .. path, vim.log.levels.ERROR)
      return
    end

    local image_id = protocol.next_image_id_value()
    local placement_id = protocol.next_placement_id_value()
    protocol.transmit_and_place_file(image_id, placement_id, resolved, 3, 3, 30, 12, 1, 1)
  end)
end

return M
