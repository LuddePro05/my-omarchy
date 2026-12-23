# 🤖 Agent Migration Guide — Restoring `my-omarchy` on a New Computer

This runbook is written for an AI coding agent (Antigravity / Claude / OpenCode / etc.) running on a **newly installed Omarchy Linux machine** to replicate Ludwig's full environment from this repository (`LuddePro05/my-omarchy`) and the private encrypted vault (`LuddePro05/my-omarchy-vault`).

---

## 🎯 Core Migration Principle: Prioritize Latest Omarchy Compatibility

> **CRITICAL:** Do **NOT** blindly force legacy configs, patches, or workarounds onto a newer Omarchy release.
>
> Always inspect the installed Omarchy version on this machine first (`omarchy version`, `omarchy commands`, and read-only `/usr/share/omarchy/`). **If the latest Omarchy release provides a cleaner, native, or improved way to achieve the same user preference, adopt the new Omarchy-native path instead of carrying over old hacks.**

Specifically, evaluate and modernize these areas during migration:
1. **Read the `omarchy` skill first** (`~/.agents/skills/omarchy/SKILL.md` and its topic guides `hyprland.md`, `shell.md`, `theming.md`, `apps.md`, `system.md`, `hooks.md`).
2. **Omarchy Shell & Custom Plugins (`ludde.bar`, `ludde.workspaces`, `ludde.clock`, `ludde.indicators`, `ludde.menu`, `ludde.notifications`, `ludde.osd`):**
   - Compare `/usr/share/omarchy/config/omarchy/shell.json` and `/usr/share/omarchy/shell/` against `config/omarchy/shell.json` and `config/omarchy/plugins/ludde.*`.
   - If the latest Omarchy shell changed QML APIs, theme token names, plugin manifests, or now natively supports floating pills, adaptive bar tinting, or popup drop shadows:
     - **Skip `patches/omarchy-shell-shadow.patch`** if native shadows exist or if `/usr/share/omarchy/` is packaged (NEVER modify `/usr/share/omarchy/`!).
     - Update the `ludde.*` QML plugins (or migrate to stock widgets + `omarchy bar` settings) so the user's desired visual aesthetic is preserved cleanly without QML errors.
   - Preserve the user's core visual design intent (see `AGENTS.md`):
     - 3-island borderless floating pill topbar (left: workspaces; center: clock, weather, updates, herdr, indicators; right: tray, volume, battery, network, bluetooth, power) with adaptive translucent tint and soft drop shadows.
     - Screensaver text `"EMSJO"` (`~/.config/omarchy/branding/screensaver.txt`), with topbar hidden while screensaver is active.
     - Catppuccin theme with custom rainbow oil-slick wallpaper (`rainbow-oil-toned.webp`), frosted glass rules for Firefox/Chromium/VS Code, `JetBrainsMono Nerd Font`, and `Papercraft` icon set.
3. **Hyprland Configs (`~/.config/hypr/*.lua`):**
   - Check whether the installed Omarchy uses `.lua` or updated Hyprland syntax/defaults under `/usr/share/omarchy/default/hypr/`.
   - **Adapt for this machine's hardware:** Keep the new machine's `~/.config/hypr/monitors.lua` (or configure for its actual displays via `omarchy hyprland monitor ...`). Do not force laptop-specific touchpad/DPI settings onto a desktop or vice versa if they conflict.
   - Always validate with `hyprctl reload && hyprctl configerrors` and fix any deprecated options or warnings!
4. **Hardware-Specific Packages:**
   - Only install `intel-media-driver` / `vulkan-intel` on Intel GPUs (already auto-checked in `install.sh`). On AMD/NVIDIA machines, rely on Omarchy's own GPU drivers.
   - Prefer `omarchy install ...`, `omarchy pkg add ...`, and `omarchy pkg aur add ...` when Omarchy offers curated installers (e.g., coding agents, browsers, terminals).
5. **Hooks, Services, and Integrations:**
   - Check whether Omarchy's latest release natively handles Firefox Wayland/theming, `herdr` integration, `owe`, `uwsm/env.d/`, or fingerprint/agent setup. If a hook in `config/omarchy/hooks/` is superseded by a built-in feature, prefer the built-in feature.
   - **Never edit anything under `/usr/share/omarchy/`** (read-only system files).

---

## 📋 Step-by-Step Migration Procedure

### Step 1: Pre-Flight Compatibility Check
Run read-only diagnostics on the target machine before touching configs:
```bash
omarchy version
omarchy-debug --no-sudo --print
hyprctl monitors all
lspci | grep -iE 'vga|3d|display'
gh auth status
```
Diff the target machine's stock `/usr/share/omarchy/config/omarchy/shell.json` and `/usr/share/omarchy/default/hypr/` against `config/omarchy/` and `config/hypr/` in this repo to spot any schema or API changes in the latest Omarchy release.

