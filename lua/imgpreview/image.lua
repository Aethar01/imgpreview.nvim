local uv = vim.uv or vim.loop

local M = {}

local function read_file_prefix(path, length)
  local fd = uv.fs_open(path, "r", 420)
  if not fd then
    return nil
  end

  local data = uv.fs_read(fd, length, 0)
  uv.fs_close(fd)
  return data
end

local function be16(data, i)
  local a, b = data:byte(i, i + 1)
  if not a or not b then
    return nil
  end
  return a * 256 + b
end

local function be24(data, i)
  local a, b, c = data:byte(i, i + 2)
  if not a or not b or not c then
    return nil
  end
  return a * 65536 + b * 256 + c
end

local function be32(data, i)
  local a, b, c, d = data:byte(i, i + 3)
  if not a or not b or not c or not d then
    return nil
  end
  return (((a * 256) + b) * 256 + c) * 256 + d
end

local function le16(data, i)
  local a, b = data:byte(i, i + 1)
  if not a or not b then
    return nil
  end
  return a + b * 256
end

local function le24(data, i)
  local a, b, c = data:byte(i, i + 2)
  if not a or not b or not c then
    return nil
  end
  return a + b * 256 + c * 65536
end

local function le32(data, i)
  local a, b, c, d = data:byte(i, i + 3)
  if not a or not b or not c or not d then
    return nil
  end
  return a + b * 256 + c * 65536 + d * 16777216
end

local function parse_png(data)
  if data:sub(1, 8) ~= "\137PNG\r\n\26\n" then
    return nil
  end
  local width = be32(data, 17)
  local height = be32(data, 21)
  if width and height then
    return { width = width, height = height }
  end
end

local function parse_gif(data)
  local sig = data:sub(1, 6)
  if sig ~= "GIF87a" and sig ~= "GIF89a" then
    return nil
  end
  local width = le16(data, 7)
  local height = le16(data, 9)
  if width and height then
    return { width = width, height = height }
  end
end

local function parse_bmp(data)
  if data:sub(1, 2) ~= "BM" then
    return nil
  end
  local width = le32(data, 19)
  local height = le32(data, 23)
  if width and height then
    return { width = width, height = math.abs(height) }
  end
end

local function parse_webp(data)
  if data:sub(1, 4) ~= "RIFF" or data:sub(9, 12) ~= "WEBP" then
    return nil
  end

  local chunk = data:sub(13, 16)
  if chunk == "VP8X" then
    local width = le24(data, 25)
    local height = le24(data, 28)
    if width and height then
      return { width = width + 1, height = height + 1 }
    end
  elseif chunk == "VP8 " then
    local width = le16(data, 27)
    local height = le16(data, 29)
    if width and height then
      return { width = bit.band(width, 0x3FFF), height = bit.band(height, 0x3FFF) }
    end
  elseif chunk == "VP8L" then
    local b1, b2, b3, b4 = data:byte(22, 25)
    if b1 and b2 and b3 and b4 then
      local width = 1 + b1 + bit.lshift(bit.band(b2, 0x3F), 8)
      local height = 1 + bit.rshift(bit.band(b2, 0xC0), 6) + bit.lshift(b3, 2) + bit.lshift(bit.band(b4, 0x0F), 10)
      return { width = width, height = height }
    end
  end
end

local function parse_jpeg(data)
  if data:byte(1) ~= 0xFF or data:byte(2) ~= 0xD8 then
    return nil
  end

  local i = 3
  while i < #data do
    if data:byte(i) ~= 0xFF then
      i = i + 1
    else
      local marker = data:byte(i + 1)
      if not marker then
        return nil
      end

      if marker == 0xC0 or marker == 0xC1 or marker == 0xC2 or marker == 0xC3
        or marker == 0xC5 or marker == 0xC6 or marker == 0xC7
        or marker == 0xC9 or marker == 0xCA or marker == 0xCB
        or marker == 0xCD or marker == 0xCE or marker == 0xCF then
        local height = be16(data, i + 5)
        local width = be16(data, i + 7)
        if width and height then
          return { width = width, height = height }
        end
        return nil
      end

      if marker == 0xD9 or marker == 0xDA then
        return nil
      end

      local size = be16(data, i + 2)
      if not size or size < 2 then
        return nil
      end
      i = i + 2 + size
    end
  end
