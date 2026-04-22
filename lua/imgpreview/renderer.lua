local image = require("imgpreview.image")
local protocol = require("imgpreview.protocol")

local M = {
  ns = vim.api.nvim_create_namespace("imgpreview.nvim"),
  augroup = vim.api.nvim_create_augroup("ImgPreview", { clear = true }),
  config = nil,
  cache = {
    images = {},
    inline = nil,
    popup = nil,
    render_serial = 0,
  },
}

local function schedule_redraw()
  vim.schedule(function()
    vim.schedule(function()
      if vim.api.nvim_get_mode().mode ~= "c" then
        pcall(vim.cmd, "redraw!")
      end
    end)
  end)
end

local function wininfo(winid)
  winid = (winid == 0 or winid == nil) and vim.api.nvim_get_current_win() or winid

  local info = vim.fn.getwininfo(winid)[1]
  if not info then
    return nil
  end

  local pos = vim.fn.win_screenpos(winid)
  if not pos or not pos[1] or not pos[2] then
    return nil
  end

  return {
    topline = info.topline,
    botline = info.botline,
    textoff = info.textoff,
    winrow = pos[1],
    wincol = pos[2],
  }
end

local function source_window_ready(bufnr, winid)
  return vim.api.nvim_buf_is_valid(bufnr)
    and vim.api.nvim_win_is_valid(winid)
    and vim.api.nvim_win_get_buf(winid) == bufnr
end

local function preview_size(path, max_width_cells, max_height_rows)
  local dims = image.dimensions(path) or { width = 1, height = 1 }
  local width_cells = math.max(M.config.inline.min_width_cells, math.min(max_width_cells, dims.width))
  local height_rows = math.ceil((dims.height / dims.width) * width_cells * M.config.cell_width_to_height_ratio)
  height_rows = math.max(1, math.min(max_height_rows, height_rows))
  return width_cells, height_rows
end

local function ensure_image(path)
  local cached = M.cache.images[path]
  if cached then
    return cached
  end

  cached = {
    image_id = protocol.next_image_id_value(),
  }
  M.cache.images[path] = cached
  return cached
end

local function blank_lines(rows, cols)
  local lines = {}
  local filler = string.rep(" ", math.max(cols, 1))
  for _ = 1, rows do
    table.insert(lines, { { filler, "Normal" } })
  end
  return lines
end

local function inline_blank_lines(height_rows, width_cells)
  return blank_lines(height_rows + M.config.inline.top_padding_rows, width_cells)
end

local function clear_inline()
  local inline = M.cache.inline
  if not inline then
    return
  end

  protocol.delete_placement(inline.image_id, inline.placement_id)
  if vim.api.nvim_buf_is_valid(inline.bufnr) then
    vim.api.nvim_buf_clear_namespace(inline.bufnr, M.ns, 0, -1)
  end
  M.cache.inline = nil
  schedule_redraw()
end

local function clear_popup()
  local popup = M.cache.popup
  if not popup then
    return
  end

  protocol.delete_placement(popup.image_id, popup.placement_id)
  if popup.win and vim.api.nvim_win_is_valid(popup.win) then
    vim.api.nvim_win_close(popup.win, true)
  end
  if popup.buf and vim.api.nvim_buf_is_valid(popup.buf) then
    vim.api.nvim_buf_delete(popup.buf, { force = true })
  end
  M.cache.popup = nil
  schedule_redraw()
end

local function clear_all()
  M.cache.render_serial = M.cache.render_serial + 1
  clear_inline()
  clear_popup()
end

local function hovered_match(bufnr)
  local pos = vim.api.nvim_win_get_cursor(0)
  local lnum = pos[1]
  local col = pos[2]
  local line = vim.api.nvim_get_current_line()

  for _, match in ipairs(image.scan_line(bufnr, line, lnum, M.config)) do
    if col >= match.start_col and col <= match.end_col then
      return match
    end
  end

  return nil
end

local function same_match(left, right)
  if not left or not right then
    return false
  end

  return left.path == right.path
    and left.lnum == right.lnum
    and left.start_col == right.start_col
    and left.end_col == right.end_col
