-- Keep only your personal input overrides here. Uncommented settings below
-- replace Omarchy's defaults.

-- Keyboard layout and options.
-- See https://wiki.hypr.land/Configuring/Basics/Variables/#input
-- hl.config({
--   input = {
--     -- Use multiple keyboard layouts and switch between them with Left Alt + Right Alt.
--     kb_layout = "us,dk,eu",
--     kb_options = "compose:caps,shift:both_capslock_cancel,grp:alts_toggle",
--
--     -- Use a specific keyboard variant if needed (e.g. intl for international keyboards).
--     kb_variant = "intl",
--
--     -- Change speed of keyboard repeat.
--     repeat_rate = 40,
--     repeat_delay = 250,
--
--     -- Start with numlock on by default.
--     numlock_by_default = true,
--
--     -- Increase sensitivity for mouse/trackpad (default: 0).
--     sensitivity = 0.35,
--
--     -- Turn off mouse acceleration (default: adaptive).
--     accel_profile = "flat",
--
--     touchpad = {
--       -- Use natural (inverse) scrolling.
--       natural_scroll = true,
--
--       -- Use two-finger clicks for right-click instead of lower-right corner.
--       clickfinger_behavior = true,
--
--       -- Control the speed of your scrolling.
--       scroll_factor = 0.4,
--
--       -- Enable the touchpad while typing.
--       disable_while_typing = false,
--
--       -- Left-click-and-drag with three fingers.
--       drag_3fg = 1,
--     },
--   },
-- })

-- App-specific touchpad scroll speeds.
-- o.window("(Alacritty|kitty)", { scroll_touchpad = 1.5 })
-- o.window("foot", { scroll_touchpad = 2.0 })
-- o.window("com.mitchellh.ghostty", { scroll_touchpad = 0.2 })

-- Enable touchpad gestures for changing workspaces.
-- See https://wiki.hypr.land/Configuring/Advanced-and-Cool/Gestures/
-- hl.gesture({ fingers = 3, direction = "horizontal", action = "workspace" })

-- Enable touchpad gestures for moving focus (helpful on scrolling layout).
-- hl.gesture({ fingers = 3, direction = "left", action = function() hl.dispatch(hl.dsp.focus({ direction = "l" })) end })
-- hl.gesture({ fingers = 3, direction = "right", action = function() hl.dispatch(hl.dsp.focus({ direction = "r" })) end })
--
hl.config({
  input = {
    kb_variant = "nodeadkeys",
    touchpad = {
      disable_while_typing = false,
    },
  },
  gestures = {
    workspace_swipe_invert = false,
    workspace_swipe_distance = 350,
    workspace_swipe_forever = true,
    workspace_swipe_min_speed_to_force = 5,
    workspace_swipe_cancel_ratio = 0.1
  }
})

-- Logical monitor width (Hyprland monitor.width is in physical pixels; divide by scale)
local function get_logical_monitor_width()
  local mon = hl.get_active_monitor()
  if not mon then return 1920 end
  local w = mon.width or 1920
  local h = mon.height or 1200
  if mon.transform and (mon.transform % 2 == 1) then
    w = h
  end
  local scale = (mon.scale and mon.scale > 0) and mon.scale or 1.0
  return math.floor(w / scale)
end

-- Navigate focus between windows on the active workspace with extra right shift support
local ws_extra_shift = {}
local paths = require("default.hypr.paths")
local EXTRA_SHIFT_STATE_PATH = paths.state_home .. "/omarchy/ws-extra-shift.json"
local last_extra_shift_json = nil
local bar_resync_pending = false

local function write_extra_shift_state()
  local keys = {}
  for ws_id, info in pairs(ws_extra_shift) do
    if info and info.state then
      table.insert(keys, ws_id)
    end
  end
  table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)

  local parts = {}
  for _, ws_id in ipairs(keys) do
    table.insert(parts, string.format('"%s":"%s"', tostring(ws_id), tostring(ws_extra_shift[ws_id].state)))
  end
  local json = "{" .. table.concat(parts, ",") .. "}\n"
  if json == last_extra_shift_json then
    return false
  end
  last_extra_shift_json = json
  local f = io.open(EXTRA_SHIFT_STATE_PATH, "w")
  if f then
    f:write(json)
    f:close()
  end
  return true
end

-- Ask the adaptive topbar (ludde.bar) and matrix indicator to resync.
-- Hyprland's native socket2 events already notify ludde.bar on normal focus and
-- workspace switches, so only spawn the IPC helper when extra-shift state
-- changed or a layout shift had no native window/workspace event (coalesced).
local function resync_bar(force_ipc)
  local changed = write_extra_shift_state()
  if not (changed or force_ipc) then return end
  if bar_resync_pending then return end
  bar_resync_pending = true
  hl.timer(function()
    bar_resync_pending = false
    hl.exec_cmd("omarchy-shell -q omarchy.bar resync")
  end, { timeout = 25, type = "oneshot" })