### Step 2: Restore Public Configs, Packages, Toolchains & Extensions
Ensure this repo is cloned at `~/Work/my-omarchy`:
```bash
git clone https://github.com/LuddePro05/my-omarchy.git ~/Work/my-omarchy
cd ~/Work/my-omarchy
```
- If the target Omarchy release is fully compatible with `install.sh`, run:
  ```bash
  ./install.sh
  ```
  (Or `./install.sh --skip-packages` first if you want to inspect/adapt configs before installing packages, or `./install.sh --yes` for non-interactive mode which automatically preserves the target machine's `monitors.lua`.)
- If you identified Omarchy release improvements in Step 1, apply the improved/native equivalents rather than letting legacy files overwrite newer defaults.
- Verify what `install.sh` covers:
  - Arch/Omarchy repo packages (`packages/pacman-extra.txt`), AUR packages (`packages/aur-extra.txt`), Flatpak apps (`packages/flatpak.txt`)
  - `mise` toolchains (`config/mise/config.toml`: `antigravity-cli`, `go`, `java`, `node`)
  - All 30 VS Code extensions (`packages/vscode-extensions.txt`) + cursor trail
  - `zsh` as default login shell + `fzf-tab` + `starship` + compiled C helpers (`starship-powerline-dir`, `sample-window-color`, `hypr-events`)
  - Third-party Omarchy plugins (`jankeesvw.herdr`, `omaplug`, `io.github.thisisgm.omapods`, `nosignal.omasend`)
  - Firefox frosted-glass CSS/user.js & Chromium Catppuccin theme extension
  - `~/GEMINI.md` and non-secret `~/.gemini/config/` files
  - Omarchy theme (`catppuccin`), background (`rainbow-oil-toned.webp`), font (`JetBrainsMono Nerd Font`), icons (`Papercraft`), default browser (`firefox`), default agent (`agy`)

### Step 3: Restore Private & Large State from the Encrypted GitHub Vault
All private credentials, Wi-Fi/eduroam profiles, Herdr sessions, Antigravity conversation memory, browser profiles, and SSH/GPG keys live in the **PRIVATE** GitHub repository **`LuddePro05/my-omarchy-vault`** as a GPG AES-256 encrypted Release asset (`latest`).

1. Make sure `gh` is authenticated (`gh auth status`; if not, ask the user to run `gh auth login`).
2. Ask the user to close Firefox and Chromium if open (for clean SQLite profile restoration).
3. Run the vault restore script:
   ```bash
   cd ~/Work/my-omarchy
   ./scripts/import-private-bundle.sh --from-github
   ```
   *(If invoked from an agent shell without a TTY, pass `</dev/null` so it uses GUI `pkexec` + `pinentry`, or ask the user to run it in their terminal for clean `sudo` + GPG passphrase prompts.)*
4. Let the user know **two prompts** will appear:
   - **GPG passphrase** — to decrypt `omarchy-private-bundle.tar.zst.gpg` (checksum-verified via `SHA256SUMS`).
   - **`sudo` / Polkit password** — to restore `/etc/NetworkManager/system-connections/` (`eduroam` + saved Wi-Fi profiles), `/var/lib/iwd/`, and `/etc/ca-certificates/trust-source/anchors/`, and reload NetworkManager (`nmcli connection reload`).

What the private bundle restores:
- **Networking & Eduroam:** `/etc/NetworkManager/system-connections/*` (with `root:root` `0600`), `/var/lib/iwd/*`, and any custom CA anchors + `trust extract-compat`.
- **Herdr memory:** `~/.config/herdr/session.json`, `session-snapshots/`, `sessions/`, and `~/.local/state/herdr/` (automatically rewrites `/home/<olduser>` if username differs).
- **Antigravity CLI memory:** `~/.gemini/antigravity-cli/` (`conversations/`, `brain/`, `conversation_summaries.db`, `history.jsonl`, `annotations/`, `settings.json`, OAuth token, etc.) + `~/.gemini/projects.json`.
- **Browsers:** Firefox profiles (`~/.config/mozilla/`, re-applying frosted-glass CSS/user.js) and Chromium profiles (`~/.config/chromium/`).
- **Keys & Local Tools:** `~/.ssh` (`0700`/`0600`/`0644`), `~/.gnupg` (`0700`/`0600`), `~/.config/omasend/config.json` (`0600`), `~/.config/AirPodsTrayApp/`, `~/.local/bin/{librepods,librepods-ctl,omasend-engine}`, and `librepods.service`.

### Step 4: Verify Everything Works on the New Machine
Run all checks and fix anything broken or outdated:
- **Hyprland:** `hyprctl reload && hyprctl configerrors` (must return empty).
- **Omarchy Shell:** Restart/reload shell (after asking the user if restarting interrupts their session) and verify no QML/plugin errors and that the 3-island bar, workspaces, clock, and herdr indicator render cleanly.
- **Networking:** `nmcli connection show` — verify `eduroam` and Wi-Fi profiles are loaded.
- **Herdr & Antigravity:** Verify Herdr recognizes the restored sessions (`~/.config/herdr/session.json`) and Antigravity CLI lists previous conversations.
- **Shell & Dev Tools:** Verify `zsh`, `starship`, `mise ls`, `uv --version`, `git config --list`, and `ssh -T git@github.com`.
- **Browsers & Apps:** Verify Firefox opens with frosted-glass styling and restored tabs/bookmarks, and VS Code has extensions installed.

### Step 5: Sync Any Modernization Improvements Back to GitHub
If you upgraded any configs, QML plugins, Hyprland Lua rules, or scripts to work better with the latest Omarchy release:
- Mirror those **safe, non-secret** improvements back into `~/Work/my-omarchy/` and commit/push to `main`.
- **NEVER commit** private bundles, `.gpg` files, Wi-Fi passwords, SSH/GPG keys, OAuth tokens, or `~/.gemini/antigravity-cli/` databases into the public `my-omarchy` repository.
