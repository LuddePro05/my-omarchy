#!/usr/bin/env bash
# ==============================================================================
#  my-omarchy : One-step restoration and setup script
#  Restores all custom Hyprland, Omarchy shell, bar plugins, animations,
#  terminals, prompt, packages, VS Code extensions, mise toolchains, and
#  Catppuccin theme customizations on a new machine.
#
#  Usage:
#    ./install.sh [--yes] [--skip-packages] [--from-github [repo] | --bundle <path.tar.zst.gpg>]
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BACKUP_DIR="$HOME/.config/omarchy-backup-$(date +%Y%m%d_%H%M%S)"

AUTO_YES=false
SKIP_PACKAGES=false
BUNDLE_PATH=""
FROM_GITHUB=false
VAULT_REPO="LuddePro05/my-omarchy-vault"

while [[ $# -gt 0 ]]; do
  case "$1" in
    -y|--yes)
      AUTO_YES=true
      shift
      ;;
    --skip-packages)
      SKIP_PACKAGES=true
      shift
      ;;
    --from-github)
      FROM_GITHUB=true
      if [[ $# -ge 2 && "$2" != -* ]]; then
        VAULT_REPO="$2"
        shift 2
      else
        shift
      fi
      ;;
    --bundle)
      BUNDLE_PATH="${2:-}"
      if [[ -z "$BUNDLE_PATH" ]]; then
        echo "❌ --bundle requires a path to an encrypted .tar.zst.gpg file" >&2
        exit 1
      fi
      shift 2
      ;;
    -h|--help)
      echo "Usage: $0 [--yes] [--skip-packages] [--from-github [repo] | --bundle <file>]"
      echo "  --yes, -y             Non-interactive mode (keeps existing monitors.lua on new hardware)"
      echo "  --skip-packages       Skip Arch/AUR/Flatpak/mise/VS Code extension installation"
      echo "  --from-github [repo]  Download & restore encrypted private state from private GitHub Release"
      echo "                        (default: LuddePro05/my-omarchy-vault)"
      echo "  --bundle <file>       Restore private state from a local .tar.zst.gpg file"
      exit 0
      ;;
    *)
      echo "❌ Unknown argument: $1" >&2
      exit 1
      ;;
  esac
done

prompt_yes_no() {
  local question="$1"
  local default="${2:-y}"
  if [[ "$AUTO_YES" == true ]]; then
    [[ "$default" == "y" ]]
    return
  fi
  local suffix="[Y/n]"
  [[ "$default" == "n" ]] && suffix="[y/N]"
  local reply
  read -r -p "$question $suffix " reply || reply=""
  reply="${reply:-$default}"
  [[ "$reply" =~ ^[Yy]$ ]]
}

read_pkg_list() {
  local file="$1"
  grep -vE '^\s*(#|$)' "$file"
}

echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "  🚀 Restoring my-omarchy Customizations"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

# 1. Backup existing configs if they exist
echo "📦 Backing up existing configs to: $BACKUP_DIR"
mkdir -p "$BACKUP_DIR"

for item in hypr omarchy herdr alacritty kitty ghostty fontconfig gtk-4.0 fastfetch walker waybar chromium-flags.conf brave-flags.conf starship.toml Code Typora nvim git mise uwsm environment.d eza imv xournalpp mimeapps.list hyprland-mimeapps.list user-dirs.dirs autostart owe papersize xdg-terminals.list; do
  if [ -e "$HOME/.config/$item" ]; then
    cp -a "$HOME/.config/$item" "$BACKUP_DIR/"
  fi
done

[ -f "$HOME/.zshrc" ] && cp -a "$HOME/.zshrc" "$BACKUP_DIR/.zshrc"
[ -f "$HOME/.bashrc" ] && cp -a "$HOME/.bashrc" "$BACKUP_DIR/.bashrc"
[ -f "$HOME/GEMINI.md" ] && cp -a "$HOME/GEMINI.md" "$BACKUP_DIR/GEMINI.md"

