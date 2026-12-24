-- Change the default Omarchy look'n'feel.

-- Opt another application in to Omarchy's standard transparency.
-- Find its class with: hyprctl clients
-- o.transparent_window("my-app")
-- o.transparent_window("my-app", "0.9 0.85") -- Custom active/inactive opacity.
-- Note: VS Code custom frosted glass transparency (0.88 0.82) is configured via window_rule below.


-- https://wiki.hypr.land/Configuring/Basics/Variables/#general
-- hl.config({
--   general = {
--     -- No gaps between windows or borders.
--     gaps_in = 0,
--     gaps_out = 0,
--     border_size = 0,
--
--     -- Change to niri-like side-scrolling layout.
--     layout = "scrolling",
--   },
-- })

-- https://wiki.hypr.land/Configuring/Basics/Variables/#decoration
-- hl.config({
--   decoration = {
--     -- Use round window corners.
--     rounding = 8,
--
--     -- Dim unfocused windows (0.0 = no dim, 1.0 = fully dimmed).
--     dim_inactive = true,
--     dim_strength = 0.15,
--   },
-- })

-- https://wiki.hypr.land/Configuring/Basics/Variables/#animations
-- hl.config({
--   animations = {
--     -- Disable all animations.
--     enabled = false,
--   },
-- })

-- https://wiki.hypr.land/Configuring/Basics/Variables/#layout
-- hl.config({
--   layout = {
--     -- Avoid overly wide single-window layouts on wide screens.
--     single_window_aspect_ratio = { 1, 1 },
--   },
-- })

-- https://wiki.hypr.land/Configuring/Layouts/Scrolling-Layout/
-- hl.config({
--   scrolling = {
--     -- See only one column per screen instead of two.
--     column_width = 0.97,
--   },
-- })
--
-- Change the default Omarchy look'n'feel.

hl.config({
  general = {
    gaps_in = 0,
    gaps_out = 0,
    border_size = 0,
    layout = "scrolling",
  },
  scrolling = {
    column_width = 0.5,
    wrap_focus = false,
    fullscreen_on_one_column = true,
  },
  decoration = {
    -- Setting global rounding to 23 aligns Omarchy shell popups, widgets, and menus with oxleovision.
    -- Workspace windows are pinned to rounding = 0 via window rules below.
    rounding = 23,

    dim_inactive = true,
    dim_strength = 0.15,
    dim_around = 0.15,

    shadow = {
      enabled = true,
      range = 18,
      render_power = 3,
      color = "rgba(00000077)",
      color_inactive = "rgba(00000000)",
    },

    blur = {
      enabled = true,
      size = 5,
      passes = 2,
      new_optimizations = true,
      ignore_opacity = true,
      xray = false,
      noise = 0.01,
      contrast = 1.05,
      brightness = 0.85,
      vibrancy = 0.38,
      vibrancy_darkness = 0.0,
      popups = true,
      special = false,
    },
  },
})

-- Keep workspace tiled windows at corner rounding = 0, no outline/border
hl.window_rule({ match = { float = false }, rounding = 0, border_size = 0 })

-- Define custom snappy, smooth curves
hl.curve("fluent_decel", { type = "bezier", points = { {0.1, 1}, {1, 1} } })
hl.curve("easeOutExpo", { type = "bezier", points = { {0.16, 1}, {0.3, 1} } })
hl.curve("geminiChill", { type = "bezier", points = { {0.33, 1}, {0.68, 1} } })

-- Snappy workspace transitions (vertical slide matches vertical swipe gestures)
hl.animation({ 
  leaf = "workspaces", 
  enabled = true, 
  speed = 2.6, 
  bezier = "easeOutExpo", 
  style = "slidevert" 
})

-- Snappy, crisp window opening without heavy geometry scaling lag
hl.animation({
  leaf = "windowsIn",
  enabled = true,
  speed = 2.2,
  bezier = "easeOutExpo",
  style = "popin 96%",
})

-- Smooth exponential exit for closing windows (replaces abrupt linear)
hl.animation({
  leaf = "windowsOut",
  enabled = true,
  speed = 1.6,
  bezier = "easeOutExpo",
  style = "popin 96%",
})

-- Fast, responsive window tiling moves (matching Apple-style vertical workspace curve)
hl.animation({
  leaf = "windowsMove",
  enabled = true,
  speed = 2.6,
  bezier = "easeOutExpo",
})

-- Smooth cross-fade when switching active window focus
hl.animation({
  leaf = "fadeSwitch",
  enabled = true,
  speed = 2.2,
  bezier = "easeOutExpo",
})

-- Buttery-smooth exponential ease for backdrop dimming and layer popups (menu, clipboard, emojis, polkit, etc.)
hl.animation({
  leaf = "fadeDim",
  enabled = true,
  speed = 2.2,
  bezier = "easeOutExpo",
})

hl.animation({
  leaf = "fadeLayersIn",
  enabled = true,
  speed = 2.2,
  bezier = "easeOutExpo",
})

hl.animation({
  leaf = "fadeLayersOut",
  enabled = true,
  speed = 1.8,
  bezier = "easeOutExpo",
})

hl.animation({
  leaf = "layersIn",
  enabled = true,
  speed = 2.2,
  bezier = "easeOutExpo",
  style = "fade",
})

hl.animation({
  leaf = "layersOut",
  enabled = true,
  speed = 1.8,
  bezier = "easeOutExpo",
  style = "fade",
})

