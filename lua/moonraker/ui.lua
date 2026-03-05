local M = {}

local state = require("moonraker.state")
local uv = vim.uv or vim.loop

-- Layout constants
local WIN_W = 54   -- window content width
local BAR_W = 44   -- progress bar fill character count
local SEP   = " " .. string.rep("─", WIN_W - 2)
-- Inline graph: 1(space) + 6(label) + 2(gap) + SPARK_W + 1(gap) + 7(temp) = WIN_W
local SPARK_W = WIN_W - 17

local SPARK = { "▁", "▂", "▃", "▄", "▅", "▆", "▇", "█" }

local _win = nil
local _buf = nil
local _tick_timer = nil  -- 1-second redraw timer (active only while window is open)
local _ns = vim.api.nvim_create_namespace("moonraker_ui")

-- ── Helpers ───────────────────────────────────────────────────────────────────

local function fmt_time(seconds)
  if not seconds or seconds < 0 then return "--:--" end
  seconds = math.floor(seconds)
  local h = math.floor(seconds / 3600)
  local m = math.floor((seconds % 3600) / 60)
  local s = seconds % 60
  if h > 0 then
    return string.format("%dh %02dm %02ds", h, m, s)
  else
    return string.format("%dm %02ds", m, s)
  end
end

local function basename(path)
  local name = path:match("([^/]+)$") or path
  return name:gsub("%.gcode$", "")
end

local function truncate(str, max)
  if #str <= max then return str end
  return str:sub(1, max - 1) .. "…"
end

