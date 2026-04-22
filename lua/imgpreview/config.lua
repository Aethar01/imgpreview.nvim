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
  local merged = vim.tbl_deep_extend("force", {}, M.defaults, user or {})

  if user then
    if user.max_width_cells ~= nil and (not user.inline or user.inline.max_width_cells == nil) then
      merged.inline.max_width_cells = user.max_width_cells
    end
    if user.max_height_rows ~= nil and (not user.inline or user.inline.max_height_rows == nil) then
      merged.inline.max_height_rows = user.max_height_rows
    end
    if user.min_width_cells ~= nil and (not user.inline or user.inline.min_width_cells == nil) then
      merged.inline.min_width_cells = user.min_width_cells
    end
    if user.inline_position ~= nil and (not user.inline or user.inline.position == nil) then
      merged.inline.position = user.inline_position
    end
    if user.inline_top_padding_rows ~= nil and (not user.inline or user.inline.top_padding_rows == nil) then
      merged.inline.top_padding_rows = user.inline_top_padding_rows
    end
    if user.gutter_padding ~= nil and (not user.inline or user.inline.gutter_padding == nil) then
      merged.inline.gutter_padding = user.gutter_padding
    end
    if user.popup_max_width_cells ~= nil and (not user.popup or user.popup.max_width_cells == nil) then
      merged.popup.max_width_cells = user.popup_max_width_cells
    end
    if user.popup_max_height_rows ~= nil and (not user.popup or user.popup.max_height_rows == nil) then
      merged.popup.max_height_rows = user.popup_max_height_rows
    end
    if user.popup_position ~= nil and (not user.popup or user.popup.position == nil) then
      merged.popup.position = user.popup_position
    end
    if user.popup_cursor_anchor ~= nil and (not user.popup or user.popup.cursor_anchor == nil) then
      merged.popup.cursor_anchor = user.popup_cursor_anchor
    end
  end

  return merged
end

return M