end

local function current_match_still_hovered(bufnr, expected_match)
  return same_match(expected_match, hovered_match(bufnr))
end

local function place_image(cached, path, placement_id, row, col, width_cells, height_rows, z_index)
  protocol.transmit_and_place_file(cached.image_id, placement_id, path, row, col, width_cells, height_rows, 1, z_index)
end

local function validate_render_source(bufnr, winid, match)
  if not source_window_ready(bufnr, winid) then
    return false
  end

  return current_match_still_hovered(bufnr, match)
end

local function render_inline_match(match, bufnr, winid)
  if not match or not protocol.is_supported_terminal() then
    return
  end

  if not source_window_ready(bufnr, winid) then
    return
  end

  local info = wininfo(winid)
  if not info then
    return
  end

  clear_all()

  local cached = ensure_image(match.path)
  local width_cells, height_rows = preview_size(match.path, M.config.inline.max_width_cells, M.config.inline.max_height_rows)
  local placement_id = protocol.next_placement_id_value()
  local prefix = vim.api.nvim_buf_get_text(bufnr, match.lnum - 1, 0, match.lnum - 1, match.start_col, {})[1] or ""
  local screen_col = info.wincol + info.textoff + vim.fn.strdisplaywidth(prefix) + 1 + M.config.inline.gutter_padding
  local screen_row = info.winrow + (match.lnum - info.topline) + 1 + M.config.inline.top_padding_rows
  local render_serial = M.cache.render_serial + 1
  M.cache.render_serial = render_serial

  vim.api.nvim_buf_set_extmark(bufnr, M.ns, match.lnum - 1, 0, {
    virt_lines = inline_blank_lines(height_rows, width_cells),
    virt_lines_above = false,
    invalidate = true,
  })

  M.cache.inline = {
    bufnr = bufnr,
    winid = winid,
    image_id = cached.image_id,
    placement_id = placement_id,
    match = vim.deepcopy(match),
  }

  vim.schedule(function()
    if M.cache.render_serial ~= render_serial then
      return
    end
    if not vim.api.nvim_buf_is_valid(bufnr) or not vim.api.nvim_win_is_valid(winid) then
      return
    end

    vim.cmd("redraw")
    place_image(cached, match.path, placement_id, screen_row, screen_col, width_cells, height_rows, -1)
  end)
end

function M.render_hovered_inline()
  local bufnr = vim.api.nvim_get_current_buf()
  local winid = vim.api.nvim_get_current_win()
  local match = hovered_match(bufnr)
  if not match then
    vim.notify("No local image path under cursor.", vim.log.levels.INFO)
    return
  end

  protocol.ensure_supported(function(supported)
    if not supported then
      return
    end
    if not validate_render_source(bufnr, winid, match) then
      return
    end

    local info = wininfo(winid)
    if not info then
      vim.notify("imgpreview.nvim could not resolve the current window position.", vim.log.levels.WARN)
      return
    end

    render_inline_match(match, bufnr, winid)
  end)
end

local function popup_border_padding(border)
  if border == nil or border == "none" then
    return 0
  end
  return 1
end

local function clamp(value, min_value, max_value)
  return math.max(min_value, math.min(max_value, value))
end

local function rect_fits(row, col, max_row, max_col)
  return row >= 0 and row <= max_row and col >= 0 and col <= max_col
end

local function scaled_popup_height(base_width, base_height, width)
  return math.max(1, math.ceil(base_height * (width / base_width)))
end