-- Returns a sparkline string of the given display width (default SPARK_W).
local function sparkline(history, width)
  width = width or SPARK_W
  if not history or #history == 0 then
    return string.rep(" ", width)
  end

  local min_v, max_v = math.huge, -math.huge
  for _, v in ipairs(history) do
    if v < min_v then min_v = v end
    if v > max_v then max_v = v end
  end

  -- Ensure a minimum visible range so the line isn't completely flat
  if max_v - min_v < 2 then
    local center = (min_v + max_v) / 2
    min_v = center - 1
    max_v = center + 1
  end
  local range = max_v - min_v

  -- Pad left with spaces when history is shorter than width
  local start = math.max(1, #history - width + 1)
  local pad   = width - (#history - start + 1)
  local chars = { string.rep(" ", pad) }

  for i = start, #history do
    local idx = math.floor((history[i] - min_v) / range * 7) + 1
    idx = math.max(1, math.min(8, idx))
    table.insert(chars, SPARK[idx])
  end

  return table.concat(chars)
end

local function progress_bar(progress)
  if not progress then
    return string.rep("·", BAR_W)
  end
  local filled = math.floor(progress * BAR_W)
  return string.rep("█", filled) .. string.rep("░", BAR_W - filled)
end

-- ── Line builder ──────────────────────────────────────────────────────────────
-- Returns two parallel arrays: lines (strings) and hls ({group,cs,ce} or false)

local function build()
  local lines = {}
  local hls   = {}  -- false | { group=string, cs=int, ce=int }

  local function add(text, hl)
    table.insert(lines, text or "")
    table.insert(hls, hl or false)
  end

  -- ── Disconnected ────────────────────────────────────────────────────────────
  if not state.connected then
    add(" OFFLINE", { group = "DiagnosticError", cs = 1, ce = 8 })
    add(SEP, { group = "Comment", cs = 0, ce = -1 })
    add("")
    add("  Could not reach Moonraker.")
    add("  " .. (state.error_msg or "No response from server."), { group = "Comment", cs = 0, ce = -1 })
    add("")
    add(SEP, { group = "Comment", cs = 0, ce = -1 })
    add("  r retry  ·  q close", { group = "Comment", cs = 0, ce = -1 })
    return lines, hls
  end

  -- ── State header ────────────────────────────────────────────────────────────
  local ps = state.printer_state or "unknown"
  local state_label = ps:upper()

  local state_hl
  if ps == "printing" then
    state_hl = { group = "DiagnosticOk",   cs = 1, ce = #state_label + 1 }
  elseif ps == "paused" then
    state_hl = { group = "DiagnosticWarn", cs = 1, ce = #state_label + 1 }
  elseif ps == "error" then
    state_hl = { group = "DiagnosticError", cs = 1, ce = #state_label + 1 }
  elseif ps == "complete" then
    state_hl = { group = "Special",        cs = 1, ce = #state_label + 1 }
  else
    state_hl = { group = "Comment",        cs = 1, ce = #state_label + 1 }
  end

  add(" " .. state_label, state_hl)

  -- ── Print job section (only when active) ────────────────────────────────────
  if ps == "printing" or ps == "paused" then
    local name = state.filename and truncate(basename(state.filename), WIN_W - 2) or "unknown"
    add(" " .. name)
    add("")

    local pct = state.progress and string.format("%3.0f%%", state.progress * 100) or "  ?%"
    add(string.format(" [%s] %s", progress_bar(state.progress), pct))

    local time_line = string.format(" Elapsed  %s", fmt_time(state.print_duration or 0))
    if state.eta and state.eta > 0 then
      time_line = time_line .. string.format("  ·  ETA  %s", fmt_time(state.eta))
    end
    add(time_line)
  elseif ps == "complete" then
    add("")
    add("  Print finished successfully.")
    if state.print_duration then
      add(string.format("  Total time  %s", fmt_time(state.print_duration)))
    end
  end

  -- ── Temperature table ────────────────────────────────────────────────────────
  -- Columns: " %-6s  " (9) | "%5.1f°C" (7) | "   " (3) | "%5.1f°C" (7) | "   " (3) | "%4.0f%%" (5)
  local function fmt_temp(temp)
    if not temp then return "    n/a" end   -- 7 display chars
    return string.format("%5.1f°C", temp)  -- 7 display chars (e.g. " 60.1°C", "215.3°C")
  end

  local function fmt_power(power)
    if not power then return "  n/a" end             -- 5 display chars
    return string.format("%4.0f%%", power * 100)     -- 5 display chars (e.g. "  45%", " 100%")
  end

  add("")
  add("         Current   Target    State", { group = "Comment", cs = 0, ce = -1 })
  add(string.format(" %-6s  %s   %s   %s", "Hotend", fmt_temp(state.extruder_temp), fmt_temp(state.extruder_target), fmt_power(state.extruder_power)))
  add(string.format(" %-6s  %s   %s   %s", "Bed",    fmt_temp(state.bed_temp),      fmt_temp(state.bed_target),      fmt_power(state.bed_power)))

  -- ── Sparkline graphs ─────────────────────────────────────────────────────────
  -- Row: " " + label(6) + "  " + spark(SPARK_W) + " " + temp(7) = WIN_W (54)
  local function graph_row(label, temp, history)
    return string.format(" %-6s  %s %s", label, sparkline(history), fmt_temp(temp))
  end

  add("")
  add(SEP, { group = "Comment", cs = 0, ce = -1 })
  add(graph_row("Hotend", state.extruder_temp, state.temp_history.extruder))
  add("")
  add(graph_row("Bed",    state.bed_temp,      state.temp_history.bed))

  -- ── Footer ───────────────────────────────────────────────────────────────────
  add("")
  add(SEP, { group = "Comment", cs = 0, ce = -1 })
  add("  r refresh  ·  q close", { group = "Comment", cs = 0, ce = -1 })

  return lines, hls
end

-- ── Redraw ────────────────────────────────────────────────────────────────────

local function redraw()
  if not _buf or not vim.api.nvim_buf_is_valid(_buf) then return end

  local lines, hls = build()

  vim.bo[_buf].modifiable = true
  vim.api.nvim_buf_set_lines(_buf, 0, -1, false, lines)
  vim.bo[_buf].modifiable = false

  -- Apply highlights
  vim.api.nvim_buf_clear_namespace(_buf, _ns, 0, -1)
  for i, hl in ipairs(hls) do
    if hl then
      vim.api.nvim_buf_add_highlight(_buf, _ns, hl.group, i - 1, hl.cs, hl.ce)
    end
  end

  -- Resize height to content (capped at screen height - 4 for borders/padding)
  if _win and vim.api.nvim_win_is_valid(_win) then
    local h = math.min(#lines, vim.o.lines - 4)
    vim.api.nvim_win_set_height(_win, h)
  end
end

-- ── Public API ────────────────────────────────────────────────────────────────

local function stop_timer()
  if _tick_timer then
    _tick_timer:stop()
    _tick_timer:close()
    _tick_timer = nil
  end
end

local function start_timer()
  stop_timer()
  _tick_timer = uv.new_timer()
  _tick_timer:start(1000, 1000, vim.schedule_wrap(redraw))
end

function M.open()
  if _win and vim.api.nvim_win_is_valid(_win) then
    vim.api.nvim_set_current_win(_win)
    redraw()
    return
  end

  _buf = vim.api.nvim_create_buf(false, true)
  vim.bo[_buf].bufhidden = "wipe"
  vim.bo[_buf].filetype  = "moonraker"

  local height = 20
  local row = math.floor((vim.o.lines - height) / 2)
  local col = math.floor((vim.o.columns - WIN_W) / 2)

  _win = vim.api.nvim_open_win(_buf, true, {
    relative  = "editor",
    row       = row,
    col       = col,
    width     = WIN_W,
    height    = height,
    style     = "minimal",
    border    = "rounded",
    title     = " Moonraker ",
    title_pos = "center",
  })

  vim.wo[_win].cursorline = false
  vim.wo[_win].wrap       = false

  vim.keymap.set("n", "q", M.close,  { buffer = _buf, silent = true })
  vim.keymap.set("n", "r", redraw,   { buffer = _buf, silent = true, desc = "Refresh" })

  -- Intercept WinClosed to clean up the timer
  vim.api.nvim_create_autocmd("WinClosed", {
    pattern  = tostring(_win),
    once     = true,
    callback = function()
      stop_timer()
      _win = nil
      _buf = nil
    end,
  })

  start_timer()
  redraw()
end

function M.close()
  if _win and vim.api.nvim_win_is_valid(_win) then
    vim.api.nvim_win_close(_win, true)
  end
  -- WinClosed autocmd handles cleanup
end

function M.toggle()
  if _win and vim.api.nvim_win_is_valid(_win) then
    M.close()
  else
    M.open()
  end
end

-- Called by api.lua after each poll (triggers an immediate redraw if open)
function M.refresh_if_open()
  if _win and vim.api.nvim_win_is_valid(_win) then
    redraw()
  end
end

return M
