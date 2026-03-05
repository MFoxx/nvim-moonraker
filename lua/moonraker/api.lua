local M = {}

local state = require("moonraker.state")

local uv = vim.uv or vim.loop

local _config = nil
local _timer = nil
local _on_update = nil

local QUERY = table.concat({
  "print_stats",
  "display_status",
  "extruder",
  "heater_bed",
}, "&")

local function base_url()
  return string.format("http://%s:%d", _config.host, _config.port)
end

local function calc_eta(print_duration, progress)
  if not print_duration or not progress or progress <= 0 then
    return nil
  end
  -- total_estimated = print_duration / progress; remaining = total - elapsed
  return (print_duration / progress) - print_duration
end

local function update_state(parsed)
  local s = parsed.result and parsed.result.status
  if not s then
    state.connected         = false
    state.error_msg         = (parsed.error and parsed.error.message) or "Klippy not ready"
    state.printer_state     = nil
    state.filename          = nil
    state.progress          = nil
    state.print_duration    = nil
    state.print_start_epoch = nil
    state.eta               = nil
    if _on_update then _on_update() end
    return
  end

  -- webhooks.state reflects actual Klippy connection: "ready" | "error" | "shutdown" | "startup"
  -- When the printer MCU is off, Klippy goes to "error"/"shutdown" even if Moonraker is still up.
  if s.webhooks and s.webhooks.state ~= "ready" then
    state.connected      = false
    state.error_msg      = "Klippy " .. (s.webhooks.state or "not ready")
    state.printer_state     = nil
    state.filename          = nil
    state.progress          = nil
    state.print_duration    = nil
    state.print_start_epoch = nil
    state.eta               = nil
    state.extruder_temp   = nil
    state.extruder_target = nil
    state.extruder_power  = nil
    state.bed_temp        = nil
    state.bed_target      = nil
    state.bed_power       = nil
    if _on_update then _on_update() end
    return
  end

  state.connected = true
  state.error_msg = nil

  if s.print_stats then
    local ps = s.print_stats
    state.printer_state = ps.state

    -- Moonraker retains the last job's stats when idle; only expose them
    -- when a job is actually running or paused.
    if ps.state == "printing" or ps.state == "paused" then
      state.filename          = ps.filename ~= "" and ps.filename or nil
      state.print_duration    = ps.print_duration
      -- Estimate the wall-clock time the print started; recalculated each poll
      -- so it stays accurate as Moonraker's print_duration updates.
      state.print_start_epoch = os.time() - math.floor(ps.print_duration)
    else
      state.filename          = nil
      state.print_duration    = nil
      state.print_start_epoch = nil
      state.progress          = nil
      state.eta               = nil
    end
  end

  if s.display_status and (state.printer_state == "printing" or state.printer_state == "paused") then
    state.progress = s.display_status.progress
  end

  if s.extruder then
    state.extruder_temp   = s.extruder.temperature
    state.extruder_target = s.extruder.target
    state.extruder_power  = s.extruder.power
  end

  if s.heater_bed then
    state.bed_temp   = s.heater_bed.temperature
    state.bed_target = s.heater_bed.target
    state.bed_power  = s.heater_bed.power
  end

  if state.printer_state == "printing" or state.printer_state == "paused" then
    state.eta = calc_eta(state.print_duration, state.progress)
  end
  state.last_poll_at = os.time()

  -- Append to temperature ring buffers
  local function push_history(buf, value)
    if not value then return end
    table.insert(buf, value)
    local max_len = state.temp_history.max_len
    while #buf > max_len do
      table.remove(buf, 1)
    end
  end
  push_history(state.temp_history.extruder, state.extruder_temp)
  push_history(state.temp_history.bed, state.bed_temp)

  if _on_update then
    _on_update()
  end
end

local function fetch()
  local url = base_url() .. "/printer/objects/query?" .. QUERY
  local chunks = {}

  vim.fn.jobstart({ "curl", "-s", "-m", tostring(_config.timeout), url }, {
    stdout_buffered = true,
    on_stdout = function(_, data)
      for _, line in ipairs(data or {}) do
        if line ~= "" then
          table.insert(chunks, line)
        end
      end
    end,
    on_exit = function(_, code)
      if code ~= 0 then
        state.connected = false
        state.error_msg = "curl exited with code " .. code
        if _on_update then _on_update() end
        return
      end

      local body = table.concat(chunks, "")
      if body == "" then
        state.connected = false
        state.error_msg = "empty response"
        if _on_update then _on_update() end
        return
      end

      local ok, parsed = pcall(vim.json.decode, body)
      if not ok or not parsed then
        state.connected = false
        state.error_msg = "invalid JSON"
        if _on_update then _on_update() end
        return
      end

      update_state(parsed)
    end,
  })
end

function M.start(config, on_update)
  _config = config
  _on_update = on_update

  if _timer then
    _timer:stop()
    _timer:close()
  end

  fetch() -- immediate first fetch

  _timer = uv.new_timer()
  _timer:start(
    _config.poll_interval * 1000,
    _config.poll_interval * 1000,
    vim.schedule_wrap(fetch)
  )
end

function M.stop()
  if _timer then
    _timer:stop()
    _timer:close()
    _timer = nil
  end
  state.connected = false
  state.error_msg = nil
end

return M
