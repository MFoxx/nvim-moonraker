if vim.g.loaded_moonraker then return end
vim.g.loaded_moonraker = true

vim.api.nvim_create_user_command("MoonrakerStatus", function()
  require("moonraker").status()
end, { desc = "Open Moonraker printer status window" })

vim.api.nvim_create_user_command("MoonrakerToggle", function()
  require("moonraker").toggle()
end, { desc = "Toggle Moonraker printer status window" })

vim.api.nvim_create_user_command("MoonrakerConnect", function()
  require("moonraker").connect()
end, { desc = "Start/restart Moonraker polling" })

vim.api.nvim_create_user_command("MoonrakerDisconnect", function()
  require("moonraker").disconnect()
end, { desc = "Stop Moonraker polling" })
