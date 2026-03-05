# nvim-moonraker

Monitor your [Klipper](https://www.klipper3d.org/) 3D printer from Neovim via the [Moonraker](https://moonraker.readthedocs.io/) HTTP API.

![Preview](images/preview.png)

## Features

- **Floating status window** — hotend & bed temperatures with live sparkline graphs, print progress bar, elapsed time, and ETA
- **Statusline component** — compact printer status in lualine (or any statusline) showing progress percentage, filename, and ETA
- **Automatic polling** — configurable HTTP polling via `curl`, no external dependencies beyond a running Moonraker instance

## Requirements

- Neovim ≥ 0.9
- `curl` available in `$PATH`
- A running [Moonraker](https://moonraker.readthedocs.io/) instance

## Installation

### lazy.nvim

```lua
{
  "mfoxx/nvim-moonraker",
  event = "VeryLazy",
  keys = {
    { "<leader>3p", "<cmd>MoonrakerToggle<cr>", desc = "3D printer status" },
  },
  opts = {
    host = "192.168.1.100",  -- your Moonraker IP or hostname
    port = 7125, -- Moonraker port
  },
}
```

### packer.nvim

```lua
use {
  "mfoxx/nvim-moonraker",
  config = function()
    require("moonraker").setup({
      host = "192.168.1.100", -- your Moonraker IP or hostname
      port = 7125, -- Moonraker port
    })
  end,
}
```

## Configuration

All options and their defaults:

```lua
require("moonraker").setup({
  host          = "localhost", -- Moonraker hostname or IP
  port          = 7125,        -- Moonraker port
  poll_interval = 5,           -- seconds between HTTP polls
  timeout       = 5,           -- curl timeout in seconds
  statusline = {
    prefix        = "MK",      -- prefix shown in the statusline
    show_filename = true,      -- show the filename being printed
    show_eta      = true,      -- show estimated time remaining
  },
})
```

## Statusline Integration

### lualine

Add the moonraker component to your lualine config:

```lua
require("lualine").setup({
  sections = {
    lualine_x = {
      {
        function()
          local m = package.loaded["moonraker"]
          return m and m.statusline() or ""
        end,
      },
      -- ... other components
    },
  },
})
```

When printing, this displays: `MK: 42%% | my_model | ETA 1:23`

### Native statusline

```lua
vim.o.statusline = "%{%v:lua.require('moonraker').statusline()%}"
```

## Commands

| Command                | Description                       |
| ---------------------- | --------------------------------- |
| `:MoonrakerToggle`     | Toggle the floating status window |
| `:MoonrakerStatus`     | Open the floating status window   |
| `:MoonrakerConnect`    | Start or restart polling          |
| `:MoonrakerDisconnect` | Stop polling                      |

## API

```lua
local moonraker = require("moonraker")

moonraker.setup(opts)       -- configure and start polling
moonraker.toggle()          -- toggle the status window
moonraker.status()          -- open the status window
moonraker.statusline()      -- returns a statusline string
moonraker.connect()         -- restart polling
moonraker.disconnect()      -- stop polling
```

## Contributing

Contributions are welcome. Please follow these guidelines:

### Reporting Issues

Open an issue with:

- Neovim version (`nvim --version`)
- Moonraker version and whether Klippy is running
- Steps to reproduce
- Any error messages from `:messages`

### Pull Requests

1. Fork the repository and create a branch from `main`
2. Keep changes focused — one fix or feature per PR
3. Follow the existing code style (no external dependencies, pure Lua)
4. Test against a real Moonraker instance if possible; otherwise document the tested state
5. Update this README if your change affects configuration, commands, or the public API

### Code Style

- Lua only — no external libraries beyond Neovim's built-ins
- State lives in `lua/moonraker/state.lua`; keep it as the single source of truth
- Side effects (curl, timers) belong in `lua/moonraker/api.lua`
- UI (floating window) in `lua/moonraker/ui.lua`, statusline formatting in `lua/moonraker/statusline.lua`

## License

MIT
