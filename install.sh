#!/usr/bin/env bash
# ==============================================================================
#  my-omarchy : One-step restoration and setup script
#  Restores all custom Hyprland, Omarchy shell, bar plugins, animations,
#  terminals, prompt, and Catppuccin theme customizations on a new machine.
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BACKUP_DIR="$HOME/.config/omarchy-backup-$(date +%Y%m%d_%H%M%S)"

echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "  🚀 Restoring my-omarchy Customizations"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

# 1. Backup existing configs if they exist
echo "📦 Backing up existing configs to: $BACKUP_DIR"
mkdir -p "$BACKUP_DIR"

# Ensure Kitty terminal is installed
if command -v omarchy-pkg-add &>/dev/null; then
  echo "🐱 Ensuring Kitty is installed..."
  omarchy-pkg-add kitty 2>/dev/null || sudo pacman -S --noconfirm --needed kitty 2>/dev/null || true
fi

for item in hypr omarchy herdr alacritty kitty ghostty fontconfig gtk-4.0 fastfetch walker waybar chromium-flags.conf brave-flags.conf starship.toml Code Typora nvim; do
  if [ -e "$HOME/.config/$item" ]; then
    cp -a "$HOME/.config/$item" "$BACKUP_DIR/"
  fi
done

[ -f "$HOME/.zshrc" ] && cp -a "$HOME/.zshrc" "$BACKUP_DIR/.zshrc"
[ -f "$HOME/.bashrc" ] && cp -a "$HOME/.bashrc" "$BACKUP_DIR/.bashrc"

# 2. Deploy ~/.config items
echo "📁 Deploying configurations into ~/.config..."
mkdir -p "$HOME/.config"
cp -a "$SCRIPT_DIR/config/"* "$HOME/.config/"

# Ensure Chromium custom Catppuccin theme extension is installed
mkdir -p "$HOME/.config/chromium/extensions"
cp -a "$SCRIPT_DIR/extensions/chromium-theme-catppuccin-mocha" "$HOME/.config/chromium/extensions/catppuccin-mocha-blue"