local function popup_candidate_positions(anchor, source_row, cursor_col, total_width, total_height)
  if anchor == "center" then
    return {
      { row = source_row - math.floor(total_height / 2), col = cursor_col - math.floor(total_width / 2) },
      { row = source_row - total_height, col = cursor_col + 1 },
      { row = source_row + 1, col = cursor_col + 1 },
      { row = source_row - total_height, col = cursor_col - total_width },
      { row = source_row + 1, col = cursor_col - total_width },
    }
  end

  if anchor == "top-left" then
    return {
      { row = source_row + 1, col = cursor_col + 1 },
      { row = source_row + 1, col = cursor_col - total_width },
      { row = source_row - total_height, col = cursor_col + 1 },
      { row = source_row - total_height, col = cursor_col - total_width },
    }
  end

  return {
    { row = source_row - total_height, col = cursor_col + 1 },
    { row = source_row - total_height, col = cursor_col - total_width },
    { row = source_row + 1, col = cursor_col + 1 },
    { row = source_row + 1, col = cursor_col - total_width },
  }
end

local function fallback_popup_position(source_row, source_col, source_end_col, cursor_col, total_width, total_height, max_row, max_col)
  local right_col = math.max(source_end_col + 2, cursor_col + 1)
  if right_col + total_width - 1 <= vim.o.columns then
    return clamp(source_row, 0, max_row), clamp(right_col - 1, 0, max_col)
  end

  local left_col = math.min(source_col - total_width - 1, cursor_col - total_width)
  if left_col >= 0 then
    return clamp(source_row, 0, max_row), clamp(left_col, 0, max_col)
  end

  return clamp(source_row - total_height, 0, max_row), clamp(cursor_col + 1, 0, max_col)
end

local function fit_popup_near_cursor(anchor, source_row, cursor_col, width_cells, height_rows, border_pad, min_width_cells)
  for candidate_width = width_cells, min_width_cells, -1 do
    local candidate_height = scaled_popup_height(width_cells, height_rows, candidate_width)
    local total_width = candidate_width + border_pad * 2
    local total_height = candidate_height + border_pad * 2
    local max_col = math.max(0, vim.o.columns - total_width)
    local max_row = math.max(0, vim.o.lines - total_height - 1)
    local candidates = popup_candidate_positions(anchor, source_row, cursor_col, total_width, total_height)

    for _, candidate in ipairs(candidates) do
      if rect_fits(candidate.row, candidate.col, max_row, max_col) then
        return candidate.row, candidate.col, candidate_width, candidate_height
      end
    end
  end
end

local function popup_geometry(width_cells, height_rows, winid, match)
  local border_pad = popup_border_padding(M.config.popup.border)
  local total_width = width_cells + border_pad * 2
  local total_height = height_rows + border_pad * 2
  local max_col = math.max(0, vim.o.columns - total_width)
  local max_row = math.max(0, vim.o.lines - total_height - 1)

  if M.config.popup.position == "cursor" then
    local info = wininfo(winid)
    if info and match then
      local bufnr = vim.api.nvim_win_get_buf(winid)
      local cursor = vim.api.nvim_win_get_cursor(winid)
      local line = vim.api.nvim_buf_get_lines(bufnr, match.lnum - 1, match.lnum, false)[1] or ""
      local before = line:sub(1, match.start_col)
      local within = line:sub(match.start_col + 1, match.end_col)
      local before_cursor = line:sub(1, cursor[2])
      local source_row = info.winrow + (match.lnum - info.topline) - 1
      local source_col = info.wincol + info.textoff + vim.fn.strdisplaywidth(before)
      local source_width = math.max(1, vim.fn.strdisplaywidth(within))
      local source_end_col = source_col + source_width - 1
      local cursor_col = info.wincol + info.textoff + vim.fn.strdisplaywidth(before_cursor)

      local anchor = M.config.popup.cursor_anchor or "bottom-left"
      local row, col, fitted_width, fitted_height = fit_popup_near_cursor(
        anchor,
        source_row,
        cursor_col,
        width_cells,
        height_rows,
        border_pad,
        M.config.popup.min_width_cells
      )
      if row and col then
        return row, col, border_pad, fitted_width, fitted_height
      end

      row, col = fallback_popup_position(
        source_row,
        source_col,
        source_end_col,
        cursor_col,
        total_width,
        total_height,
        max_row,
        max_col
      )
      return row, col, border_pad, width_cells, height_rows
    end
  end

  local row = math.floor((vim.o.lines - total_height) / 2)
  local col = math.floor((vim.o.columns - total_width) / 2)
  return clamp(row, 0, max_row), clamp(col, 0, max_col), border_pad, width_cells, height_rows
