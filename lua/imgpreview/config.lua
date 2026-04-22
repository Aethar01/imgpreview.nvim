local M = {}

M.defaults = {
  cell_width_to_height_ratio = 0.5,
  transport = "file",
  warn_on_unsupported_terminal = true,
  force_terminal_support = nil,
  inline = {
    max_width_cells = 40,
    max_height_rows = 18,
    min_width_cells = 12,
    position = "below",
    top_padding_rows = 0,
    gutter_padding = 0,
  },
  popup = {
    max_width_cells = 60,
    max_height_rows = 20,
    min_width_cells = 20,
    border = "rounded",
    position = "center",
    cursor_anchor = "bottom-left",
  },
  supported_extensions = {
    png = true,
    jpg = true,
    jpeg = true,
    webp = true,
    gif = true,
    bmp = true,
    tif = true,
    tiff = true,
    avif = true,
  },
}

function M.merge(user)
  return vim.tbl_deep_extend("force", {}, M.defaults, user or {})
end

return M
