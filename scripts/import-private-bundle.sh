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
#    ./scripts/import-private-bundle.sh --from-github [owner/repo]
# ==============================================================================

set -euo pipefail

DEFAULT_VAULT_REPO="LuddePro05/my-omarchy-vault"
FROM_GITHUB=false
VAULT_REPO="$DEFAULT_VAULT_REPO"
BUNDLE_FILE=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --from-github)
      FROM_GITHUB=true
      if [[ $# -ge 2 && "$2" != -* ]]; then
        VAULT_REPO="$2"
        shift 2
      else
        shift
      fi
      ;;
    -h|--help)
      echo "Usage: $0 <path.tar.zst.gpg> | --from-github [owner/repo]"
      echo "  --from-github [repo]  Download encrypted bundle from private GitHub Release"
      echo "                        (default repo: $DEFAULT_VAULT_REPO)"
      exit 0
      ;;
    *)
      BUNDLE_FILE="$1"
      shift
      ;;
  esac
done

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
STAGE_BASE="${XDG_CACHE_HOME:-$HOME/.cache}"
mkdir -p "$STAGE_BASE"
STAGING="$(mktemp -d "$STAGE_BASE/omarchy-bundle-restore.XXXXXX")"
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

if [[ "$FROM_GITHUB" == true ]]; then
  if ! command -v gh &>/dev/null; then
    echo "📦 Installing GitHub CLI (github-cli)..."
    sudo pacman -S --needed --noconfirm github-cli
  fi
  if ! gh auth status &>/dev/null; then
    echo "🔐 Please log in to GitHub CLI to access your private vault ($VAULT_REPO):"
    gh auth login
  fi

  DL_DIR="$STAGING/download"
  mkdir -p "$DL_DIR"
  echo "☁️  Downloading encrypted bundle from GitHub Release ($VAULT_REPO @ latest)..."
  gh release download latest --repo "$VAULT_REPO" --dir "$DL_DIR"

  if [ -f "$DL_DIR/SHA256SUMS" ]; then
    echo "🔍 Verifying SHA256 checksums..."
    (cd "$DL_DIR" && sha256sum -c SHA256SUMS)
  fi

  if [ -f "$DL_DIR/omarchy-private-bundle.tar.zst.gpg" ]; then
    BUNDLE_FILE="$DL_DIR/omarchy-private-bundle.tar.zst.gpg"
  elif compgen -G "$DL_DIR/omarchy-private-bundle.tar.zst.gpg.part-*" >/dev/null; then
    echo "🧩 Reassembling split bundle parts..."
    cat "$DL_DIR"/omarchy-private-bundle.tar.zst.gpg.part-* > "$DL_DIR/omarchy-private-bundle.tar.zst.gpg"
    BUNDLE_FILE="$DL_DIR/omarchy-private-bundle.tar.zst.gpg"
  else
    echo "❌ No encrypted bundle asset found in $VAULT_REPO release 'latest'." >&2
    exit 1
  fi
elif [[ -z "$BUNDLE_FILE" || ! -f "$BUNDLE_FILE" ]]; then
  echo "Usage: $0 <path-to-omarchy-private-bundle.tar.zst.gpg> | --from-github [owner/repo]" >&2
  exit 1
fi

echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "  🔓 Decrypting & Restoring Omarchy Private Bundle"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

if pgrep -x firefox >/dev/null 2>&1 || pgrep -x chromium >/dev/null 2>&1; then
  echo "⚠️  Firefox or Chromium is currently running."
  echo "    Close browsers before restoring profiles for best results."
fi

EXTRACT_DIR="$STAGING/extracted"
mkdir -p "$EXTRACT_DIR"

GPG_ARGS=(--decrypt "$BUNDLE_FILE")
if [[ -n "${BUNDLE_PASSPHRASE:-}" ]]; then
  GPG_ARGS=(--batch --yes --passphrase-fd 3 "${GPG_ARGS[@]}")
  gpg "${GPG_ARGS[@]}" 3<<<"$BUNDLE_PASSPHRASE" | zstd -d | tar -C "$EXTRACT_DIR" -xf -