# Ensure Firefox frosted glass OS-matched CSS and user.js are installed in existing profiles
if [ -d "$SCRIPT_DIR/extensions/firefox-frosted-glass" ]; then
  for ff_base in "$HOME/.config/mozilla/firefox" "$HOME/.mozilla/firefox"; do
    [ -d "$ff_base" ] || continue
    for ff_profile in "$ff_base"/*/; do
      [ -f "${ff_profile}prefs.js" ] || [ -f "${ff_profile}times.json" ] || continue
      mkdir -p "${ff_profile}chrome"
      cp -a "$SCRIPT_DIR/extensions/firefox-frosted-glass/user.js" "${ff_profile}user.js"
      cp -a "$SCRIPT_DIR/extensions/firefox-frosted-glass/chrome/"* "${ff_profile}chrome/"
    done
  done
fi

# Fix any hardcoded home paths in flag files for the new user's username
if [ -f "$HOME/.config/chromium-flags.conf" ]; then
  sed -i "s|/home/[^/]*|$HOME|g" "$HOME/.config/chromium-flags.conf"
fi
if [ -f "$HOME/.config/brave-flags.conf" ]; then
  sed -i "s|/home/[^/]*|$HOME|g" "$HOME/.config/brave-flags.conf"
fi
if [ -f "$HOME/.config/gtk-4.0/gtk.css" ]; then
  sed -i "s|/home/[^/]*|$HOME|g" "$HOME/.config/gtk-4.0/gtk.css"
fi

# 3. Ensure executable permissions on scripts & hooks
echo "🔧 Setting executable permissions on scripts and hooks..."
chmod +x "$HOME/.config/herdr/shell" 2>/dev/null || true
chmod +x "$HOME/.config/omarchy/plugins/ludde.bar/sample-window-color" 2>/dev/null || true
chmod +x "$HOME/.config/omarchy/plugins/ludde.bar/sample-window-color.py" 2>/dev/null || true
chmod +x "$HOME/.config/omarchy/plugins/ludde.bar/hypr-events" 2>/dev/null || true
chmod +x "$HOME/.config/omarchy/plugins/ludde.bar/hypr-events.py" 2>/dev/null || true
if [ -d "$HOME/.config/omarchy/hooks" ]; then
  find "$HOME/.config/omarchy/hooks" -type f -name "*.hook" -exec chmod +x {} + 2>/dev/null || true
  find "$HOME/.config/omarchy/hooks" -type f -name "*-sync" -exec chmod +x {} + 2>/dev/null || true
  find "$HOME/.config/omarchy/hooks/theme-set.d" -type f -exec chmod +x {} + 2>/dev/null || true
fi

# 4. Clone third-party Omarchy shell plugins if missing
echo "🔌 Ensuring shell plugins are present..."
mkdir -p "$HOME/.config/omarchy/plugins"

if [ ! -d "$HOME/.config/omarchy/plugins/jankeesvw.herdr" ]; then
  echo "  - Cloning omarchy-herdr plugin..."
  git clone https://github.com/jankeesvw/omarchy-herdr.git "$HOME/.config/omarchy/plugins/jankeesvw.herdr"
fi

if [ ! -d "$HOME/.config/omarchy/plugins/omaplug" ]; then
  echo "  - Cloning omaplug..."
  git clone https://github.com/fross100/omaplug.git "$HOME/.config/omarchy/plugins/omaplug"
fi

if [ ! -d "$HOME/.config/omarchy/plugins/io.github.thisisgm.omapods" ]; then
  echo "  - Cloning omapods..."
  git clone https://github.com/thisisgm/omarchy-pods "$HOME/.config/omarchy/plugins/io.github.thisisgm.omapods"
fi

if [ ! -d "$HOME/.config/omarchy/plugins/nosignal.omasend" ]; then
  echo "  - Cloning omasend..."
  git clone https://github.com/28allday/omasend-quattro.git "$HOME/.config/omarchy/plugins/nosignal.omasend"
fi

# 5. Clone zsh fzf-tab plugin if missing
if [ ! -d "$HOME/.zsh/fzf-tab" ]; then
  echo "  - Cloning zsh fzf-tab plugin..."
  mkdir -p "$HOME/.zsh"
  git clone https://github.com/Aloxaf/fzf-tab "$HOME/.zsh/fzf-tab"
fi

# 6. Build starship-powerline-dir helper and sample-window-color if gcc is available
if command -v gcc &>/dev/null; then
  if [ -f "$HOME/.config/starship-powerline-dir.c" ]; then
    echo "⚙️  Compiling starship-powerline-dir binary..."
    mkdir -p "$HOME/.local/bin"
    gcc -O3 -o "$HOME/.local/bin/starship-powerline-dir" "$HOME/.config/starship-powerline-dir.c" -lm
    chmod +x "$HOME/.local/bin/starship-powerline-dir"
  fi
  if [ -f "$HOME/.config/omarchy/plugins/ludde.bar/sample-window-color.c" ]; then
    echo "⚙️  Compiling sample-window-color binary..."
    gcc -O3 -o "$HOME/.config/omarchy/plugins/ludde.bar/sample-window-color" "$HOME/.config/omarchy/plugins/ludde.bar/sample-window-color.c"
    chmod +x "$HOME/.config/omarchy/plugins/ludde.bar/sample-window-color"
  fi
  if [ -f "$HOME/.config/omarchy/plugins/ludde.bar/hypr-events.c" ]; then
    echo "⚙️  Compiling hypr-events binary..."
    gcc -O3 -o "$HOME/.config/omarchy/plugins/ludde.bar/hypr-events" "$HOME/.config/omarchy/plugins/ludde.bar/hypr-events.c"
    chmod +x "$HOME/.config/omarchy/plugins/ludde.bar/hypr-events"
  fi
else
  echo "⚠️  gcc not found; install gcc to compile native helpers."
fi

# 7. VS Code cursor trail setup
if [ -d "/usr/share/code" ]; then
  echo "✨ Deploying VS Code cursor trail..."
  python3 "$SCRIPT_DIR/config/Code/install-cursor-trail.py" || true
fi

# 8. Obsidian Codeblock Customizer deployment
if [ -f "$HOME/.config/obsidian/obsidian.json" ]; then
  echo "📝 Ensuring Obsidian Codeblock Customizer is deployed across vaults..."
  python3 -c '
import json, os, shutil
cfg_path = os.path.expanduser("~/.config/obsidian/obsidian.json")
try:
    with open(cfg_path) as f:
        data = json.load(f)
    for v in data.get("vaults", {}).values():
        vpath = v.get("path")
        if vpath and os.path.isdir(vpath):
            plugin_dir = os.path.join(vpath, ".obsidian", "plugins", "codeblock-customizer")
            os.makedirs(plugin_dir, exist_ok=True)
            src_dir = os.path.expanduser("'"$SCRIPT_DIR"'/config/obsidian/plugins/codeblock-customizer")
            if os.path.isdir(src_dir):
                for f in os.listdir(src_dir):
                    shutil.copy2(os.path.join(src_dir, f), os.path.join(plugin_dir, f))
            snip_dir = os.path.join(vpath, ".obsidian", "snippets")
            os.makedirs(snip_dir, exist_ok=True)
            src_snip = os.path.expanduser("'"$SCRIPT_DIR"'/config/obsidian/snippets")
            if os.path.isdir(src_snip):
                for f in os.listdir(src_snip):
                    shutil.copy2(os.path.join(src_snip, f), os.path.join(snip_dir, f))
            cp_path = os.path.join(vpath, ".obsidian", "community-plugins.json")
            cp_list = []
            if os.path.exists(cp_path):
                with open(cp_path) as cpf:
                    cp_list = json.load(cpf)
            if "codeblock-customizer" not in cp_list:
                cp_list.append("codeblock-customizer")
                with open(cp_path, "w") as cpf:
                    json.dump(cp_list, cpf, indent=2)
except Exception as e:
    print("Warning updating Obsidian vaults:", e)
' || true
fi

# 9. Omarchy shell shadow patch
OMARCHY_DIR="${OMARCHY_PATH:-$HOME/.local/share/omarchy}"
if [ -d "$OMARCHY_DIR/.git" ] && [ -f "$SCRIPT_DIR/patches/omarchy-shell-shadow.patch" ]; then
  echo "✨ Applying Omarchy shell popup drop shadows..."
  git -C "$OMARCHY_DIR" apply "$SCRIPT_DIR/patches/omarchy-shell-shadow.patch" 2>/dev/null || true
fi

# 10. Shell rc files
echo "🐚 Deploying shell profiles (.zshrc, .bashrc)..."
cp -a "$SCRIPT_DIR/shell/.zshrc" "$HOME/.zshrc"
cp -a "$SCRIPT_DIR/shell/.bashrc" "$HOME/.bashrc"

# 11. Set Catppuccin theme and custom background
echo "🎨 Applying Catppuccin theme and custom rainbow background..."
if command -v omarchy &>/dev/null; then
  omarchy theme set catppuccin || true
  if [ -f "$HOME/.config/omarchy/backgrounds/catppuccin/rainbow-oil-toned.webp" ]; then
    echo "🖼️  Setting custom rainbow oil slick background..."
    omarchy theme bg set "$HOME/.config/omarchy/backgrounds/catppuccin/rainbow-oil-toned.webp" || true
  fi
  if command -v omarchy-theme-bg-cache &>/dev/null; then
    omarchy theme bg cache 2>/dev/null || true
  fi
fi

# 12. Ensure Herdr integration and agent setup
if command -v herdr &>/dev/null; then
  echo "🤖 Ensuring Herdr Antigravity CLI integration..."
  herdr integration install antigravity-cli 2>/dev/null || true
  herdr server reload-config 2>/dev/null || true
fi

# 13. Reload Hyprland and Omarchy Shell
echo "🔄 Reloading Hyprland and restarting Omarchy Shell..."
if command -v hyprctl &>/dev/null; then
  hyprctl reload || true
fi

if command -v omarchy-restart-shell &>/dev/null; then
  omarchy-restart-shell || true
fi

echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "  ✅ Restoration complete!"
echo "  All your custom settings, adaptive bar, animations,"
echo "  and glass opacities are now active."
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
