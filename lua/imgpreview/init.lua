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
  local resolved = require("imgpreview.image").resolve_path(vim.api.nvim_get_current_buf(), path)
  if not resolved then
    vim.notify("Could not resolve image path: " .. path, vim.log.levels.ERROR)
    return
  end
  require("imgpreview.png").load(resolved, function(data, err)
    if not data then
      return vim.notify("imgpreview.nvim: " .. err, vim.log.levels.ERROR)
    end
    vim.ui.img.set(data, { row = 3, col = 3, width = 30, height = 12 })
  end)
end

return M