else
  gpg "${GPG_ARGS[@]}" | zstd -d | tar -C "$EXTRACT_DIR" -xf -
fi

SRC_HOME="$HOME"
if [ -f "$EXTRACT_DIR/manifest.env" ]; then
  # shellcheck disable=SC1091
  source "$EXTRACT_DIR/manifest.env"
  echo "📋 Bundle from ${SRC_USER:-unknown}@${SRC_HOST:-unknown} (${CREATED_AT:-unknown})"
fi

# 1. Restore ~/.ssh with strict permissions
if [ -d "$EXTRACT_DIR/home/.ssh" ]; then
  echo "🔑 Restoring ~/.ssh..."
  mkdir -p "$HOME/.ssh"
  cp -a "$EXTRACT_DIR/home/.ssh/." "$HOME/.ssh/"
  chmod 0700 "$HOME/.ssh"
  find "$HOME/.ssh" -type f -exec chmod 0600 {} +
  find "$HOME/.ssh" -type f \( -name "*.pub" -o -name "known_hosts*" -o -name "config" \) -exec chmod 0644 {} +
fi

# 2. Restore ~/.gnupg with strict permissions
if [ -d "$EXTRACT_DIR/home/.gnupg" ]; then
  echo "🔑 Restoring ~/.gnupg..."
  mkdir -p "$HOME/.gnupg"
  cp -a "$EXTRACT_DIR/home/.gnupg/." "$HOME/.gnupg/"
  chmod 0700 "$HOME/.gnupg"
  find "$HOME/.gnupg" -type f -exec chmod 0600 {} +
  find "$HOME/.gnupg" -type d -exec chmod 0700 {} +
fi

# 3. Restore Herdr session memory
if [ -d "$EXTRACT_DIR/home/.config/herdr" ]; then
  echo "🧠 Restoring Herdr session memory..."
  mkdir -p "$HOME/.config/herdr"
  cp -a "$EXTRACT_DIR/home/.config/herdr/." "$HOME/.config/herdr/"
  if [[ "$SRC_HOME" != "$HOME" && -f "$HOME/.config/herdr/session.json" ]]; then
    sed -i "s|$SRC_HOME|$HOME|g" "$HOME/.config/herdr/session.json"
  fi
fi
if [ -d "$EXTRACT_DIR/home/.local/state/herdr" ]; then
  mkdir -p "$HOME/.local/state/herdr"
  cp -a "$EXTRACT_DIR/home/.local/state/herdr/." "$HOME/.local/state/herdr/"
fi

# 4. Restore Antigravity CLI conversation memory & brain (safe merge for live sessions & Omarchy 4.6)
if [ -d "$EXTRACT_DIR/home/.gemini" ]; then
  echo "🤖 Restoring Antigravity CLI memory & conversations (merging safely)..."
  mkdir -p "$HOME/.gemini/antigravity-cli" "$HOME/.gemini/config"

  # Restore ~/.gemini/history without clobbering newer files
  if [ -d "$EXTRACT_DIR/home/.gemini/history" ]; then
    mkdir -p "$HOME/.gemini/history"
    cp -an "$EXTRACT_DIR/home/.gemini/history/." "$HOME/.gemini/history/"
  fi

  # Restore ~/.gemini/config selectively (preserve Omarchy's built-in skills, AGENTS.md symlink, and config.json)
  if [ -d "$EXTRACT_DIR/home/.gemini/config" ]; then
    for cfg_item in hooks hooks.json mcp_config.json projects; do
      if [ -e "$EXTRACT_DIR/home/.gemini/config/$cfg_item" ]; then
        cp -an "$EXTRACT_DIR/home/.gemini/config/$cfg_item" "$HOME/.gemini/config/"
      fi
    done
  fi

  # Restore ~/.gemini/projects.json (merge if already present)
  if [ -f "$EXTRACT_DIR/home/.gemini/projects.json" ]; then
    if [ -f "$HOME/.gemini/projects.json" ]; then
      python3 - "$EXTRACT_DIR/home/.gemini/projects.json" "$HOME/.gemini/projects.json" <<'PYEOF'
