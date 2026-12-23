#!/usr/bin/env bash
# ==============================================================================
#  export-private-bundle.sh
#  Creates a GPG-encrypted (.tar.zst.gpg) archive containing private & large
#  machine state that MUST NOT be committed to the public my-omarchy Git repo:
#    - NetworkManager connections (eduroam + Wi-Fi profiles/credentials) & certs
#    - /var/lib/iwd profiles (if any exist) & custom system CA trust anchors
#    - Herdr workspace/tab/pane session memory (session.json + snapshots)
#    - Antigravity CLI conversation memory (~/.gemini/antigravity-cli)
#    - Firefox & Chromium browser profiles (excluding regenerable caches)
#    - SSH keys (~/.ssh) & GPG keyring (~/.gnupg)
#    - Omasend private cert/key (~/.config/omasend/config.json) & AirPodsTrayApp
#    - Custom local binaries/services (librepods, omasend-engine)
#
#  Usage:
#    ./scripts/export-private-bundle.sh [output-file.tar.zst.gpg]
# ==============================================================================

set -euo pipefail

OUT_FILE="${1:-$HOME/omarchy-private-bundle-$(date +%Y%m%d).tar.zst.gpg}"
STAGING="$(mktemp -d --tmpdir omarchy-bundle-stage.XXXXXX)"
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
echo "  🔐 Building Encrypted Omarchy Private Migration Bundle"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

# Record source user/home for path rewriting on target machine
cat > "$STAGING/manifest.env" <<EOF
SRC_USER="$USER"
SRC_HOME="$HOME"
CREATED_AT="$(date -Iseconds)"
SRC_HOST="$(hostname)"
EOF

mkdir -p "$STAGING/home" "$STAGING/system"

# 1. NetworkManager profiles (eduroam, Wi-Fi), iwd, and CA trust anchors (needs root)
echo "📡 Exporting NetworkManager connections (eduroam, Wi-Fi) & custom CA certs..."
mkdir -p "$STAGING/system/nm-connections" "$STAGING/system/iwd" "$STAGING/system/ca-anchors"
EXPORT_HELPER="$STAGING/export-net.sh"
cat > "$EXPORT_HELPER" <<'NETEOF'
#!/usr/bin/env bash
set -euo pipefail
TARGET_DIR="$1"
TARGET_UID="$2"
TARGET_GID="$3"

if [ -d /etc/NetworkManager/system-connections ]; then
  cp -a /etc/NetworkManager/system-connections/. "$TARGET_DIR/nm-connections/" 2>/dev/null || true
fi
if [ -d /var/lib/iwd ]; then
  cp -a /var/lib/iwd/. "$TARGET_DIR/iwd/" 2>/dev/null || true
fi
if [ -d /etc/ca-certificates/trust-source/anchors ]; then
  cp -a /etc/ca-certificates/trust-source/anchors/. "$TARGET_DIR/ca-anchors/" 2>/dev/null || true
fi
chown -R "${TARGET_UID}:${TARGET_GID}" "$TARGET_DIR"
chmod -R go-rwx "$TARGET_DIR"
NETEOF
chmod 0700 "$EXPORT_HELPER"

UID_NUM="$(id -u)"
GID_NUM="$(id -g)"

if [ -t 0 ] && command -v sudo &>/dev/null; then
  sudo bash "$EXPORT_HELPER" "$STAGING/system" "$UID_NUM" "$GID_NUM"
elif command -v pkexec &>/dev/null; then
  cmd=(bash "$EXPORT_HELPER" "$STAGING/system" "$UID_NUM" "$GID_NUM")
  if command -v omarchy-shell &>/dev/null; then
    omarchy-shell -q omarchy.polkit expect "${cmd[*]}" "Export eduroam and Wi-Fi profiles into encrypted migration bundle" || true
  fi
  pkexec "${cmd[@]}"
else
  echo "⚠️  Neither interactive sudo nor pkexec available; skipping /etc/NetworkManager export."
fi
rm -f "$EXPORT_HELPER"

NM_COUNT="$(find "$STAGING/system/nm-connections" -maxdepth 1 -type f 2>/dev/null | wc -l)"
IWD_COUNT="$(find "$STAGING/system/iwd" -maxdepth 1 -type f 2>/dev/null | wc -l)"
CA_COUNT="$(find "$STAGING/system/ca-anchors" -maxdepth 1 -type f 2>/dev/null | wc -l)"
echo "  ✓ NetworkManager profiles: $NM_COUNT | iwd files: $IWD_COUNT | CA anchors: $CA_COUNT"

# 2. Herdr session memory (workspaces, tabs, panes, agent session links)
echo "🧠 Exporting Herdr session memory..."
mkdir -p "$STAGING/home/.config/herdr" "$STAGING/home/.local/state"
[ -f "$HOME/.config/herdr/session.json" ] && cp -a "$HOME/.config/herdr/session.json" "$STAGING/home/.config/herdr/"
[ -d "$HOME/.config/herdr/session-snapshots" ] && cp -a "$HOME/.config/herdr/session-snapshots" "$STAGING/home/.config/herdr/"
[ -d "$HOME/.config/herdr/sessions" ] && cp -a "$HOME/.config/herdr/sessions" "$STAGING/home/.config/herdr/"
[ -d "$HOME/.local/state/herdr" ] && cp -a "$HOME/.local/state/herdr" "$STAGING/home/.local/state/"

