#!/usr/bin/env bash
# ==============================================================================
#  import-private-bundle.sh
#  Decrypts and restores an encrypted bundle created by export-private-bundle.sh
#  onto a new Omarchy machine:
#    - NetworkManager connections (eduroam, Wi-Fi), iwd profiles, CA anchors
#    - Herdr workspace/tab/pane session memory
#    - Antigravity CLI conversation memory & brain
#    - Firefox & Chromium profiles (+ re-applies frosted glass Firefox CSS)
#    - SSH keys, GPG keyring, Omasend cert/key, AirPodsTrayApp & helper binaries
#
#  Usage:
#    ./scripts/import-private-bundle.sh <omarchy-private-bundle.tar.zst.gpg>
# ==============================================================================

set -euo pipefail

BUNDLE_FILE="${1:-}"
if [[ -z "$BUNDLE_FILE" || ! -f "$BUNDLE_FILE" ]]; then
  echo "Usage: $0 <path-to-omarchy-private-bundle.tar.zst.gpg>" >&2
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
STAGING="$(mktemp -d --tmpdir omarchy-bundle-restore.XXXXXX)"
chmod 0700 "$STAGING"

cleanup() {
  rm -rf "$STAGING"
}
trap cleanup EXIT

for cmd in tar zstd gpg; do
  if ! command -v "$cmd" &>/dev/null; then
    echo "❌ Missing required tool: $cmd" >&2
    exit 1
  fi
done

echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "  🔓 Decrypting & Restoring Omarchy Private Bundle"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

if pgrep -x firefox >/dev/null 2>&1 || pgrep -x chromium >/dev/null 2>&1; then
  echo "⚠️  Firefox or Chromium is currently running."
  echo "    Close browsers before restoring profiles for best results."
fi

GPG_ARGS=(--decrypt "$BUNDLE_FILE")
if [[ -n "${BUNDLE_PASSPHRASE:-}" ]]; then
  GPG_ARGS=(--batch --yes --passphrase-fd 3 "${GPG_ARGS[@]}")
  gpg "${GPG_ARGS[@]}" 3<<<"$BUNDLE_PASSPHRASE" | zstd -d | tar -C "$STAGING" -xf -
else
  gpg "${GPG_ARGS[@]}" | zstd -d | tar -C "$STAGING" -xf -
fi

SRC_HOME="$HOME"
if [ -f "$STAGING/manifest.env" ]; then
  # shellcheck disable=SC1091
  source "$STAGING/manifest.env"
  echo "📋 Bundle from ${SRC_USER:-unknown}@${SRC_HOST:-unknown} (${CREATED_AT:-unknown})"
fi

# 1. Restore ~/.ssh with strict permissions
if [ -d "$STAGING/home/.ssh" ]; then
  echo "🔑 Restoring ~/.ssh..."
  mkdir -p "$HOME/.ssh"
  cp -a "$STAGING/home/.ssh/." "$HOME/.ssh/"
  chmod 0700 "$HOME/.ssh"
  find "$HOME/.ssh" -type f -exec chmod 0600 {} +
  find "$HOME/.ssh" -type f \( -name "*.pub" -o -name "known_hosts*" -o -name "config" \) -exec chmod 0644 {} +
fi

# 2. Restore ~/.gnupg with strict permissions
if [ -d "$STAGING/home/.gnupg" ]; then
  echo "🔑 Restoring ~/.gnupg..."
  mkdir -p "$HOME/.gnupg"
  cp -a "$STAGING/home/.gnupg/." "$HOME/.gnupg/"
  chmod 0700 "$HOME/.gnupg"
  find "$HOME/.gnupg" -type f -exec chmod 0600 {} +
  find "$HOME/.gnupg" -type d -exec chmod 0700 {} +
fi

