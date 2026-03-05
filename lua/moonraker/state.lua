-- Shared mutable state updated by the polling loop.
-- All other modules read from here; only api.lua writes.
local M = {
  connected = false,
  printer_state = nil,  -- "printing" | "paused" | "standby" | "error" | "complete" | "cancelled"
  filename = nil,
  progress = nil,       -- 0.0 – 1.0
  print_duration = nil, -- seconds of actual print time (from Moonraker)
  eta = nil,            -- estimated seconds remaining (calculated)
  extruder_temp = nil,
  extruder_target = nil,
  extruder_power = nil,  -- PWM duty cycle 0.0–1.0
  bed_temp = nil,
  bed_target = nil,
  bed_power = nil,       -- PWM duty cycle 0.0–1.0
  error_msg = nil,
  last_poll_at = nil,      -- os.time() seconds of last successful poll
  print_start_epoch = nil, -- os.time() of estimated print start (for real-time elapsed)

  -- Ring buffers for temperature sparkline graphs.
  -- Each entry is the °C temperature reading at that poll tick.
  temp_history = {
    extruder = {},
    bed = {},
    max_len = 50,       -- matches GRAPH_W in ui.lua
  },
}

return M