# 3. Antigravity CLI conversation memory & brain
echo "🤖 Exporting Antigravity CLI memory (~/.gemini/antigravity-cli)..."
if [ -d "$HOME/.gemini" ]; then
  mkdir -p "$STAGING/home/.gemini/antigravity-cli"
  [ -f "$HOME/.gemini/projects.json" ] && cp -a "$HOME/.gemini/projects.json" "$STAGING/home/.gemini/"
  [ -d "$HOME/.gemini/history" ] && cp -a "$HOME/.gemini/history" "$STAGING/home/.gemini/"
  [ -d "$HOME/.gemini/config" ] && cp -a "$HOME/.gemini/config" "$STAGING/home/.gemini/"
  for item in annotations antigravity-oauth-token brain conversation_summaries.db conversations history.jsonl implicit installation_id jetbox_summaries_proto.pb jetski_state.pbtxt mcp media_cas presence settings.json; do
    if [ -e "$HOME/.gemini/antigravity-cli/$item" ]; then
      cp -a "$HOME/.gemini/antigravity-cli/$item" "$STAGING/home/.gemini/antigravity-cli/"
    fi
  done
fi

# 4. SSH & GPG keys
echo "🔑 Exporting ~/.ssh and ~/.gnupg..."
if [ -d "$HOME/.ssh" ]; then
  cp -a "$HOME/.ssh" "$STAGING/home/.ssh"
fi
if [ -d "$HOME/.gnupg" ]; then
  mkdir -p "$STAGING/home/.gnupg"
  tar -C "$HOME/.gnupg" \
    --exclude='S.*' --exclude='*.lock' --exclude='.gpg-v21-migrated' \
    -cf - . 2>/dev/null | tar -C "$STAGING/home/.gnupg" -xf -
fi

# 5. Omasend private cert/key, AirPodsTrayApp, and custom local helpers
echo "📱 Exporting Omasend, AirPodsTrayApp, and local helper binaries..."
if [ -d "$HOME/.config/omasend" ]; then
  cp -a "$HOME/.config/omasend" "$STAGING/home/.config/omasend"
fi
if [ -d "$HOME/.config/AirPodsTrayApp" ]; then
  cp -a "$HOME/.config/AirPodsTrayApp" "$STAGING/home/.config/AirPodsTrayApp"
fi
if [ -f "$HOME/.local/share/systemd/user/librepods.service" ]; then
  mkdir -p "$STAGING/home/.local/share/systemd/user"
  cp -a "$HOME/.local/share/systemd/user/librepods.service" "$STAGING/home/.local/share/systemd/user/"
fi
mkdir -p "$STAGING/home/.local/bin"
for bin in librepods librepods-ctl omasend-engine; do
  [ -f "$HOME/.local/bin/$bin" ] && cp -a "$HOME/.local/bin/$bin" "$STAGING/home/.local/bin/"
done

# 6. Browser profiles (Firefox & Chromium, excluding regenerable caches)
echo "🌐 Exporting Firefox & Chromium profiles (excluding regenerable caches)..."
if [ -d "$HOME/.config/mozilla" ]; then
  mkdir -p "$STAGING/home/.config/mozilla"
  tar -C "$HOME/.config/mozilla" \
    --exclude='Crash Reports' \
    --exclude='Pending Pings' \
    --exclude='minidumps' \
    --exclude='crashes' \
    --exclude='cache2' \
    --exclude='startupCache' \
    --exclude='.parentlock' \
    --exclude='lock' \
    -cf - . 2>/dev/null | tar -C "$STAGING/home/.config/mozilla" -xf -
fi

if [ -d "$HOME/.config/chromium" ]; then
  mkdir -p "$STAGING/home/.config/chromium"
  tar -C "$HOME/.config/chromium" \
    --exclude='Crash Reports' \
    --exclude='GrShaderCache' \
    --exclude='ShaderCache' \
    --exclude='GraphiteDawnCache' \
    --exclude='Cache' \
    --exclude='Code Cache' \
    --exclude='GPUCache' \
    --exclude='DawnGraphiteCache' \
    --exclude='DawnWebGPUCache' \
    --exclude='Service Worker/CacheStorage' \
    --exclude='Service Worker/ScriptCache' \
    --exclude='BrowserMetrics*' \
    --exclude='Singleton*' \
    --exclude='WasmTtsEngine' \
    --exclude='WidevineCdm' \
    --exclude='OnDeviceHeadSuggestModel' \
    --exclude='Safe Browsing' \
    --exclude='CertificateRevocation' \
    --exclude='component_crx_cache' \
    --exclude='extensions_crx_cache' \
    -cf - . 2>/dev/null | tar -C "$STAGING/home/.config/chromium" -xf -
fi

STAGING_SIZE="$(du -sh "$STAGING" | cut -f1)"
echo ""
echo "🗜️  Compressing ($STAGING_SIZE uncompressed) and encrypting with GPG AES-256..."
echo "    Output: $OUT_FILE"

GPG_ARGS=(--symmetric --cipher-algo AES256 --s2k-mode 3 --s2k-digest-algo SHA512 --s2k-count 65011712 --output "$OUT_FILE")
if [[ -n "${BUNDLE_PASSPHRASE:-}" ]]; then
  GPG_ARGS=(--batch --yes --passphrase-fd 3 "${GPG_ARGS[@]}")
  tar -C "$STAGING" -cf - . | zstd -T0 -6 | gpg "${GPG_ARGS[@]}" 3<<<"$BUNDLE_PASSPHRASE"
else
  tar -C "$STAGING" -cf - . | zstd -T0 -6 | gpg "${GPG_ARGS[@]}"
fi

chmod 0600 "$OUT_FILE"
FINAL_SIZE="$(du -sh "$OUT_FILE" | cut -f1)"
echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "  ✅ Encrypted bundle created: $OUT_FILE ($FINAL_SIZE)"
echo "  Transfer via USB / Omasend / LocalSend / scp to your new PC."
echo "  NEVER commit this file to a public GitHub repo!"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
