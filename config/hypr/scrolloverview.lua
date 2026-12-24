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

-- Navigation & window actions while the overview is open.
-- Defining this submap also causes Hyprland to emit submap>>scrolloverview / submap>>
-- events, which the topbar Omarchy icon uses to track active overview state.
hl.define_submap("scrolloverview", function()
  hl.bind("left", hl.plugin.scrolloverview.navigate("left"))
  hl.bind("right", hl.plugin.scrolloverview.navigate("right"))
  hl.bind("up", hl.plugin.scrolloverview.navigate("up"))
  hl.bind("down", hl.plugin.scrolloverview.navigate("down"))
  hl.bind("h", hl.plugin.scrolloverview.navigate("left"))
  hl.bind("l", hl.plugin.scrolloverview.navigate("right"))
  hl.bind("k", hl.plugin.scrolloverview.navigate("up"))
  hl.bind("j", hl.plugin.scrolloverview.navigate("down"))
  hl.bind("return", function()
    hl.plugin.scrolloverview.overview("off")
    if _G.sync_extra_shift_from_layout then
      hl.timer(_G.sync_extra_shift_from_layout, { timeout = 80, type = "oneshot" })
    end
  end)
  hl.bind("escape", function()
    hl.plugin.scrolloverview.overview("off")
    if _G.sync_extra_shift_from_layout then
      hl.timer(_G.sync_extra_shift_from_layout, { timeout = 80, type = "oneshot" })
    end
  end)
  hl.bind("mouse:272", function()
    hl.plugin.scrolloverview.overview("select")
    hl.plugin.scrolloverview.window("select")
    hl.plugin.scrolloverview.overview("off")
    if _G.sync_extra_shift_from_layout then
      hl.timer(_G.sync_extra_shift_from_layout, { timeout = 80, type = "oneshot" })
    end
  end, { mouse = true })
  hl.bind("mouse:274", hl.plugin.scrolloverview.window("close"), { mouse = true })
  hl.bind("SUPER + mouse:272", hl.dsp.window.drag(), { mouse = true })
end)