import json, sys
src_p, dst_p = sys.argv[1], sys.argv[2]
try:
    src = json.load(open(src_p))
    dst = json.load(open(dst_p))
    if isinstance(src, dict) and isinstance(dst, dict):
        merged = dict(src)
        merged.update(dst)
        json.dump(merged, open(dst_p, "w"), indent=2)
except Exception:
    pass
PYEOF
    else
      cp -a "$EXTRACT_DIR/home/.gemini/projects.json" "$HOME/.gemini/projects.json"
    fi
  fi

  # Merge Antigravity CLI directories without overwriting live session files
  if [ -d "$EXTRACT_DIR/home/.gemini/antigravity-cli" ]; then
    for sub in annotations brain conversations implicit mcp media_cas presence; do
      if [ -d "$EXTRACT_DIR/home/.gemini/antigravity-cli/$sub" ]; then
        mkdir -p "$HOME/.gemini/antigravity-cli/$sub"
        cp -an "$EXTRACT_DIR/home/.gemini/antigravity-cli/$sub/." "$HOME/.gemini/antigravity-cli/$sub/"
      fi
    done

    # Restore OAuth token and state files if not already present (or copy OAuth token if missing)
    for f in antigravity-oauth-token jetbox_summaries_proto.pb jetski_state.pbtxt installation_id; do
      if [ -f "$EXTRACT_DIR/home/.gemini/antigravity-cli/$f" ] && [ ! -f "$HOME/.gemini/antigravity-cli/$f" ]; then
        cp -a "$EXTRACT_DIR/home/.gemini/antigravity-cli/$f" "$HOME/.gemini/antigravity-cli/$f"
      fi
    done

    # Merge history.jsonl
    if [ -f "$EXTRACT_DIR/home/.gemini/antigravity-cli/history.jsonl" ]; then
      if [ -f "$HOME/.gemini/antigravity-cli/history.jsonl" ]; then
        python3 - "$EXTRACT_DIR/home/.gemini/antigravity-cli/history.jsonl" "$HOME/.gemini/antigravity-cli/history.jsonl" <<'PYEOF'
import sys
src_p, dst_p = sys.argv[1], sys.argv[2]
seen = set()
merged = []
for p in (src_p, dst_p):
    with open(p, "r", encoding="utf-8", errors="ignore") as f:
        for line in f:
            if line not in seen:
                seen.add(line)
                merged.append(line)
with open(dst_p, "w", encoding="utf-8") as f:
    f.writelines(merged)
PYEOF
      else
        cp -a "$EXTRACT_DIR/home/.gemini/antigravity-cli/history.jsonl" "$HOME/.gemini/antigravity-cli/history.jsonl"
      fi
    fi

    # Merge conversation_summaries.db safely across schema versions
    if [ -f "$EXTRACT_DIR/home/.gemini/antigravity-cli/conversation_summaries.db" ]; then
      if [ -f "$HOME/.gemini/antigravity-cli/conversation_summaries.db" ]; then
        python3 - "$EXTRACT_DIR/home/.gemini/antigravity-cli/conversation_summaries.db" "$HOME/.gemini/antigravity-cli/conversation_summaries.db" <<'PYEOF'
import sqlite3, sys
src_db, dst_db = sys.argv[1], sys.argv[2]
con = sqlite3.connect(dst_db, timeout=30)
try:
    con.execute("ATTACH DATABASE ? AS src", (src_db,))
    for tbl in ("conversation_summaries", "conversation_parents"):
        dst_cols = [r[1] for r in con.execute(f"PRAGMA main.table_info({tbl})")]
        src_cols = [r[1] for r in con.execute(f"PRAGMA src.table_info({tbl})")]
        common = [c for c in src_cols if c in dst_cols]
        if common:
            col_list = ", ".join(f"`{c}`" for c in common)
            con.execute(f"INSERT OR IGNORE INTO main.{tbl} ({col_list}) SELECT {col_list} FROM src.{tbl}")
    con.commit()
finally:
    con.close()
