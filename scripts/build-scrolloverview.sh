#!/usr/bin/env bash
set -euo pipefail

# Build and install hyprland-scroll-overview against the currently installed Hyprland headers.
# Run this script after Hyprland upgrades if the plugin ABI changes.

REPO_URL="${SCROLLOVERVIEW_REPO:-https://github.com/yayuuu/hyprland-scroll-overview.git}"
BRANCH="${SCROLLOVERVIEW_BRANCH:-main}"
INSTALL_DIR="${HOME}/.local/lib/hyprland-plugins"
INSTALL_PATH="${INSTALL_DIR}/scrolloverview-omarchy.so"

TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/scrolloverview-build.XXXXXX")"
trap 'rm -rf "${TMP_DIR}"' EXIT

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PATCH_FILE="${SCRIPT_DIR}/../patches/scrolloverview-omarchy.patch"

echo "==> Cloning ${REPO_URL} (${BRANCH})..."
git clone --depth=1 --branch "${BRANCH}" "${REPO_URL}" "${TMP_DIR}/src"

if [ -f "${PATCH_FILE}" ]; then
  echo "==> Applying Omarchy custom patch ($(basename "${PATCH_FILE}"))..."
  git -C "${TMP_DIR}/src" apply "${PATCH_FILE}"
fi

echo "==> Configuring CMake build against installed Hyprland headers..."
cmake -S "${TMP_DIR}/src" -B "${TMP_DIR}/build" -DCMAKE_BUILD_TYPE=Release

echo "==> Building scrolloverview.so..."
cmake --build "${TMP_DIR}/build" -j"$(nproc)"

echo "==> Installing to ${INSTALL_PATH}..."
mkdir -p "${INSTALL_DIR}"
install -m 0755 "${TMP_DIR}/build/libscrolloverview.so" "${INSTALL_PATH}"

echo "==> Done! Reload Hyprland with: hyprctl reload"
