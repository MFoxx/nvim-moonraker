local M = {}

local state = require("moonraker.state")

local function fmt_duration(seconds)
  if not seconds or seconds < 0 then return nil end
  local h = math.floor(seconds / 3600)
  local m = math.floor((seconds % 3600) / 60)
  local s = math.floor(seconds % 60)
  if h > 0 then
    return string.format("%d:%02d:%02d", h, m, s)
  else
    return string.format("%d:%02d", m, s)
  end
end

local function basename(path)
  local name = path:match("([^/]+)$") or path
  return (name:gsub("%.gcode$", ""))
end

-- Returns the statusline string. cfg is the plugin config table.
function M.get(cfg)
  if not state.connected then
    return ""
  end

  local opts = (cfg and cfg.statusline) or {}
  local prefix = opts.prefix or "MK"
  local ps = state.printer_state

  if ps == "printing" or ps == "paused" then
    local parts = {}

    local label = ps == "paused" and "PAUSED" or (
      state.progress and string.format("%.0f%%%%", state.progress * 100) or "?%%"
    )
    table.insert(parts, prefix .. ": " .. label)

    if opts.show_filename ~= false and state.filename then
      table.insert(parts, basename(state.filename))
    end

    if opts.show_eta ~= false and state.eta and state.eta > 0 then
      table.insert(parts, "ETA " .. fmt_duration(state.eta))
    end

    return table.concat(parts, " | ")

  elseif ps == "complete" then
    return prefix .. ": Done"

  elseif ps == "error" then
    return prefix .. ": Error"

  elseif ps == "standby" or ps == "cancelled" then
    return prefix .. ": Idle"

  else
    return prefix .. ": " .. (ps or "?")
  end
end

-- Factory for a lualine component section.
-- Usage: require("lualine").setup { sections = { lualine_x = { require("moonraker").lualine_component() } } }
function M.lualine(cfg)
  return {
    function()
      return M.get(cfg)
    end,
    cond = function()
      return state.connected
    end,
  }
end

return M