end

local function popup_lines(height_rows, width_cells)
  local lines = {}
  for _ = 1, height_rows do
    table.insert(lines, string.rep(" ", width_cells))
  end
  return lines
end

function M.render_hovered_popup()
  local bufnr = vim.api.nvim_get_current_buf()
  local winid = vim.api.nvim_get_current_win()
  local match = hovered_match(bufnr)
  if not match then
    vim.notify("No local image path under cursor.", vim.log.levels.INFO)
    return
  end

  protocol.ensure_supported(function(supported)
    if not supported then
      return
    end
    if not validate_render_source(bufnr, winid, match) then
      return
    end

    clear_all()

    local cached = ensure_image(match.path)
    local width_cells, height_rows = preview_size(match.path, M.config.popup.max_width_cells, M.config.popup.max_height_rows)
    width_cells = math.max(width_cells, M.config.popup.min_width_cells)

    local row, col, border_pad, popup_width, popup_height = popup_geometry(width_cells, height_rows, winid, match)

    local popup_buf = vim.api.nvim_create_buf(false, true)
    vim.bo[popup_buf].bufhidden = "wipe"
    vim.api.nvim_buf_set_lines(popup_buf, 0, -1, false, popup_lines(popup_height, popup_width))

    local popup_win = vim.api.nvim_open_win(popup_buf, false, {
      relative = "editor",
      row = row,
      col = col,
      width = popup_width,
      height = popup_height,
      style = "minimal",
      border = M.config.popup.border,
      focusable = false,
    })

    local pos = vim.fn.win_screenpos(popup_win)
    local placement_id = protocol.next_placement_id_value()
    place_image(cached, match.path, placement_id, pos[1] + border_pad, pos[2] + border_pad, popup_width, popup_height, 1)

    M.cache.popup = {
      buf = popup_buf,
      win = popup_win,
      image_id = cached.image_id,
      placement_id = placement_id,
      match = vim.deepcopy(match),
      source_bufnr = bufnr,
      source_winid = winid,
    }
  end)
end

local function rerender_inline()
  local inline = M.cache.inline
  if not inline then
    clear_all()
    return
  end

  local match = vim.deepcopy(inline.match)
  local bufnr = inline.bufnr
  local winid = inline.winid
  clear_all()

  vim.schedule(function()
    render_inline_match(match, bufnr, winid)
  end)
end

local function rerender_popup()
  local popup = M.cache.popup
  if not popup then
    clear_all()
    return
  end

  local match = vim.deepcopy(popup.match)
  local bufnr = popup.source_bufnr
  local winid = popup.source_winid
  clear_all()

  vim.schedule(function()
    if not source_window_ready(bufnr, winid) then
      return
    end
    local current = vim.api.nvim_win_get_cursor(winid)
    if current[1] ~= match.lnum or current[2] < match.start_col or current[2] > match.end_col then
      return
    end
    M.render_hovered_popup()
  end)
end

function M.clear()
  clear_all()
end

function M.setup(config)
  M.config = config
  protocol.setup({
    warn_on_unsupported_terminal = config.warn_on_unsupported_terminal,
    force_terminal_support = config.force_terminal_support,
  })

  vim.api.nvim_create_autocmd({
    "CursorMoved",
    "CursorMovedI",
    "WinScrolled",
    "BufLeave",
    "BufHidden",
    "BufWipeout",
    "InsertEnter",
    "CmdlineEnter",
    "TextChanged",
    "TextChangedI",
  }, {
    group = M.augroup,
    callback = function()
      clear_all()
    end,
  })

  vim.api.nvim_create_autocmd("VimResized", {
    group = M.augroup,
    callback = function()
      if M.cache.popup then
        rerender_popup()
      else
        rerender_inline()
      end
    end,
  })

  vim.api.nvim_create_autocmd("VimLeavePre", {
    group = M.augroup,
    callback = function()
      clear_all()
    end,
  })
end

return M