# 3. Restore Herdr session memory
if [ -d "$STAGING/home/.config/herdr" ]; then
  echo "🧠 Restoring Herdr session memory..."
  mkdir -p "$HOME/.config/herdr"
  cp -a "$STAGING/home/.config/herdr/." "$HOME/.config/herdr/"
  if [[ "$SRC_HOME" != "$HOME" && -f "$HOME/.config/herdr/session.json" ]]; then
    sed -i "s|$SRC_HOME|$HOME|g" "$HOME/.config/herdr/session.json"
  fi
fi
if [ -d "$STAGING/home/.local/state/herdr" ]; then
  mkdir -p "$HOME/.local/state/herdr"
  cp -a "$STAGING/home/.local/state/herdr/." "$HOME/.local/state/herdr/"
fi

# 4. Restore Antigravity CLI conversation memory & brain
if [ -d "$STAGING/home/.gemini" ]; then
  echo "🤖 Restoring Antigravity CLI memory & conversations..."
  mkdir -p "$HOME/.gemini"
  cp -a "$STAGING/home/.gemini/." "$HOME/.gemini/"
  if [[ "$SRC_HOME" != "$HOME" ]]; then
    for jf in "$HOME/.gemini/config/hooks.json" "$HOME/.gemini/config/mcp_config.json" "$HOME/.gemini/antigravity-cli/settings.json" "$HOME/.gemini/projects.json"; do
      [ -f "$jf" ] && sed -i "s|$SRC_HOME|$HOME|g" "$jf"
    done
  fi
fi

# 5. Restore Omasend, AirPodsTrayApp, and local helper binaries
if [ -d "$STAGING/home/.config/omasend" ]; then
  echo "📱 Restoring Omasend config..."
  mkdir -p "$HOME/.config/omasend"
  cp -a "$STAGING/home/.config/omasend/." "$HOME/.config/omasend/"
  chmod 0600 "$HOME/.config/omasend/config.json" 2>/dev/null || true
  if [[ "$SRC_HOME" != "$HOME" && -f "$HOME/.config/omasend/config.json" ]]; then
    sed -i "s|$SRC_HOME|$HOME|g" "$HOME/.config/omasend/config.json"
  fi
fi

if [ -d "$STAGING/home/.config/AirPodsTrayApp" ]; then
  mkdir -p "$HOME/.config/AirPodsTrayApp"
  cp -a "$STAGING/home/.config/AirPodsTrayApp/." "$HOME/.config/AirPodsTrayApp/"
fi

if [ -d "$STAGING/home/.local/bin" ]; then
  mkdir -p "$HOME/.local/bin"
  cp -a "$STAGING/home/.local/bin/." "$HOME/.local/bin/" 2>/dev/null || true
  chmod +x "$HOME/.local/bin/"* 2>/dev/null || true
fi

if [ -f "$STAGING/home/.local/share/systemd/user/librepods.service" ]; then
  mkdir -p "$HOME/.local/share/systemd/user"
  cp -a "$STAGING/home/.local/share/systemd/user/librepods.service" "$HOME/.local/share/systemd/user/"
  systemctl --user daemon-reload 2>/dev/null || true
  systemctl --user enable --now librepods.service 2>/dev/null || true
fi

