local M = {}

local config_mod = require("moonraker.config")
local api = require("moonraker.api")
local ui = require("moonraker.ui")
local statusline = require("moonraker.statusline")

local _config = nil

--- Configure and start the plugin.
---
--- @param user_config table|nil
--- @field host string         Moonraker hostname or IP (default: "localhost")
--- @field port integer        Moonraker port (default: 7125)
--- @field poll_interval integer Seconds between polls (default: 5)
--- @field timeout integer     curl timeout in seconds (default: 5)
--- @field statusline table    Statusline options
--- @field statusline.prefix string    Prefix string (default: "MK")
--- @field statusline.show_filename boolean (default: true)
--- @field statusline.show_eta boolean (default: true)
local function on_update()
  ui.refresh_if_open()
  vim.schedule(function()
    local lualine = package.loaded["lualine"]
    if lualine then
      pcall(lualine.refresh)
    end
  end)
end

function M.setup(user_config)
  _config = config_mod.merge(user_config)
  api.start(_config, on_update)
end

--- Open the status floating window.
function M.status()
  ui.open()
end

--- Toggle the status floating window.
function M.toggle()
  ui.toggle()
end

--- Returns a statusline-compatible string.
--- Example (native statusline):
---   vim.o.statusline = "%{%v:lua.require('moonraker').statusline()%}"
function M.statusline()
  return statusline.get(_config)
end

--- Returns a lualine component table.
--- Example:
---   require("lualine").setup {
---     sections = { lualine_x = { require("moonraker").lualine_component() } }
---   }
function M.lualine_component()
  return statusline.lualine(_config)
end

--- Restart polling (e.g. after changing config).
function M.connect()
  if _config then
    api.start(_config, on_update)
  end
end

--- Stop polling.
function M.disconnect()
  api.stop()
end

return M