-- Smart borders & gaps: remove outline and gaps when only one window is on the workspace
hl.workspace_rule({ workspace = "w[tv1]s[false]", gaps_out = 0, gaps_in = 0 })
hl.workspace_rule({ workspace = "f[1]s[false]", gaps_out = 0, gaps_in = 0 })
hl.window_rule({ match = { float = false, workspace = "w[tv1]s[false]" }, border_size = 0, rounding = 0 })
hl.window_rule({ match = { float = false, workspace = "f[1]s[false]" }, border_size = 0, rounding = 0 })

-- --- oxleovision Transparency Effects ---------------------------------------
o.window({ tag = "default-opacity" }, { opacity = "1 0.84" })
o.window({ tag = "transparent-window" }, { opacity = "1 0.84" })

-- Terminals, Herdr, and AI Agents frosted glass transparency (slightly frosted even when focused, solid in fullscreen)
hl.window_rule({
  match = { tag = "terminal" },
  opacity = "0.84 0.78 1.0",
})
hl.window_rule({
  match = { class = "(Alacritty|kitty|foot|org\\.codeberg\\.dnkl\\.foot|com\\.mitchellh\\.ghostty|org\\.wezfurlong\\.wezterm|org\\.omarchy\\.herdr|org\\.omarchy\\.agent|org\\.omarchy\\.btop|org\\.omarchy\\.terminal|.*herdr.*|TUI\\..*)" },
  opacity = "0.84 0.78 1.0",
})
hl.window_rule({
  match = { initial_class = "(Alacritty|kitty|foot|org\\.codeberg\\.dnkl\\.foot|com\\.mitchellh\\.ghostty|org\\.wezfurlong\\.wezterm|org\\.omarchy\\.herdr|org\\.omarchy\\.agent|org\\.omarchy\\.btop|org\\.omarchy\\.terminal|.*herdr.*|TUI\\..*)" },
  opacity = "0.84 0.78 1.0",
})

-- Prevent initial-frame / backdrop-blur flickering on OpenGL/EGL (egui/winit) and Qt6 Quick apps
hl.window_rule({
  match = { class = "(omacalc|omacut|omawrite|omaview|plain|signed|monologue|hype|ai\\.storyteller\\..*|artcraft.*)" },
  no_blur = true,
  opaque = true,
  no_anim = true,
})
hl.window_rule({
  match = { initial_class = "(omacalc|omacut|omawrite|omaview|plain|signed|monologue|hype|ai\\.storyteller\\..*|artcraft.*)" },
  no_blur = true,
  opaque = true,
  no_anim = true,
})

-- VS Code frosted glass transparency (evaluated after transparent-window so active state stays glassy)
hl.window_rule({
  match = { class = "(com\\.microsoft\\.VSCode|code-url-handler|[cC]ode)" },
  opacity = "0.88 0.82",
})
hl.window_rule({
  match = { initial_class = "(com\\.microsoft\\.VSCode|code-url-handler|[cC]ode)" },
  opacity = "0.88 0.82",
})

-- Chrome / Chromium frosted glass transparency (subtle when active, glassier when inactive, fully solid in fullscreen)
hl.window_rule({
  match = { class = "((google-)?[cC]hrom(e|ium)|chromium-browser)" },
  opacity = "0.88 0.82 1.0",
})
hl.window_rule({
  match = { initial_class = "((google-)?[cC]hrom(e|ium)|chromium-browser)" },
  opacity = "0.88 0.82 1.0",
})

-- Firefox / Zen frosted glass transparency (only on default New Tab / start search page; solid when browsing)
hl.window_rule({
  match = {
    class = "([fF]irefox|org\\.mozilla\\.firefox|zen|librewolf)",
    title = "^(Mozilla Firefox( Private Browsing|\\s*\\(Privat surfning\\))?|(New Tab|Ny flik|Firefox Home)( — | - )Mozilla Firefox|Zen Browser|LibreWolf)$",
  },
  opacity = "0.82 0.76 1.0",
})

-- Obsidian frosted glass transparency (pronounced frosted glass effect, solid in fullscreen)
hl.window_rule({
  match = { class = "([oO]bsidian|md\\.obsidian\\.Obsidian)" },
  opacity = "0.78 0.72 1.0",
})
hl.window_rule({
  match = { initial_class = "([oO]bsidian|md\\.obsidian\\.Obsidian)" },
  opacity = "0.78 0.72 1.0",
})

-- Blur and focus layer-shell surfaces
hl.layer_rule({ match = { namespace = "omarchy-osd" }, blur = true, ignore_alpha = 0.32 })
hl.layer_rule({ match = { namespace = "omarchy-notifications" }, blur = true, ignore_alpha = 0.32 })
hl.layer_rule({ match = { namespace = "omarchy-bar" }, blur = true, blur_popups = true, ignore_alpha = 0.32 })
hl.layer_rule({ match = { namespace = "omarchy-dock" }, blur = true, ignore_alpha = 0.32 })
hl.layer_rule({ match = { namespace = "^(omarchy-menu|omarchy-keyboard-panel|omarchy-clipboard|omarchy-emojis|omarchy-image-selector|omarchy-polkit|omarchy-reminders|omarchy-network-qr|omarchy-dock-apps)$" }, blur = true, ignore_alpha = 0.32, dim_around = true })