end

local navigate_focus
local function navigate_focus_dispatch(dir)
  if navigate_focus then
    navigate_focus(dir)
  else
    hl.dispatch(hl.dsp.focus({ direction = dir }))
  end
end

_G.navigate_focus = navigate_focus_dispatch

-- Jump to a workspace's blank empty slot to the right of its rightmost window
_G.focus_workspace_right_blank = function(ws_id)
  local target_ws = tonumber(ws_id)
  if not target_ws then return end

  hl.dispatch(hl.dsp.focus({ workspace = tostring(target_ws) }))

  local all_windows = hl.get_windows() or {}
  local ws_windows = {}
  for _, w in ipairs(all_windows) do
    if w and w.workspace and w.workspace.id == target_ws and not w.floating and not w.pinned then
      table.insert(ws_windows, w)
    end
  end

  if #ws_windows == 0 then
    ws_extra_shift[target_ws] = nil
    resync_bar(false)
    return
  end

  table.sort(ws_windows, function(a, b)
    local ax = (a.at and a.at.x) or 0
    local bx = (b.at and b.at.x) or 0
    if ax ~= bx then return ax < bx end
    return (a.at and a.at.y or 0) < (b.at and b.at.y or 0)
  end)

  local rightmost = ws_windows[#ws_windows]
  if rightmost and rightmost.address then
    hl.dispatch(hl.dsp.focus({ window = "address:" .. rightmost.address }))
    local mon_width = get_logical_monitor_width()
    local is_fs = (rightmost.fullscreen and rightmost.fullscreen ~= 0) or
                  (rightmost.size and rightmost.size.x and mon_width > 0 and rightmost.size.x >= mon_width * 0.85)
    if is_fs then
      hl.dispatch(hl.dsp.layout("colresize 1.00"))
      hl.dispatch(hl.dsp.layout("move +col"))
      ws_extra_shift[target_ws] = {
        state = "full",
        was_half = false,
        address = rightmost.address,
      }
    else
      hl.dispatch(hl.dsp.layout("move +col"))
      ws_extra_shift[target_ws] = {
        state = "full",
        was_half = true,
        shift = math.floor(mon_width * 0.5),
        address = rightmost.address,
      }
    end
  end
  resync_bar(true)
end

-- Sync ws_extra_shift after overview closes so the 3x3 matrix, swipe-left, and
-- auto-sizing know when the scrolling tape landed on the blank right space.
_G.sync_extra_shift_from_layout = function()
  local ws = hl.get_active_workspace()
  local ws_id = ws and ws.id
  if not ws_id then return end

  local all_windows = hl.get_windows() or {}
  local ws_windows = {}
  for _, w in ipairs(all_windows) do
    if w and w.workspace and w.workspace.id == ws_id and not w.floating and not w.pinned then
      table.insert(ws_windows, w)
    end
  end

  if #ws_windows == 0 then
    ws_extra_shift[ws_id] = nil
    resync_bar()
    return
  end

  table.sort(ws_windows, function(a, b)
    local ax = (a.at and a.at.x) or 0
    local bx = (b.at and b.at.x) or 0
    if ax ~= bx then return ax < bx end
    return (a.at and a.at.y or 0) < (b.at and b.at.y or 0)
  end)

  local rightmost = ws_windows[#ws_windows]
  local mon_width = get_logical_monitor_width()
  local right_edge = ((rightmost.at and rightmost.at.x) or 0) + ((rightmost.size and rightmost.size.x) or 0)

  if right_edge <= 10 then
    ws_extra_shift[ws_id] = {
      state = "full",
      was_half = false,
      address = rightmost.address,
    }
  elseif right_edge <= mon_width * 0.60 then
    ws_extra_shift[ws_id] = {
      state = "half",
      was_half = true,
      shift = math.floor(mon_width * 0.5),
      address = rightmost.address,
    }
  else
    ws_extra_shift[ws_id] = nil
  end
  resync_bar(true)
end

-- Toggle window between normal column width and fullscreen width (1.0),
local previous_window_states = {}

local function toggle_fullscreen_inflate()
  local win = hl.get_active_window()
  if not win then return end

  -- If in extra-shifted state, un-shift first
  local cur_ws_id = win.workspace and win.workspace.id
  if cur_ws_id and ws_extra_shift[cur_ws_id] then
    local shift_info = ws_extra_shift[cur_ws_id]
    if shift_info and shift_info.state == "full" then
      if shift_info.was_half then
        hl.dispatch(hl.dsp.layout("move -col"))
        local shift = shift_info.shift or 960
        hl.dispatch(hl.dsp.layout(string.format("move +%d", math.floor(shift * 0.5))))
      else
        hl.dispatch(hl.dsp.layout("move -col"))
      end
    elseif shift_info and shift_info.state == "half" then
      local shift = (shift_info and shift_info.shift) or 960
      hl.dispatch(hl.dsp.layout(string.format("move +%d", shift)))
    end
    ws_extra_shift[cur_ws_id] = nil
  end

  -- If floating or in native fullscreen, use normal fullscreen toggle
  if win.floating or (win.fullscreen and win.fullscreen ~= 0) then
    hl.dispatch(hl.dsp.window.fullscreen({ mode = "fullscreen" }))
    return
  end

  local mon_width = get_logical_monitor_width()

  -- If already taking up roughly the full screen width (>= 85%)
  if win.size and win.size.x and win.size.x >= mon_width * 0.85 then
    local state = previous_window_states[win.address] or { width = 0.5, at_x = 0 }
    previous_window_states[win.address] = nil

    local target_width = state.width or 0.5
    -- Guarantee half width if it was around half or previously compressed to a third
    if target_width >= 0.30 and target_width <= 0.55 then
      target_width = 0.5
    end

    hl.dispatch(hl.dsp.layout("colresize " .. string.format("%.2f", target_width)))

    local cur_win = hl.get_active_window()
    local cur_x = (cur_win and cur_win.at and cur_win.at.x) or 0
    local shift = (state.at_x or 0) - cur_x
    if shift ~= 0 then
      hl.dispatch(hl.dsp.layout(string.format("move %+d", shift)))
    end
  else
    local current_ratio = (win.size and win.size.x and mon_width > 0) and (win.size.x / mon_width) or 0.5
    if math.abs(current_ratio - 0.5) < 0.08 then
      current_ratio = 0.5
    end
    local current_at_x = (win.at and win.at.x) or 0
    previous_window_states[win.address] = {
      width = current_ratio,
      at_x = current_at_x,
    }
    hl.dispatch(hl.dsp.layout("colresize 1.0"))
    hl.dispatch(hl.dsp.layout("fit active"))
  end
  resync_bar(true)
end

_G.toggle_fullscreen_inflate = toggle_fullscreen_inflate

-- Three-finger vertical swipe switches workspaces up and down
hl.gesture({ fingers = 3, direction = "vertical", scale = 1.1, action = "workspace" })

-- Three-finger horizontal swipe moves focus between windows with instant response:
-- matches the vertical workspace swipe direction and responsiveness, and supports
-- swiping right into an extra blank space past the rightmost window.
local stroke_dist_x = 0
local stroke_steps_taken = 0
local stroke_target_steps = 0
local stroke_peak_speed = 0
local stroke_direction = 0 -- 1 for right, -1 for left
local stroke_reverse_accum = 0
local stroke_anchor_left = 0
local stroke_anchor_right = 0
local last_step_time = 0
local momentum_session = 0

-- Responsive horizontal swipe parameters (Hyprland already consumes ~10px before calling start)
local SWIPE_DISTANCE = 318 -- 350 / 1.1
local MIN_SPEED_TO_FORCE = 4
local COMMIT_THRESHOLD = 18
local NOISE_DEADZONE = 6
local TURNAROUND_THRESHOLD = 10
local MIN_STEP_INTERVAL_MS = 55
local MOMENTUM_INTERVAL_MS = 60

local function get_window_is_fullscreen(win, mon_width)
  if not win then return false end
  if win.fullscreen and win.fullscreen ~= 0 then return true end
  if win.size and win.size.x and mon_width and mon_width > 0 then
    if win.size.x >= mon_width * 0.85 then
      return true
    end
  end
  return false
end

local function get_extra_shift_amount(win, mon_width)
  if get_window_is_fullscreen(win, mon_width) then
    return mon_width -- fullscreen: go an entire window to the right
  else
    return math.floor(mon_width * 0.5) -- two halves: go a half extra to the right
  end
end

local function get_layout_info()
  local cur = hl.get_active_window()
  local cur_ws_id = cur and cur.workspace and cur.workspace.id
  if not cur_ws_id then
    local ws = hl.get_active_workspace()
    cur_ws_id = ws and ws.id
  end

  local all_windows = hl.get_windows() or {}
  local ws_windows = {}
  for _, w in ipairs(all_windows) do
    if w and w.workspace and w.workspace.id == cur_ws_id and not w.floating and not w.pinned then
      table.insert(ws_windows, w)
    end
  end

  table.sort(ws_windows, function(a, b)
    local ax = (a.at and a.at.x) or 0
    local bx = (b.at and b.at.x) or 0
    if ax ~= bx then
      return ax < bx
    end
    local ay = (a.at and a.at.y) or 0
    local by = (b.at and b.at.y) or 0
    return ay < by
  end)

  local mon_width = get_logical_monitor_width()

  local rightmost = (#ws_windows > 0) and ws_windows[#ws_windows] or nil
  local is_fs = rightmost and get_window_is_fullscreen(rightmost, mon_width)

  -- Check if workspace is currently extra-shifted to the right:
  local shift_state = "none"
  local shift_info = cur_ws_id and ws_extra_shift[cur_ws_id]
  if shift_info and #ws_windows > 0 and rightmost and rightmost.address == shift_info.address then
    shift_state = shift_info.state or "half"
  else
    if cur_ws_id then ws_extra_shift[cur_ws_id] = nil end
    shift_info = nil
  end

  local is_shifted = (shift_state ~= "none")
  local cur_idx = is_shifted and #ws_windows or 1
  if cur then
    for i, w in ipairs(ws_windows) do
      if w.address == cur.address then
        cur_idx = i
        break
      end
    end
  end

  local steps_right = 0
  local steps_left = 0

  if shift_state == "full" then
    steps_right = 0
    if shift_info and shift_info.was_half then
      steps_left = (#ws_windows - 1) + 2
    else
      steps_left = (#ws_windows - 1) + 1
    end
  elseif shift_state == "half" then
    steps_right = 1
    steps_left = (#ws_windows - 1) + 1
  else
    local extra_available = (#ws_windows > 0) and (is_fs and 1 or 2) or 0
    steps_right = math.max(0, #ws_windows - cur_idx) + extra_available
    steps_left = cur_idx - 1
  end

  return {
    cur_idx = cur_idx,
    total_windows = #ws_windows,
    steps_left = steps_left,
    steps_right = steps_right,
    ws_id = cur_ws_id,
    ws_windows = ws_windows,
    cur_win = cur,
    mon_width = mon_width,
    is_shifted = is_shifted,
    shift_state = shift_state,
    shift_info = shift_info,
  }
end

navigate_focus = function(dir)
  local info = get_layout_info()
  local cur_ws_id = info.ws_id
  local ws_windows = info.ws_windows or {}
  local mon_width = info.mon_width or 1920
  local shift_info = cur_ws_id and ws_extra_shift[cur_ws_id]
  local rightmost_win = ws_windows[#ws_windows] or info.cur_win
  local is_fs = get_window_is_fullscreen(rightmost_win, mon_width)

  if dir == "r" then
    if shift_info and shift_info.state == "full" then
      -- Boundary reached
      return
    elseif shift_info and shift_info.state == "half" then
      -- Transition from half-shifted to full-shifted:
      -- User was at "half app half screen", swiped right again -> go an entire window to the right!
      hl.dispatch(hl.dsp.layout("move +col"))
      if cur_ws_id and rightmost_win then
        ws_extra_shift[cur_ws_id] = {
          state = "full",
          was_half = true,
          shift = shift_info.shift or math.floor(mon_width * 0.5),
          address = rightmost_win.address,
        }
      end
    elseif #ws_windows > 0 and info.cur_idx >= #ws_windows then
      -- At rightmost window, take extra step right
      if is_fs then
        -- Explicitly lock rightmost window's column width to 1.0 before moving right into empty space.
        -- This guarantees Hyprland will not collapse it to default 0.5 when a new app is spawned.
        hl.dispatch(hl.dsp.layout("colresize 1.00"))
        hl.dispatch(hl.dsp.layout("move +col"))
        if cur_ws_id and rightmost_win then
          ws_extra_shift[cur_ws_id] = {
            state = "full",
            was_half = false,
            address = rightmost_win.address,
          }
        end
      else
        local shift = math.floor(mon_width * 0.5)
        hl.dispatch(hl.dsp.layout(string.format("move -%d", shift)))
        if cur_ws_id and rightmost_win then
          ws_extra_shift[cur_ws_id] = {
            state = "half",
            was_half = true,
            shift = shift,
            address = rightmost_win.address,
          }
        end
      end
    else
      -- Normal move focus right
      hl.dispatch(hl.dsp.focus({ direction = "r" }))
      local next_win = ws_windows[info.cur_idx + 1]
      if next_win and get_window_is_fullscreen(next_win, mon_width) then
        hl.dispatch(hl.dsp.layout("fit active"))
      end
    end

  elseif dir == "l" then
    if shift_info and shift_info.state == "full" then
      if shift_info.was_half then
        -- Return from full to half!
        hl.dispatch(hl.dsp.layout("move -col"))
        local win_w = (rightmost_win and rightmost_win.size and rightmost_win.size.x) or math.floor(mon_width * 0.5)
        local center_offset = math.floor((mon_width - win_w) * 0.5)
        if center_offset > 0 then
          hl.dispatch(hl.dsp.layout(string.format("move -%d", center_offset)))
        end
        local shift = shift_info.shift or math.floor(mon_width * 0.5)
        ws_extra_shift[cur_ws_id] = {
          state = "half",
          was_half = true,
          shift = shift,
          address = rightmost_win.address,
        }
        if rightmost_win and rightmost_win.address then
          hl.dispatch(hl.dsp.focus({ window = "address:" .. rightmost_win.address }))
        end
      else
        -- Was fullscreen: return from full to normal
        hl.dispatch(hl.dsp.layout("move -col"))
        ws_extra_shift[cur_ws_id] = nil
        if rightmost_win and rightmost_win.address then
          hl.dispatch(hl.dsp.focus({ window = "address:" .. rightmost_win.address }))
        end
      end
    elseif shift_info and shift_info.state == "half" then
      -- Return from half to normal
      local shift = shift_info.shift or math.floor(mon_width * 0.5)
      hl.dispatch(hl.dsp.layout(string.format("move +%d", shift)))
      ws_extra_shift[cur_ws_id] = nil
      if rightmost_win and rightmost_win.address then
        hl.dispatch(hl.dsp.focus({ window = "address:" .. rightmost_win.address }))
      end
    elseif info.cur_idx > 1 then
      -- Move focus left
      hl.dispatch(hl.dsp.focus({ direction = "l" }))
      local prev_win = ws_windows[info.cur_idx - 1]
      if prev_win and get_window_is_fullscreen(prev_win, mon_width) then
        hl.dispatch(hl.dsp.layout("fit active"))
      end
    else
      -- At leftmost window: do not wrap around
      resync_bar(false)
      return
    end
  end
  resync_bar(false)
end

local function handle_stroke_update(e)
  if not (e and e.delta and e.delta.x) then return end
  local dx = e.delta.x
  local now = (e and e.time_ms) or (os.clock() * 1000)
  local speed = math.abs(dx)

  -- Turnaround detection: accumulate deliberate opposite movement before reversing
  -- so finger-lift jitter never causes bounce-backs, while real reversals fire instantly.
  if (stroke_direction > 0 and dx < 0) or (stroke_direction < 0 and dx > 0) then
    stroke_reverse_accum = stroke_reverse_accum + speed
    if stroke_reverse_accum < TURNAROUND_THRESHOLD then
      return
    end
    local new_dir = dx > 0 and 1 or -1
    stroke_direction = new_dir
    stroke_dist_x = new_dir * stroke_reverse_accum
    stroke_reverse_accum = 0
    stroke_steps_taken = 0
    stroke_target_steps = 0
    stroke_peak_speed = speed
    last_step_time = 0
    local info = get_layout_info()
    stroke_anchor_left = info.steps_left
    stroke_anchor_right = info.steps_right
  else
    stroke_reverse_accum = 0
    if stroke_direction == 0 and speed > 0.5 then
      stroke_direction = dx > 0 and 1 or -1
    end
    stroke_dist_x = stroke_dist_x + dx
    -- Decay peak speed gently over time so resting fingers return to 1:1 drag
    stroke_peak_speed = math.max(speed, stroke_peak_speed * 0.92)
  end

  local abs_dist = math.abs(stroke_dist_x)

  -- Ignore minor noise under deadzone
  if abs_dist < NOISE_DEADZONE and stroke_peak_speed < MIN_SPEED_TO_FORCE then
    return
  end

  local target_steps = 0
  if abs_dist >= COMMIT_THRESHOLD or stroke_peak_speed >= MIN_SPEED_TO_FORCE then
    target_steps = 1 + math.floor(math.max(0, abs_dist - COMMIT_THRESHOLD) / SWIPE_DISTANCE)
  end

  local max_available = (stroke_direction > 0) and stroke_anchor_right or stroke_anchor_left
  target_steps = math.min(target_steps, max_available)
  stroke_target_steps = target_steps

  -- Fire the first step in a direction immediately (zero delay); pace only multi-step repeats
  if target_steps > stroke_steps_taken and (stroke_steps_taken == 0 or (now - last_step_time >= MIN_STEP_INTERVAL_MS)) then
    navigate_focus(stroke_direction > 0 and "r" or "l")
    stroke_steps_taken = stroke_steps_taken + 1
    last_step_time = now
  end
end

local function handle_stroke_start(e)
  -- Cancel any active momentum from a previous flick
  momentum_session = momentum_session + 1

  stroke_dist_x = 0
  stroke_steps_taken = 0
  stroke_target_steps = 0
  stroke_peak_speed = 0
  stroke_direction = 0
  stroke_reverse_accum = 0
  last_step_time = 0

  local info = get_layout_info()
  stroke_anchor_left = info.steps_left
  stroke_anchor_right = info.steps_right

  -- Process the initial swipe delta passed to start(e) instead of discarding it
  if e and e.delta and e.delta.x then
    handle_stroke_update(e)
  end
end

local function handle_stroke_end()
  local dir = stroke_direction > 0 and "r" or "l"
  local max_available = (stroke_direction > 0) and stroke_anchor_right or stroke_anchor_left

  if stroke_direction ~= 0 and stroke_steps_taken == 0 and stroke_target_steps == 0
     and math.abs(stroke_dist_x) >= NOISE_DEADZONE and max_available > 0 then
    stroke_target_steps = 1
  end

  local remaining_steps = stroke_target_steps - stroke_steps_taken

  if remaining_steps > 0 and stroke_direction ~= 0 then
    -- Fire the first uncommitted step immediately on lift instead of waiting for a timer
    if stroke_steps_taken == 0 then
      navigate_focus(dir)
      remaining_steps = remaining_steps - 1
    end

    if remaining_steps > 0 then
      local session = momentum_session
      local function run_momentum(remaining)
        if remaining <= 0 then return end
        hl.timer(function()
          if session ~= momentum_session then return end
          navigate_focus(dir)
          run_momentum(remaining - 1)
        end, { timeout = MOMENTUM_INTERVAL_MS, type = "oneshot" })
      end
      run_momentum(remaining_steps)
    end
  end

  stroke_dist_x = 0
  stroke_steps_taken = 0
  stroke_target_steps = 0
  stroke_peak_speed = 0
  stroke_direction = 0
  stroke_reverse_accum = 0
  stroke_anchor_left = 0
  stroke_anchor_right = 0
  last_step_time = 0
end

hl.gesture({
  fingers = 3,
  direction = "horizontal",
  action = {
    start = handle_stroke_start,
    update = handle_stroke_update,
    finish = handle_stroke_end,
  },
})

-- Rescue 3-finger swipes that libinput misclassifies as 3-finger pinch (~12% of quick swipes):
-- forward lateral movement into the same instant horizontal focus handler, and vertical
-- movement into workspace switching so no 3-finger swipe is ever silently dropped.
local pinch_sum_x = 0
local pinch_sum_y = 0
local pinch_axis = nil -- "h" or "v"
local pinch_v_fired = false

local function handle_pinch_rescue_update(e)
  if not (e and e.delta) then return end
  local dx = e.delta.x or 0
  local dy = e.delta.y or 0
  pinch_sum_x = pinch_sum_x + dx
  pinch_sum_y = pinch_sum_y + dy

  if not pinch_axis then
    if (math.abs(pinch_sum_x) + math.abs(pinch_sum_y)) < NOISE_DEADZONE then
      return
    end
    if math.abs(pinch_sum_x) >= math.abs(pinch_sum_y) then
      pinch_axis = "h"
      handle_stroke_start({ delta = { x = pinch_sum_x, y = 0 }, time_ms = e.time_ms })
    else
      pinch_axis = "v"
    end
  elseif pinch_axis == "h" then
    handle_stroke_update(e)
  end

  if pinch_axis == "v" and not pinch_v_fired and math.abs(pinch_sum_y) >= 22 then
    pinch_v_fired = true
    hl.dispatch(hl.dsp.focus({ workspace = (pinch_sum_y > 0) and "m+1" or "m-1" }))
  end
end

local function handle_pinch_rescue_start(e)
  pinch_sum_x = 0
  pinch_sum_y = 0
  pinch_axis = nil
  pinch_v_fired = false
  handle_pinch_rescue_update(e)
end

local function handle_pinch_rescue_end()
  if pinch_axis == "h" then
    handle_stroke_end()
  elseif pinch_axis == "v" and not pinch_v_fired and math.abs(pinch_sum_y) >= 12 then
    hl.dispatch(hl.dsp.focus({ workspace = (pinch_sum_y > 0) and "m+1" or "m-1" }))
  end
  pinch_sum_x = 0
  pinch_sum_y = 0
  pinch_axis = nil
  pinch_v_fired = false
end

hl.gesture({
  fingers = 3,
  direction = "pinch",
  action = {
    start = handle_pinch_rescue_start,
    update = handle_pinch_rescue_update,
    finish = handle_pinch_rescue_end,
  },
})

-- Dynamically manage persistent workspaces and auto-collapse empty middle workspaces:
-- Workspace 1 can never disappear.
-- Workspaces up to (maxActive + 1) are kept persistent so trackpad swipe gestures
-- can navigate continuously to 1 workspace to the right of the highest active window,
-- without skipping empty workspaces or allowing navigation beyond that.
--
-- If an intermediate workspace is emptied (e.g. windows on 1, 2, 3, 4 and all windows
-- on 2 are closed/moved), subsequent workspaces collapse left (3->2, 4->3), keeping
-- active workspaces contiguous and leaving only the one right after them empty.
local timer_pending = false
local is_collapsing = false

local function collapse_workspaces()
  if is_collapsing then return false, nil end
  is_collapsing = true

  local did_shift = false
  local snapshot_windows = nil

  local ok, err = pcall(function()
    local all_windows = hl.get_windows() or {}
    snapshot_windows = all_windows

    -- Identify workspace blocks (base 0 for 1..10, base 10 for 11..20, etc.)
    local bases = {}
    bases[0] = true
    for _, w in ipairs(all_windows) do
      if w and w.workspace and type(w.workspace.id) == "number" and not w.pinned and w.workspace.id > 0 then
        local b = math.floor((w.workspace.id - 1) / 10) * 10
        bases[b] = true
      end
    end

    local active_ws = hl.get_active_workspace()
    local active_ws_id = active_ws and active_ws.id
    local active_win = hl.get_active_window()
    local active_win_addr = active_win and active_win.address
    local active_win_ws = active_win and active_win.workspace and active_win.workspace.id

    for base in pairs(bases) do
      local windows_by_ws = {}
      for id = base + 1, base + 10 do
        windows_by_ws[id] = {}
      end

      for _, w in ipairs(all_windows) do
        if w and w.workspace and type(w.workspace.id) == "number" and not w.pinned then
          local wid = w.workspace.id
          if wid >= base + 1 and wid <= base + 10 then
            table.insert(windows_by_ws[wid], w)
          end
        end
      end

      local occupied = {}
      for id = base + 1, base + 10 do
        if #windows_by_ws[id] > 0 then
          table.insert(occupied, id)
        end
      end

      -- Check if any workspace needs shifting
      local needs_shift = false
      for i, src_ws in ipairs(occupied) do
        local target_ws = base + i
        if src_ws ~= target_ws then
          needs_shift = true
          break
        end
      end

      if needs_shift then
        did_shift = true
        local ws_map = {}
        for i, src_ws in ipairs(occupied) do
          local target_ws = base + i
          ws_map[src_ws] = target_ws

          if src_ws ~= target_ws then
            -- Sort windows left-to-right to preserve column order
            table.sort(windows_by_ws[src_ws], function(a, b)
              local ax = (a.at and a.at.x) or 0
              local bx = (b.at and b.at.x) or 0
              return ax < bx
            end)

            for _, w in ipairs(windows_by_ws[src_ws]) do
              hl.dispatch(hl.dsp.window.move({
                workspace = tostring(target_ws),
                follow = false,
                window = "address:" .. w.address
              }))
            end
          end
        end

        -- Update focus so user stays with their active window or workspace
        if active_win and active_win_ws and ws_map[active_win_ws] then
          local new_ws = ws_map[active_win_ws]
          if new_ws ~= active_win_ws then
            hl.dispatch(hl.dsp.focus({ workspace = tostring(new_ws) }))
            hl.dispatch(hl.dsp.focus({ window = "address:" .. active_win_addr }))
          end
        elseif active_ws_id and active_ws_id >= base + 1 and active_ws_id <= base + 10 then
          if ws_map[active_ws_id] then
            local new_ws = ws_map[active_ws_id]
            if new_ws ~= active_ws_id then
              hl.dispatch(hl.dsp.focus({ workspace = tostring(new_ws) }))
            end
          else
            local target_focus = math.min(active_ws_id, base + math.max(1, #occupied + 1))
            if target_focus ~= active_ws_id then
              hl.dispatch(hl.dsp.focus({ workspace = tostring(target_focus) }))
            end
          end
        end
      end
    end
  end)

  if not ok then
    print("collapse_workspaces error: " .. tostring(err))
  end

  is_collapsing = false
  return did_shift, snapshot_windows
end

local last_persistent_limits = {}

local function update_persistent_workspaces(force, preloaded_windows)
  local ok, err = pcall(function()
    local windows = preloaded_windows or hl.get_windows() or {}
    local bases = {}
    bases[0] = true
    for _, w in ipairs(windows) do
      if w and w.workspace and type(w.workspace.id) == "number" and not w.pinned and w.workspace.id > 0 then
        local b = math.floor((w.workspace.id - 1) / 10) * 10
        bases[b] = true
      end
    end

    for base in pairs(bases) do
      local maxActive = base + 1
      for _, w in ipairs(windows) do
        if w and w.workspace and type(w.workspace.id) == "number" and not w.pinned then
          local wid = w.workspace.id
          if wid >= base + 1 and wid <= base + 10 and wid > maxActive then
            maxActive = wid
          end
        end
      end

      local limit = math.min(base + 10, maxActive + 1)
      if force or last_persistent_limits[base] ~= limit then
        last_persistent_limits[base] = limit
        for id = base + 1, limit do
          hl.workspace_rule({ workspace = tostring(id), persistent = true, layout = "scrolling" })
        end
        for id = limit + 1, base + 10 do
          hl.workspace_rule({ workspace = tostring(id), persistent = false, layout = "scrolling" })
        end
      end
    end
  end)
  if not ok then
    print("update_persistent_workspaces error: " .. tostring(err))
  end
end

local function schedule_workspace_update()
  if not timer_pending then
    timer_pending = true
    hl.timer(function()
      timer_pending = false
      local shifted, snapshot = false, nil
      if not is_collapsing then
        shifted, snapshot = collapse_workspaces()
      end
      update_persistent_workspaces(false, shifted and nil or snapshot)
    end, { timeout = 50, type = "oneshot" })
  end
end

local function on_workspace_state_change()
  if is_collapsing then return end
  schedule_workspace_update()
end

-- Automatically size newly spawned apps so they always cover the available empty screen:
-- 1. Full empty screen (swiped right an entire window, or empty workspace) -> covers entire screen (1.0).
-- 2. Half empty screen (terminal on half screen, or swiped right half a window) -> covers other half (0.5).
local spawn_timers = {}
local function set_spawn_timer(fn, timeout)
  local t
  t = hl.timer(function()
    spawn_timers[t] = nil
    fn()
  end, { type = "oneshot", timeout = timeout or 25 })
  spawn_timers[t] = true
  return t
end

local function handle_window_spawned(win)
  if not win then
    win = hl.get_active_window()
  end
  if not win or win.floating then return end

  local win_ws_id = win.workspace and win.workspace.id
  if not win_ws_id then
    local ws = hl.get_active_workspace()
    win_ws_id = ws and ws.id
  end

  local shift_info = win_ws_id and ws_extra_shift[win_ws_id]
  local mon_width = get_logical_monitor_width()

  local target_ratio = nil
  local fit_method = "fit active"
  local prev_win_addr = nil
  local prev_win_target_ratio = nil

  if shift_info and shift_info.state == "full" then
    target_ratio = 1.0
    fit_method = "fit active"
    if not shift_info.was_half then
      prev_win_addr = shift_info.address
      prev_win_target_ratio = 1.0
    end
  elseif shift_info and shift_info.state == "half" then
    target_ratio = 0.5
    fit_method = "fit toend"
  else
    local all_windows = hl.get_windows() or {}
    local ws_windows = {}
    for _, w in ipairs(all_windows) do
      if w and w.workspace and w.workspace.id == win_ws_id and not w.floating and not w.pinned and w.address ~= win.address then
        table.insert(ws_windows, w)
      end
    end

    table.sort(ws_windows, function(a, b)
      local ax = (a.at and a.at.x) or 0
      local bx = (b.at and b.at.x) or 0
      if ax ~= bx then return ax < bx end
      return (a.at.y or 0) < (b.at.y or 0)
    end)

    if #ws_windows == 0 then
      target_ratio = 1.0
      fit_method = "fit active"
    else
      target_ratio = 0.5
      fit_method = "fit toend"
      local last_w = ws_windows[#ws_windows]
      if get_window_is_fullscreen(last_w, mon_width) then
        prev_win_addr = last_w.address
        prev_win_target_ratio = 0.5
      end
    end
  end

  if win_ws_id then
    ws_extra_shift[win_ws_id] = nil
  end

  if target_ratio then
    local win_addr = win.address
    local function apply_resize()
      if prev_win_addr and prev_win_target_ratio then
        local pw = hl.get_window("address:" .. prev_win_addr)
        if pw and not pw.floating then
          local p_ratio = (pw.size and pw.size.x and mon_width > 0) and (pw.size.x / mon_width) or 0
          if math.abs(p_ratio - prev_win_target_ratio) > 0.08 then
            hl.dispatch(hl.dsp.focus({ window = "address:" .. prev_win_addr }))
            hl.dispatch(hl.dsp.layout(string.format("colresize %.2f", prev_win_target_ratio)))
          end
        end
      end

      if win_addr then
        local w = hl.get_window("address:" .. win_addr)
        if w and not w.floating then
          local mon_w = mon_width
          local cur_ratio = (w.size and w.size.x and mon_w > 0) and (w.size.x / mon_w) or 0
          if math.abs(cur_ratio - target_ratio) > 0.05 then
            hl.dispatch(hl.dsp.focus({ window = "address:" .. win_addr }))
            hl.dispatch(hl.dsp.layout(string.format("colresize %.2f", target_ratio)))
            hl.dispatch(hl.dsp.layout(fit_method))
          end
        end
      end
    end

    set_spawn_timer(apply_resize, 80)
    set_spawn_timer(apply_resize, 200)
  end
end

update_persistent_workspaces()

hl.on("window.open", function(window)
  if is_collapsing then return end
  handle_window_spawned(window)
  schedule_workspace_update()
end)
hl.on("window.close", on_workspace_state_change)
hl.on("window.destroy", on_workspace_state_change)
hl.on("window.move_to_workspace", on_workspace_state_change)
hl.on("workspace.active", function()
  schedule_workspace_update()
  resync_bar(false)
end)
hl.on("config.reloaded", function()
  collapse_workspaces()
  update_persistent_workspaces(true)
end)