# 6. Restore browser profiles (Firefox & Chromium)
if [ -d "$STAGING/home/.config/mozilla" ]; then
  echo "🦊 Restoring Firefox profiles..."
  mkdir -p "$HOME/.config/mozilla"
  cp -a "$STAGING/home/.config/mozilla/." "$HOME/.config/mozilla/"
  # Re-apply frosted glass CSS in case repo has newer styles
  if [ -d "$REPO_DIR/extensions/firefox-frosted-glass" ]; then
    for ff_profile in "$HOME/.config/mozilla/firefox"/*/; do
      [ -f "${ff_profile}prefs.js" ] || [ -f "${ff_profile}times.json" ] || continue
      mkdir -p "${ff_profile}chrome"
      cp -a "$REPO_DIR/extensions/firefox-frosted-glass/user.js" "${ff_profile}user.js"
      cp -a "$REPO_DIR/extensions/firefox-frosted-glass/chrome/"* "${ff_profile}chrome/"
    done
  fi
fi

if [ -d "$STAGING/home/.config/chromium" ]; then
  echo "🌐 Restoring Chromium profiles..."
  mkdir -p "$HOME/.config/chromium"
  cp -a "$STAGING/home/.config/chromium/." "$HOME/.config/chromium/"
fi

# 7. Restore NetworkManager connections (eduroam, Wi-Fi), iwd, and custom CA anchors
NM_FILES="$(find "$STAGING/system/nm-connections" -maxdepth 1 -type f 2>/dev/null | wc -l)"
IWD_FILES="$(find "$STAGING/system/iwd" -maxdepth 1 -type f 2>/dev/null | wc -l)"
CA_FILES="$(find "$STAGING/system/ca-anchors" -maxdepth 1 -type f 2>/dev/null | wc -l)"

if [[ "$NM_FILES" -gt 0 || "$IWD_FILES" -gt 0 || "$CA_FILES" -gt 0 ]]; then
  echo "📡 Restoring NetworkManager profiles ($NM_FILES), iwd ($IWD_FILES), and CA anchors ($CA_FILES)..."
  IMPORT_HELPER="$STAGING/import-net.sh"
  cat > "$IMPORT_HELPER" <<'NETEOF'
#!/usr/bin/env bash
set -euo pipefail
SRC_DIR="$1"

if [ -d "$SRC_DIR/nm-connections" ] && [ -n "$(ls -A "$SRC_DIR/nm-connections" 2>/dev/null)" ]; then
  install -d -m 0700 -o root -g root /etc/NetworkManager/system-connections
  cp -a "$SRC_DIR/nm-connections/." /etc/NetworkManager/system-connections/
  chown root:root /etc/NetworkManager/system-connections/*
  chmod 0600 /etc/NetworkManager/system-connections/*
  if command -v nmcli &>/dev/null; then
    nmcli connection reload || true
  fi
fi

if [ -d "$SRC_DIR/iwd" ] && [ -n "$(ls -A "$SRC_DIR/iwd" 2>/dev/null)" ]; then
  install -d -m 0700 -o root -g root /var/lib/iwd
  cp -a "$SRC_DIR/iwd/." /var/lib/iwd/
  chown -R root:root /var/lib/iwd
  chmod 0600 /var/lib/iwd/* 2>/dev/null || true
fi

if [ -d "$SRC_DIR/ca-anchors" ] && [ -n "$(ls -A "$SRC_DIR/ca-anchors" 2>/dev/null)" ]; then
  install -d -m 0755 -o root -g root /etc/ca-certificates/trust-source/anchors
  cp -a "$SRC_DIR/ca-anchors/." /etc/ca-certificates/trust-source/anchors/
  chown root:root /etc/ca-certificates/trust-source/anchors/*
  chmod 0644 /etc/ca-certificates/trust-source/anchors/*
  if command -v trust &>/dev/null; then
    trust extract-compat || true
  fi
fi
NETEOF
  chmod 0700 "$IMPORT_HELPER"

  if [ -t 0 ] && command -v sudo &>/dev/null; then
    sudo bash "$IMPORT_HELPER" "$STAGING/system"
  elif command -v pkexec &>/dev/null; then
    cmd=(bash "$IMPORT_HELPER" "$STAGING/system")
    if command -v omarchy-shell &>/dev/null; then
      omarchy-shell -q omarchy.polkit expect "${cmd[*]}" "Restore eduroam, Wi-Fi profiles, and CA certificates" || true
    fi
    pkexec "${cmd[@]}"
  else
    echo "⚠️  Could not elevate privileges; copy $STAGING/system manually as root."
  fi
fi

# Reload Herdr if running
if command -v herdr &>/dev/null; then
  herdr integration install antigravity-cli 2>/dev/null || true
  herdr server reload-config 2>/dev/null || true
fi

echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "  ✅ Private bundle restored!"
echo "  Eduroam, Wi-Fi profiles, Herdr sessions, Antigravity memory,"
echo "  browser profiles, and SSH/GPG keys are ready."
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
