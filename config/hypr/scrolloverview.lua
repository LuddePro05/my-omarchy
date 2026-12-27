-- ScrollOverview: Niri/Noctalia-style zoom-out overview for Hyprland's scrolling layout.
-- Built from https://github.com/yayuuu/hyprland-scroll-overview
-- Rebuild after Hyprland updates with: ~/Work/my-omarchy/scripts/build-scrolloverview.sh

local paths = require("default.hypr.paths")
local PLUGIN_PATH = paths.home .. "/.local/lib/hyprland-plugins/scrolloverview-omarchy.so"

local function plugin_installed()
  local file = io.open(PLUGIN_PATH, "r")
  if not file then
    return false
  end
  file:close()
  return true
end

if not plugin_installed() then
  return
end

hl.plugin.load(PLUGIN_PATH)

if not (hl.plugin and hl.plugin.scrolloverview) then
  return
end

hl.config({
  plugin = {
    scrolloverview = {
      gesture_distance = 300,
      scale = 0.5,
      workspace_gap = 64,
      layout = "vertical",
      cross_monitor_drag = true,
      submap_name = "scrolloverview",
      wallpaper = 0,
      wallpaper_layer = "auto",
      blur = true,
      shadow = {
        enabled = false,
      },
      input = {
        scroll_event_delay = 150,
        touchpad_scroll_factor = 1.0,
        scrolling_mode = 0,
        drag_mode = 0,
        drag_threshold = 10,
      },
    },
  },
})

-- Single tap on Super (left or right) toggles the zoomed-out scrolling overview.
-- Uses release = true so Super+<key> chords never accidentally trigger it,
-- and submap_universal = true so tapping Super again closes the overview.
o.bind("SUPER + SUPER_L", "Toggle workspace overview", function()
  hl.plugin.scrolloverview.overview("toggle all")
end, { release = true, submap_universal = true })

o.bind("SUPER + SUPER_R", nil, function()
  hl.plugin.scrolloverview.overview("toggle all")
end, { release = true, submap_universal = true })

local function close_overview_and_sync()
  hl.plugin.scrolloverview.overview("off")
  if _G.sync_extra_shift_from_layout then
    hl.timer(_G.sync_extra_shift_from_layout, { timeout = 80, type = "oneshot" })
  end
end

local function launch_in_overview(cmd)
  if _G.sync_extra_shift_from_layout then
    _G.sync_extra_shift_from_layout()
  end
  hl.exec_cmd(cmd)
end