# 2. Install Arch, AUR, and Flatpak packages (hardware-aware)
if [[ "$SKIP_PACKAGES" == false ]]; then
  if [ -f "$SCRIPT_DIR/packages/pacman-extra.txt" ] && prompt_yes_no "📦 Install extra Arch & Omarchy packages from packages/pacman-extra.txt?" "y"; then
    mapfile -t PACMAN_PKGS < <(read_pkg_list "$SCRIPT_DIR/packages/pacman-extra.txt")
    # Filter to packages available in configured sync repos so a missing repo pkg doesn't abort all
    AVAILABLE_PKGS=()
    MISSING_PKGS=()
    for pkg in "${PACMAN_PKGS[@]}"; do
      if pacman -Si "$pkg" &>/dev/null; then
        AVAILABLE_PKGS+=("$pkg")
      else
        MISSING_PKGS+=("$pkg")
      fi
    done
    if [[ ${#AVAILABLE_PKGS[@]} -gt 0 ]]; then
      echo "  - Installing ${#AVAILABLE_PKGS[@]} repo packages..."
      sudo pacman -S --needed --noconfirm "${AVAILABLE_PKGS[@]}" || true
    fi
    if [[ ${#MISSING_PKGS[@]} -gt 0 ]]; then
      echo "  ⚠️  Skipped unavailable repo packages: ${MISSING_PKGS[*]}"
    fi

    # Hardware-specific GPU drivers: only offer Intel media/Vulkan on Intel GPUs
    if command -v lspci &>/dev/null && lspci | grep -qiE 'VGA.*Intel|Display.*Intel|3D.*Intel'; then
      echo "  - Intel GPU detected; ensuring intel-media-driver and vulkan-intel..."
      sudo pacman -S --needed --noconfirm intel-media-driver vulkan-intel 2>/dev/null || true
    else
      echo "  - Non-Intel GPU detected; skipping intel-media-driver / vulkan-intel."
    fi
  fi

  if [ -f "$SCRIPT_DIR/packages/aur-extra.txt" ] && command -v yay &>/dev/null && prompt_yes_no "📦 Install AUR packages from packages/aur-extra.txt?" "y"; then
    mapfile -t AUR_PKGS < <(read_pkg_list "$SCRIPT_DIR/packages/aur-extra.txt")
    if [[ ${#AUR_PKGS[@]} -gt 0 ]]; then
      yay -S --needed --noconfirm "${AUR_PKGS[@]}" || true
    fi
  fi

  if [ -f "$SCRIPT_DIR/packages/flatpak.txt" ] && command -v flatpak &>/dev/null && prompt_yes_no "📦 Install Flatpak apps from packages/flatpak.txt?" "y"; then
    flatpak remote-add --if-not-exists --user flathub https://dl.flathub.org/repo/flathub.flatpakrepo 2>/dev/null || true
    while IFS= read -r app_id; do
      [[ -z "$app_id" || "$app_id" =~ ^# ]] && continue
      flatpak install -y --noninteractive flathub "$app_id" 2>/dev/null || flatpak install -y --user --noninteractive flathub "$app_id" || true
    done < "$SCRIPT_DIR/packages/flatpak.txt"
  fi
else
  echo "⏭️  Skipping package installation (--skip-packages)."
fi

# 3. Hardware-aware monitors.lua decision
PRESERVE_MONITORS=false
if [ -f "$HOME/.config/hypr/monitors.lua" ]; then
  if [[ "$AUTO_YES" == true ]]; then
    echo "🖥️  Preserving this machine's existing ~/.config/hypr/monitors.lua (--yes mode)."
    PRESERVE_MONITORS=true
  elif prompt_yes_no "🖥️  Keep this machine's existing ~/.config/hypr/monitors.lua (recommended on different hardware)?" "y"; then
    PRESERVE_MONITORS=true
  fi
fi

# 4. Deploy ~/.config items (Omarchy 4.6+ safe: skip legacy uwsm/waybar/walker/mimeapps/hypr/*.conf)
echo "📁 Deploying configurations into ~/.config..."
mkdir -p "$HOME/.config" "$HOME/.config/hypr" "$HOME/.config/omarchy/backgrounds" "$HOME/.config/omarchy/branding" "$HOME/.config/omarchy/plugins"

for item in alacritty autostart btop Code eza fastfetch fontconfig foot ghostty git gtk-4.0 herdr imv kitty mise nvim obsidian owe papersize starship-powerline-dir.c starship.toml Typora user-dirs.dirs xournalpp environment.d chromium-flags.conf brave-flags.conf; do
  if [ -e "$SCRIPT_DIR/config/$item" ]; then
    cp -a "$SCRIPT_DIR/config/$item" "$HOME/.config/"
  fi
done

# Deploy modern Hyprland Lua configs + hyprsunset.conf + xdph.conf
for hf in hyprland.lua bindings.lua looknfeel.lua input.lua autostart.lua monitors.lua scrolloverview.lua hyprsunset.conf xdph.conf; do
  [ -f "$SCRIPT_DIR/config/hypr/$hf" ] && cp -a "$SCRIPT_DIR/config/hypr/$hf" "$HOME/.config/hypr/$hf"
done

# Deploy Omarchy branding, backgrounds, shell.toml, and ludde.* plugins (preserving existing plugins like superwhisper-panel)
[ -d "$SCRIPT_DIR/config/omarchy/backgrounds" ] && cp -a "$SCRIPT_DIR/config/omarchy/backgrounds/." "$HOME/.config/omarchy/backgrounds/"
[ -d "$SCRIPT_DIR/config/omarchy/branding" ] && cp -a "$SCRIPT_DIR/config/omarchy/branding/." "$HOME/.config/omarchy/branding/"
[ -f "$SCRIPT_DIR/config/omarchy/shell.toml" ] && cp -a "$SCRIPT_DIR/config/omarchy/shell.toml" "$HOME/.config/omarchy/shell.toml"
for lp in "$SCRIPT_DIR"/config/omarchy/plugins/ludde.*; do
  [ -d "$lp" ] && cp -a "$lp" "$HOME/.config/omarchy/plugins/"
done
if [ -f "$SCRIPT_DIR/config/omarchy/shell.json" ]; then
  if [ -f "$HOME/.config/omarchy/shell.json" ]; then
    python3 - "$SCRIPT_DIR/config/omarchy/shell.json" "$HOME/.config/omarchy/shell.json" <<'PYEOF'
import json, sys
repo_p, cur_p = sys.argv[1], sys.argv[2]
merged = json.load(open(repo_p))
cur = json.load(open(cur_p))
if "dock" in cur and "dock" not in merged:
    merged["dock"] = cur["dock"]
tray = merged.setdefault("bar", {}).setdefault("layout", {}).setdefault("tray", [])
for item in cur.get("bar", {}).get("layout", {}).get("tray", []):
    if not any(x.get("id") == item.get("id") for x in tray):
        tray.append(item)
with open(cur_p, "w") as f:
    json.dump(merged, f, indent=2)
    f.write("\n")
PYEOF
  else
    cp -a "$SCRIPT_DIR/config/omarchy/shell.json" "$HOME/.config/omarchy/shell.json"
  fi
fi
if [ -f "$SCRIPT_DIR/config/omarchy/hooks/theme-set.d/20-firefox-theme" ] && command -v omarchy &>/dev/null; then
  omarchy hook install theme-set "$SCRIPT_DIR/config/omarchy/hooks/theme-set.d/20-firefox-theme" || true
fi

if [[ "$PRESERVE_MONITORS" == true && -f "$BACKUP_DIR/hypr/monitors.lua" ]]; then
  cp -a "$BACKUP_DIR/hypr/monitors.lua" "$HOME/.config/hypr/monitors.lua"
fi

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

# Deploy Antigravity / Gemini non-secret configs and ~/GEMINI.md
if [ -f "$SCRIPT_DIR/AGENTS.md" ]; then
  sed "s|in this repository (\`git@github.com:LuddePro05/my-omarchy.git\`, branch \`main\`)|at \`$HOME/Work/my-omarchy\` (\`git@github.com:LuddePro05/my-omarchy.git\`, branch \`main\`)|g; s|review this repository|review \`$HOME/Work/my-omarchy\`|g; s|mirror those changes here|mirror those changes into \`$HOME/Work/my-omarchy/\`|g" \
    "$SCRIPT_DIR/AGENTS.md" > "$HOME/GEMINI.md"
fi

if [ -d "$SCRIPT_DIR/gemini" ]; then
  mkdir -p "$HOME/.gemini/config/hooks" "$HOME/.gemini/antigravity-cli"
  [ -f "$SCRIPT_DIR/gemini/config/hooks.json" ] && cp -a "$SCRIPT_DIR/gemini/config/hooks.json" "$HOME/.gemini/config/hooks.json"
  [ -f "$SCRIPT_DIR/gemini/config/hooks/herdr-agent-state.sh" ] && cp -a "$SCRIPT_DIR/gemini/config/hooks/herdr-agent-state.sh" "$HOME/.gemini/config/hooks/herdr-agent-state.sh"
  [ -f "$SCRIPT_DIR/gemini/config/mcp_config.json" ] && cp -a "$SCRIPT_DIR/gemini/config/mcp_config.json" "$HOME/.gemini/config/mcp_config.json"
  [ -f "$SCRIPT_DIR/gemini/antigravity-cli/settings.json" ] && cp -a "$SCRIPT_DIR/gemini/antigravity-cli/settings.json" "$HOME/.gemini/antigravity-cli/settings.json"
fi

# Fix any hardcoded home paths for the new user's username
for path_file in \
  "$HOME/.config/chromium-flags.conf" \
  "$HOME/.config/brave-flags.conf" \
  "$HOME/.config/gtk-4.0/gtk.css" \
  "$HOME/.config/herdr/config.toml" \
  "$HOME/.gemini/config/hooks.json" \
  "$HOME/.gemini/config/mcp_config.json" \
  "$HOME/.gemini/antigravity-cli/settings.json"; do
  if [ -f "$path_file" ]; then
    sed -i "s|/home/[^/\"',[:space:]]*|$HOME|g" "$path_file"
  fi
done

# 5. Ensure executable permissions on scripts & hooks
echo "🔧 Setting executable permissions on scripts and hooks..."
chmod +x "$HOME/.config/herdr/shell" 2>/dev/null || true
chmod +x "$HOME/.gemini/config/hooks/herdr-agent-state.sh" 2>/dev/null || true
chmod +x "$HOME/.config/omarchy/plugins/ludde.bar/sample-window-color" 2>/dev/null || true
chmod +x "$HOME/.config/omarchy/plugins/ludde.bar/sample-window-color.py" 2>/dev/null || true
chmod +x "$HOME/.config/omarchy/plugins/ludde.bar/hypr-events" 2>/dev/null || true
chmod +x "$HOME/.config/omarchy/plugins/ludde.bar/hypr-events.py" 2>/dev/null || true
if [ -d "$HOME/.config/omarchy/hooks" ]; then
  find "$HOME/.config/omarchy/hooks" -type f -name "*.hook" -exec chmod +x {} + 2>/dev/null || true
  find "$HOME/.config/omarchy/hooks" -type f -name "*-sync" -exec chmod +x {} + 2>/dev/null || true
  find "$HOME/.config/omarchy/hooks/theme-set.d" -type f -exec chmod +x {} + 2>/dev/null || true
fi

# 6. Clone third-party Omarchy shell plugins if missing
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

# 7. Clone zsh fzf-tab plugin if missing
if [ ! -d "$HOME/.zsh/fzf-tab" ]; then
  echo "  - Cloning zsh fzf-tab plugin..."
  mkdir -p "$HOME/.zsh"
  git clone https://github.com/Aloxaf/fzf-tab "$HOME/.zsh/fzf-tab"
fi

# 8. Build native C helpers if gcc is available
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

# 9. VS Code extensions & cursor trail setup
if [[ "$SKIP_PACKAGES" == false ]] && command -v code &>/dev/null && [ -f "$SCRIPT_DIR/packages/vscode-extensions.txt" ]; then
  if prompt_yes_no "🧩 Install VS Code extensions from packages/vscode-extensions.txt?" "y"; then
    echo "🧩 Installing VS Code extensions..."
    while IFS= read -r ext; do
      [[ -z "$ext" || "$ext" =~ ^# ]] && continue
      code --install-extension "$ext" --force >/dev/null 2>&1 || echo "  ⚠️  Failed to install $ext"
    done < "$SCRIPT_DIR/packages/vscode-extensions.txt"
  fi
fi

if [ -d "/usr/share/code" ]; then
  echo "✨ Deploying VS Code cursor trail..."
  python3 "$SCRIPT_DIR/config/Code/install-cursor-trail.py" || true
fi

# 10. Install mise toolchains (antigravity-cli, go, java, node)
if [[ "$SKIP_PACKAGES" == false ]] && command -v mise &>/dev/null; then
  echo "🛠️  Installing mise toolchains from ~/.config/mise/config.toml..."
  mise install || true
fi

# 11. Obsidian Codeblock Customizer deployment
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

# 12. Omarchy shell shadow patch
OMARCHY_DIR="${OMARCHY_PATH:-$HOME/.local/share/omarchy}"
if [ -d "$OMARCHY_DIR/.git" ] && [ -f "$SCRIPT_DIR/patches/omarchy-shell-shadow.patch" ]; then
  echo "✨ Applying Omarchy shell popup drop shadows..."
  git -C "$OMARCHY_DIR" apply "$SCRIPT_DIR/patches/omarchy-shell-shadow.patch" 2>/dev/null || true
fi

# 13. Shell rc files & default login shell (zsh)
echo "🐚 Deploying shell profiles (.zshrc, .bashrc)..."
cp -a "$SCRIPT_DIR/shell/.zshrc" "$HOME/.zshrc"
cp -a "$SCRIPT_DIR/shell/.bashrc" "$HOME/.bashrc"

if command -v zsh &>/dev/null; then
  ZSH_PATH="$(command -v zsh)"
  CURRENT_SHELL="$(getent passwd "$USER" | cut -d: -f7)"
  if [[ "$CURRENT_SHELL" != "$ZSH_PATH" ]] && prompt_yes_no "🐚 Set default login shell to $ZSH_PATH?" "y"; then
    chsh -s "$ZSH_PATH" || true
  fi
fi

# 14. Set Catppuccin theme, background, fonts, icons, and default apps
echo "🎨 Applying Omarchy theme, font, icons, and defaults..."
if command -v omarchy &>/dev/null; then
  omarchy theme set catppuccin || true
  if [ -f "$HOME/.config/omarchy/backgrounds/catppuccin/rainbow-oil-toned.webp" ]; then
    echo "🖼️  Setting custom rainbow oil slick background..."
    omarchy theme bg set "$HOME/.config/omarchy/backgrounds/catppuccin/rainbow-oil-toned.webp" || true
  fi
  if command -v omarchy-theme-bg-cache &>/dev/null; then
    omarchy theme bg cache 2>/dev/null || true
  fi
  omarchy font set "JetBrainsMono Nerd Font" 2>/dev/null || true
  omarchy icons set Papercraft 2>/dev/null || true
  if command -v firefox &>/dev/null; then
    omarchy default browser firefox 2>/dev/null || true
  fi
  if command -v kitty &>/dev/null; then
    omarchy default terminal kitty 2>/dev/null || true
  fi
  if command -v nvim &>/dev/null; then
    omarchy default editor nvim 2>/dev/null || true
  fi
fi

# 15. Ensure Herdr integration and agent setup
if command -v herdr &>/dev/null; then
  echo "🤖 Ensuring Herdr Antigravity CLI integration..."
  herdr integration install antigravity-cli 2>/dev/null || true
  herdr server reload-config 2>/dev/null || true
fi

# 16. Optional private migration bundle restore (eduroam, Herdr memory, Antigravity, browsers, SSH/GPG)
if [[ "$FROM_GITHUB" == true ]]; then
  echo "☁️  Downloading and restoring private migration bundle from GitHub ($VAULT_REPO)..."
  "$SCRIPT_DIR/scripts/import-private-bundle.sh" --from-github "$VAULT_REPO"
elif [[ -n "$BUNDLE_PATH" ]]; then
  echo "🔐 Restoring private migration bundle: $BUNDLE_PATH"
  "$SCRIPT_DIR/scripts/import-private-bundle.sh" "$BUNDLE_PATH"
fi

# 17. Reload Hyprland and Omarchy Shell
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
echo "  All your custom settings, packages, adaptive bar, animations,"
echo "  and glass opacities are now active."
if [[ "$FROM_GITHUB" == false && -z "$BUNDLE_PATH" ]]; then
  echo "  💡 To also restore private state (eduroam, Herdr/Antigravity memory,"
  echo "     browser profiles, SSH/GPG), run:"
  echo "     ./scripts/import-private-bundle.sh --from-github"
fi
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
