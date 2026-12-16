-- Loads an image as PNG bytes for vim.ui.img, converting other formats if needed.
local M = {}

---@type table<string, { mtime: integer, data: string }>
local cache = {}

local function is_png(data)
  return data:sub(1, 8) == "\137PNG\r\n\26\n"
end

---@return string[]? cmd that converts {path} to PNG
---@return string? out file the PNG is written to (nil: stdout)
local function converter(path)
  if vim.fn.executable("magick") == 1 then
    return { "magick", path .. "[0]", "png:-" }
  elseif vim.fn.executable("convert") == 1 then
    return { "convert", path .. "[0]", "png:-" }
  elseif vim.fn.executable("sips") == 1 then -- macOS built-in; can't write to stdout
    local out = vim.fn.tempname() .. ".png"
    return { "sips", "-s", "format", "png", path, "--out", out }, out
  end
end

---Width and height in pixels, read from the PNG header.
---@param data string PNG bytes
---@return { width: integer, height: integer }
function M.dimensions(data)
  local w1, w2, w3, w4, h1, h2, h3, h4 = data:byte(17, 24)
  local width = ((w1 * 256 + w2) * 256 + w3) * 256 + w4
  local height = ((h1 * 256 + h2) * 256 + h3) * 256 + h4
  return { width = math.max(width, 1), height = math.max(height, 1) }
end

---Calls {callback} (scheduled) with the PNG bytes for {path}, or nil and an error.
---@param path string
---@param callback fun(data: string?, err: string?)
function M.load(path, callback)
  local stat = vim.uv.fs_stat(path)
  if not stat then
    return vim.schedule_wrap(callback)(nil, "cannot read " .. path)
  end
  local cached = cache[path]
  if cached and cached.mtime == stat.mtime.sec then
    return vim.schedule_wrap(callback)(cached.data)
  end

  local function done(data)
    cache[path] = { mtime = stat.mtime.sec, data = data }
    callback(data)
  end

  local data = vim.fn.readblob(path)
  if is_png(data) then
    return vim.schedule(function() done(data) end)
  end

  local cmd, out = converter(path)
  if not cmd then
    return vim.schedule_wrap(callback)(nil, "install ImageMagick to preview non-PNG images")
  end
  vim.system(cmd, { text = false }, vim.schedule_wrap(function(obj)
    local png = obj.stdout
    if out then
      png = vim.uv.fs_stat(out) and vim.fn.readblob(out) or nil
      vim.uv.fs_unlink(out)
    end
    if obj.code ~= 0 or not png or not is_png(png) then
      return callback(nil, "failed to convert " .. path .. ": " .. vim.trim(obj.stderr or ""))
    end
    done(png)
  end))
end

return M
