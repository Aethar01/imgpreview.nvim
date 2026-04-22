local M = {
  warned = false,
  next_image_id = 1,
  next_placement_id = 1,
  tmux_status_position = nil,
  config = {
    warn_on_unsupported_terminal = true,
    force_terminal_support = nil,
  },
}

local function b64(data)
  return vim.base64.encode(data)
end

local function take_next_id(field)
  local value = M[field]
  M[field] = value + 1
  return value
end

local function write_stdout(data)
  if vim.api.nvim_ui_send then
    local ok = pcall(vim.api.nvim_ui_send, data)
    if ok then
      return true
    end
  end

  local ok = pcall(function()
    io.stdout:write(data)
    io.stdout:flush()
  end)
  return ok
end

local function running_inside_tmux()
  return vim.env.TMUX ~= nil and vim.env.TMUX ~= ""
end

local function wrap_for_tmux_passthrough(data)
  if not running_inside_tmux() then
    return data
  end

  return "\27Ptmux;" .. data:gsub("\27", "\27\27") .. "\27\\"
end

local function detect_tmux_status_position()
  if not running_inside_tmux() then
    return nil
  end

  if M.tmux_status_position ~= nil then
    return M.tmux_status_position
  end

  local ok, result = pcall(vim.fn.system, {
    "tmux",
    "display-message",
    "-p",
    "#{?status,#{status-position},off}",
  })

  if not ok then
    M.tmux_status_position = false
    return nil
  end

  if vim.v.shell_error ~= 0 then
    M.tmux_status_position = false
    return nil
  end

  local position = vim.trim(result)
  if position == "top" or position == "bottom" or position == "off" then
    M.tmux_status_position = position
    return position
  end

  M.tmux_status_position = false
  return nil
end

local function adjust_row_for_terminal(row)
  if detect_tmux_status_position() == "top" then
    return row + 1
  end

  return row
end

local function warn_unsupported_once()
  if not M.config.warn_on_unsupported_terminal or M.warned then
    return
  end

  M.warned = true
  vim.schedule(function()
    vim.notify(
      "imgpreview.nvim requires a terminal with Kitty graphics protocol support.",
      vim.log.levels.WARN
    )
  end)
end

local function with_saved_cursor(data)
  return string.format("\27[s%s\27[u", data)
end

local function apc(control, payload)
  if payload == nil then
    payload = ""
  end
  return string.format("\27_G%s;%s\27\\", control, payload)
end

local function detect_support_from_env()
  local term = vim.env.TERM or ""
  local term_program = vim.env.TERM_PROGRAM or ""

  return term == "xterm-kitty"
    or term == "xterm-ghostty"
    or term_program == "WezTerm"
    or term_program == "ghostty"
    or vim.env.KITTY_WINDOW_ID ~= nil
    or vim.env.GHOSTTY_BIN_DIR ~= nil
    or vim.env.WEZTERM_EXECUTABLE ~= nil
    or vim.env.WEZTERM_PANE ~= nil
end

function M.is_supported_terminal()
  if M.config.force_terminal_support ~= nil then
    return M.config.force_terminal_support
  end

  return detect_support_from_env()
end

function M.ensure_supported(callback)
  local supported = M.is_supported_terminal()
  if not supported then
    warn_unsupported_once()
  end

  if callback == nil then
    return supported
  end

  vim.schedule(function()
    callback(supported)
  end)
end

function M.setup(config)
  M.config = vim.tbl_deep_extend("force", {}, M.config, config or {})
  M.warned = false
  M.tmux_status_position = nil
end

function M.next_ids()
  return take_next_id("next_image_id"), take_next_id("next_placement_id")
end

function M.next_image_id_value()
  return take_next_id("next_image_id")
end

function M.next_placement_id_value()
  return take_next_id("next_placement_id")
end

function M.send(control, payload)
  return write_stdout(wrap_for_tmux_passthrough(apc(control, payload)))
end

function M.transmit_file(image_id, path, quiet)
  local payload = b64(path)
  return M.send(string.format("a=t,i=%d,t=f,f=100,q=%d", image_id, quiet or 1), payload)
end

function M.transmit_and_place_file(image_id, placement_id, path, row, col, width_cells, height_rows, quiet, z_index)
  local cursor = string.format("\27[%d;%dH", adjust_row_for_terminal(row), col)
  local payload = b64(path)
  local control = string.format(
    "a=T,i=%d,p=%d,t=f,f=100,c=%d,r=%d,C=1,q=%d,z=%d",
    image_id,
    placement_id,
    width_cells,
    height_rows,
    quiet or 1,
    z_index or 0
  )
  return write_stdout(wrap_for_tmux_passthrough(with_saved_cursor(cursor .. apc(control, payload))))
end

function M.place(image_id, placement_id, row, col, width_cells, height_rows, z_index)
  local cursor = string.format("\27[%d;%dH", adjust_row_for_terminal(row), col)
  local control = string.format(
    "a=p,i=%d,p=%d,c=%d,r=%d,C=1,q=1,z=%d",
    image_id,
    placement_id,
    width_cells,
    height_rows,
    z_index or 0
  )
  return write_stdout(wrap_for_tmux_passthrough(with_saved_cursor(cursor .. apc(control, ""))))
end

function M.delete_placement(image_id, placement_id)
  return M.send(string.format("a=d,d=i,i=%d,p=%d,q=1", image_id, placement_id), "")
end

return M
