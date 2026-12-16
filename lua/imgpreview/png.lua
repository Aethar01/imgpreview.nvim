-- Loads an image as PNG bytes for vim.ui.img, converting other formats if needed.
local M = {}

local uv = vim.uv or vim.loop

local PNG_SIG = "\137PNG\r\n\26\n"
local MAX_RAW_PNG_BYTES = 512 * 1024
local MAX_THUMB_PX = 1024
local CACHE_LIMIT = 24

local converter_bin = (vim.fn.executable("magick") == 1 and "magick")
  or (vim.fn.executable("convert") == 1 and "convert")
  or (vim.fn.executable("sips") == 1 and "sips")
  or nil

---@type table<string, { mtime: integer, size: integer, data: string }>
local cache = {}
---@type string[]
local cache_order = {}
---@type vim.SystemObj?
local active_proc = nil

local function cache_touch(path)
  for i = #cache_order, 1, -1 do
    if cache_order[i] == path then
      table.remove(cache_order, i)
      break
    end
  end
  table.insert(cache_order, path)
end

local function cache_put(path, entry)
  cache_touch(path)
  if #cache_order > CACHE_LIMIT then
    local oldest = table.remove(cache_order, 1)
    cache[oldest] = nil
  end
  cache[path] = entry
end

local function is_png(data)
  return data:sub(1, 8) == PNG_SIG
end

local function has_png_signature(path)
  local fd = uv.fs_open(path, "r", 438)
  if not fd then
    return false
  end
  local head = uv.fs_read(fd, 8, 0)
  uv.fs_close(fd)
  return head == PNG_SIG
end

---@return string[]? cmd that converts {path} to PNG
---@return string? out file the PNG is written to (nil: stdout)
local function converter(path, downscale)
  if converter_bin == "magick" or converter_bin == "convert" then
    local ext = path:match("%.([^./\\]+)$")
    local lower = ext and ext:lower()
    local cmd = { converter_bin }
    if lower == "jpg" or lower == "jpeg" then
      table.insert(cmd, "-define")
      table.insert(cmd, "jpeg:size=" .. MAX_THUMB_PX .. "x" .. MAX_THUMB_PX)
    end
    table.insert(cmd, path .. "[0]")
    table.insert(cmd, "-auto-orient")
    table.insert(cmd, "-thumbnail")
    table.insert(cmd, MAX_THUMB_PX .. "x" .. MAX_THUMB_PX .. ">")
    table.insert(cmd, "-quality")
    table.insert(cmd, "10")
    table.insert(cmd, "png:-")
    return cmd
  elseif converter_bin == "sips" then -- macOS built-in; can't write to stdout
    local out = vim.fn.tempname() .. ".png"
    if downscale then
      return { "sips", "-Z", tostring(MAX_THUMB_PX), "-s", "format", "png", path, "--out", out }, out
    end
    return { "sips", "-s", "format", "png", path, "--out", out }, out
  end
end

function M.cancel()
  if active_proc then
    pcall(active_proc.kill, active_proc, "sigterm")
    active_proc = nil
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

---Calls {callback} with the PNG bytes for {path}, or nil and an error.
---@param path string
---@param callback fun(data: string?, err: string?)
function M.load(path, callback)
  local stat = uv.fs_stat(path)
  if not stat then
    return vim.schedule_wrap(callback)(nil, "cannot read " .. path)
  end
  local mtime = stat.mtime and stat.mtime.sec or 0
  local cached = cache[path]
  if cached and cached.mtime == mtime and cached.size == stat.size then
    cache_touch(path)
    return callback(cached.data)
  end

  local function done(data)
    cache_put(path, { mtime = mtime, size = stat.size, data = data })
    callback(data)
  end

  if (stat.size <= MAX_RAW_PNG_BYTES or not converter_bin) and has_png_signature(path) then
    return uv.fs_open(path, "r", 438, function(open_err, fd)
      if open_err or not fd then
        return vim.schedule(function() callback(nil, open_err or ("cannot read " .. path)) end)
      end
      uv.fs_read(fd, stat.size, 0, function(read_err, data)
        uv.fs_close(fd, function() end)
        vim.schedule(function()
          if read_err or not data or not is_png(data) then
            return callback(nil, read_err or ("cannot read " .. path))
          end
          done(data)
        end)
      end)
    end)
  end

  local cmd, out = converter(path, stat.size > MAX_RAW_PNG_BYTES)
  if not cmd then
    return vim.schedule_wrap(callback)(nil, "install ImageMagick to preview non-PNG images")
  end
  M.cancel()
  local proc
  proc = vim.system(cmd, { text = false }, vim.schedule_wrap(function(obj)
    if active_proc == proc then
      active_proc = nil
    end
    local png = obj.stdout
    if out then
      png = uv.fs_stat(out) and vim.fn.readblob(out) or nil
      uv.fs_unlink(out)
    end
    if obj.code ~= 0 or not png or not is_png(png) then
      return callback(nil, "failed to convert " .. path .. ": " .. vim.trim(obj.stderr or ""))
    end
    done(png)
  end))
  active_proc = proc
end

return M