-- Navigation & window actions while the overview is open.
-- Defining this submap also causes Hyprland to emit submap>>scrolloverview / submap>>
-- events, which the topbar Omarchy icon and 3x3 matrix use to track overview state.
hl.define_submap("scrolloverview", function()
  -- Overview navigation (arrows, hjkl, and SUPER+arrows)
  hl.bind("left", hl.plugin.scrolloverview.navigate("left"))
  hl.bind("right", hl.plugin.scrolloverview.navigate("right"))
  hl.bind("up", hl.plugin.scrolloverview.navigate("up"))
  hl.bind("down", hl.plugin.scrolloverview.navigate("down"))
  hl.bind("h", hl.plugin.scrolloverview.navigate("left"))
  hl.bind("l", hl.plugin.scrolloverview.navigate("right"))
  hl.bind("k", hl.plugin.scrolloverview.navigate("up"))
  hl.bind("j", hl.plugin.scrolloverview.navigate("down"))
  hl.bind("SUPER + LEFT", hl.plugin.scrolloverview.navigate("left"))
  hl.bind("SUPER + RIGHT", hl.plugin.scrolloverview.navigate("right"))
  hl.bind("SUPER + UP", hl.plugin.scrolloverview.navigate("up"))
  hl.bind("SUPER + DOWN", hl.plugin.scrolloverview.navigate("down"))

  -- Confirm / exit overview
  hl.bind("return", close_overview_and_sync)
  hl.bind("escape", close_overview_and_sync)

  -- Mouse interactions inside overview
  hl.bind("mouse:272", function()
    hl.plugin.scrolloverview.overview("select")
    hl.plugin.scrolloverview.window("select")
    close_overview_and_sync()
  end, { mouse = true })
  hl.bind("mouse:274", hl.plugin.scrolloverview.window("close"), { mouse = true })
  hl.bind("SUPER + mouse:272", hl.dsp.window.drag(), { mouse = true })

  -- Window management controls acting directly inside zoomed-out mode
  hl.bind("SUPER + W", hl.dsp.window.close())
  hl.bind("SUPER + Q", hl.dsp.window.close())
  hl.bind("SUPER + F", function()
    if _G.toggle_fullscreen_inflate then
      _G.toggle_fullscreen_inflate()
    else
      hl.dispatch(hl.dsp.window.fullscreen({ mode = "fullscreen" }))
    end
  end)
  hl.bind("SUPER + ALT + F", function()
    if _G.toggle_fullscreen_inflate then
      _G.toggle_fullscreen_inflate()
    else
      hl.dispatch(hl.dsp.window.fullscreen({ mode = "maximized" }))
    end
  end)
  hl.bind("SUPER + T", hl.dsp.window.float({ action = "toggle" }))
  hl.bind("SUPER + O", hl.dsp.exec_cmd("omarchy-hyprland-window-pop"))
  hl.bind("SUPER + M", hl.dsp.exec_cmd("omarchy-hyprland-window-minimize"))
  hl.bind("SUPER + SHIFT + LEFT", hl.dsp.window.swap({ direction = "l" }))
  hl.bind("SUPER + SHIFT + RIGHT", hl.dsp.window.swap({ direction = "r" }))
  hl.bind("SUPER + SHIFT + UP", hl.dsp.window.swap({ direction = "u" }))
  hl.bind("SUPER + SHIFT + DOWN", hl.dsp.window.swap({ direction = "d" }))

  -- Workspace jumping & moving windows across workspaces
  hl.bind("SUPER + TAB", hl.dsp.focus({ workspace = "m+1" }))
  hl.bind("SUPER + SHIFT + TAB", hl.dsp.focus({ workspace = "m-1" }))
  for workspace = 1, 10 do
    local key = "code:" .. tostring(workspace + 9)
    hl.bind("SUPER + " .. key, o.workspaces.focus(workspace))
    hl.bind("SUPER + SHIFT + " .. key, o.workspaces.move_window(workspace))
  end

  -- Launch apps directly into the focused workspace / blank right slot
  hl.bind("SUPER + RETURN", function() launch_in_overview(o.launch_terminal()) end)
  hl.bind("SUPER + ALT + RETURN", function() launch_in_overview("omarchy-launch-terminal-tmux") end)
  hl.bind("SUPER + CTRL + RETURN", function() launch_in_overview("omarchy-launch-terminal-herdr") end)
  hl.bind("SUPER + SHIFT + RETURN", function() launch_in_overview("omarchy-launch-browser") end)
  hl.bind("SUPER + SHIFT + B", function() launch_in_overview("omarchy-launch-browser") end)
  hl.bind("SUPER + SHIFT + ALT + B", function() launch_in_overview("omarchy-launch-browser --private") end)
  hl.bind("SUPER + SHIFT + F", function() launch_in_overview("omarchy-launch-files") end)
  hl.bind("SUPER + SHIFT + N", function() launch_in_overview("omarchy-launch-editor") end)
  hl.bind("SUPER + SHIFT + T", function() launch_in_overview("omarchy-launch-tui btop") end)
  hl.bind("SUPER + SHIFT + O", function() launch_in_overview(o.launch_sole("^obsidian$", "obsidian")) end)
  hl.bind("SUPER + SHIFT + W", function() launch_in_overview(o.launch("omawrite")) end)
  hl.bind("SUPER + SHIFT + Q", function() launch_in_overview("omacalc") end)

  -- Menus: exit overview cleanly before opening shell menus
  hl.bind("SUPER + SPACE", function()
    close_overview_and_sync()
    hl.exec_cmd("omarchy-menu toggle root")
  end)
  hl.bind("SUPER + ALT + SPACE", function()
    close_overview_and_sync()
    hl.exec_cmd("omarchy-shell omarchy.dock apps")
  end)

  -- Swallow all other unbound keys (including Shift/Ctrl/Alt combos) so typing never leaks into the hovered window
  hl.bind("catchall", function() end, { ignore_mods = true })
end)