end

local function normalize_candidate(path)
  local candidate = vim.trim(path or "")
  if candidate == "" then
    return nil
  end

  candidate = candidate:gsub("^<", ""):gsub(">$", "")
  candidate = candidate:gsub('^"', ""):gsub('"$', "")
  candidate = candidate:gsub("^'", ""):gsub("'$", "")
  candidate = candidate:gsub("^file://", "")

  local query = candidate:find("?", 1, true)
  if query then
    candidate = candidate:sub(1, query - 1)
  end

  local fragment = candidate:find("#", 1, true)
  if fragment then
    candidate = candidate:sub(1, fragment - 1)
  end

  if candidate:match("^%a[%w+.-]*://") then
    return nil
  end

  return candidate
end

function M.resolve_path(bufnr, candidate)
  candidate = normalize_candidate(candidate)
  if not candidate then
    return nil
  end

  if candidate:sub(1, 2) == "~/" then
    candidate = vim.fn.expand(candidate)
  elseif not candidate:match("^/") then
    local base = vim.fs.dirname(vim.api.nvim_buf_get_name(bufnr))
    if not base or base == "" then
      base = uv.cwd()
    end
    candidate = vim.fs.normalize(base .. "/" .. candidate)
  end

  local stat = uv.fs_stat(candidate)
  if not stat or stat.type ~= "file" then
    return nil
  end

  return candidate
end

function M.has_supported_extension(path, config)
  local ext = path:match("%.([^.]+)$")
  if not ext then
    return false
  end
  return config.supported_extensions[ext:lower()] == true
end

function M.scan_line(bufnr, line, lnum, config)
  local matches = {}
  local seen = {}

  local function overlaps_existing(start_col, end_col)
    for _, match in ipairs(matches) do
      if start_col < match.end_col and end_col > match.start_col then
        return true
      end
    end
    return false
  end

  local function add(candidate, start_col, end_col, allow_overlap)
    local path = M.resolve_path(bufnr, candidate)
    if not path or not M.has_supported_extension(path, config) or seen[path .. ":" .. start_col .. ":" .. end_col] then
      return
    end
    if not allow_overlap and overlaps_existing(start_col, end_col) then
      return
    end
    seen[path .. ":" .. start_col .. ":" .. end_col] = true
    table.insert(matches, {
      path = path,
      lnum = lnum,
      start_col = start_col,
      end_col = end_col,
    })
  end

  for full, inner in line:gmatch("()(!%b[]%b())") do
    local candidate = inner:match("!%b[]%((.+)%)")
    if candidate then
      add(candidate, full - 1, full - 1 + #inner, true)
    end
  end

  for full, inner in line:gmatch("()(<img[^>]->)") do
    local candidate = inner:match('src%s*=%s*"([^"]+)"') or inner:match("src%s*=%s*'([^']+)'")
    if candidate then
      add(candidate, full - 1, full - 1 + #inner, true)
    end
  end

  for start_idx, candidate in line:gmatch("()([~./%w_%-]+%.[%a%d]+)") do
    add(candidate, start_idx - 1, start_idx - 1 + #candidate, false)
  end

  return matches
end

function M.dimensions(path)
  local data = read_file_prefix(path, 65536)
  if not data then
    return nil
  end

  return parse_png(data)
    or parse_gif(data)
    or parse_bmp(data)
    or parse_webp(data)
    or parse_jpeg(data)
    or { width = 1, height = 1 }
end

return M