PYEOF
      else
        cp -a "$EXTRACT_DIR/home/.gemini/antigravity-cli/conversation_summaries.db" "$HOME/.gemini/antigravity-cli/conversation_summaries.db"
      fi
    fi
  fi

  if [[ "$SRC_HOME" != "$HOME" ]]; then
    for jf in "$HOME/.gemini/config/hooks.json" "$HOME/.gemini/config/mcp_config.json" "$HOME/.gemini/antigravity-cli/settings.json" "$HOME/.gemini/projects.json"; do
      [ -f "$jf" ] && sed -i "s|$SRC_HOME|$HOME|g" "$jf"
    done
  fi
fi

# 5. Restore Omasend, AirPodsTrayApp, and local helper binaries
if [ -d "$EXTRACT_DIR/home/.config/omasend" ]; then
  echo "📱 Restoring Omasend config..."
  mkdir -p "$HOME/.config/omasend"
  cp -a "$EXTRACT_DIR/home/.config/omasend/." "$HOME/.config/omasend/"
  chmod 0600 "$HOME/.config/omasend/config.json" 2>/dev/null || true
  if [[ "$SRC_HOME" != "$HOME" && -f "$HOME/.config/omasend/config.json" ]]; then
    sed -i "s|$SRC_HOME|$HOME|g" "$HOME/.config/omasend/config.json"
  fi
fi

if [ -d "$EXTRACT_DIR/home/.config/AirPodsTrayApp" ]; then
  mkdir -p "$HOME/.config/AirPodsTrayApp"
  cp -a "$EXTRACT_DIR/home/.config/AirPodsTrayApp/." "$HOME/.config/AirPodsTrayApp/"
fi

if [ -d "$EXTRACT_DIR/home/.local/bin" ]; then
  mkdir -p "$HOME/.local/bin"
  cp -a "$EXTRACT_DIR/home/.local/bin/." "$HOME/.local/bin/" 2>/dev/null || true
  chmod +x "$HOME/.local/bin/"* 2>/dev/null || true
fi

if [ -f "$EXTRACT_DIR/home/.local/share/systemd/user/librepods.service" ]; then
  mkdir -p "$HOME/.local/share/systemd/user"
  cp -a "$EXTRACT_DIR/home/.local/share/systemd/user/librepods.service" "$HOME/.local/share/systemd/user/"
  systemctl --user daemon-reload 2>/dev/null || true
  systemctl --user enable --now librepods.service 2>/dev/null || true
fi

# 6. Restore browser profiles (Firefox & Chromium)
if [ -d "$EXTRACT_DIR/home/.config/mozilla" ]; then
  echo "🦊 Restoring Firefox profiles..."
  mkdir -p "$HOME/.config/mozilla"
  cp -a "$EXTRACT_DIR/home/.config/mozilla/." "$HOME/.config/mozilla/"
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

if [ -d "$EXTRACT_DIR/home/.config/chromium" ]; then
  echo "🌐 Restoring Chromium profiles..."
  mkdir -p "$HOME/.config/chromium"
  cp -a "$EXTRACT_DIR/home/.config/chromium/." "$HOME/.config/chromium/"
fi

# 7. Restore NetworkManager connections (eduroam, Wi-Fi), iwd, and custom CA anchors
NM_FILES="$(find "$EXTRACT_DIR/system/nm-connections" -maxdepth 1 -type f 2>/dev/null | wc -l)"
IWD_FILES="$(find "$EXTRACT_DIR/system/iwd" -maxdepth 1 -type f 2>/dev/null | wc -l)"
CA_FILES="$(find "$EXTRACT_DIR/system/ca-anchors" -maxdepth 1 -type f 2>/dev/null | wc -l)"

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
    sudo bash "$IMPORT_HELPER" "$EXTRACT_DIR/system"
  elif command -v pkexec &>/dev/null; then
    cmd=(bash "$IMPORT_HELPER" "$EXTRACT_DIR/system")
    if command -v omarchy-shell &>/dev/null; then
      omarchy-shell -q omarchy.polkit expect "${cmd[*]}" "Restore eduroam, Wi-Fi profiles, and CA certificates" || true
    fi
    pkexec "${cmd[@]}"
  else
    echo "⚠️  Could not elevate privileges; copy $EXTRACT_DIR/system manually as root."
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
