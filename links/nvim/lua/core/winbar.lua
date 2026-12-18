local fn = vim.fn

local function label(width)
  local name = vim.api.nvim_buf_get_name(0)
  if name == "" then
    return "[No Name]"
  end

  local path = vim.fs.relpath(fn.getcwd(0), name) or fn.fnamemodify(name, ":~")
  if fn.strwidth(path) <= width then
    return path
  end

  local low, high = 1, width
  while low < high do
    local length = math.ceil((low + high) / 2)
    if fn.strwidth(fn.pathshorten(path, length)) <= width then
      low = length
    else
      high = length - 1
    end
  end
  return fn.pathshorten(path, low)
end

return function()
  local flags = (vim.bo.modified and " Δ" or "") .. ((vim.bo.readonly or not vim.bo.modifiable) and " " or "")
  local width = fn.winwidth(0)
  local active = vim.wo.winhighlight:find("WinBarPath:WinBarPathActive", 1, true)
  local decoration = active and "  ✓  " or "  "
  local available = width - fn.strwidth(flags)
  local budget = available - fn.strwidth(decoration)
  local path = label(budget)
  if fn.strwidth(path) > budget then
    return "%#WinBarPath#" .. label(available):gsub("%%", "%%%%") .. flags
  end
  local text = path:gsub("%%", "%%%%") .. flags
  if active then
    return "%#WinBarPathStart#%#WinBarPath# " .. text .. " ✓  %#WinBarPathEnd#"
  end
  return "%#WinBarPath# " .. text .. " "
end
