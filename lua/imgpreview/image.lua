local uv = vim.uv or vim.loop

local M = {}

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

return M
