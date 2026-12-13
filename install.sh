#!/usr/bin/env bash
# ==============================================================================
# null-clips — Local Source Installer & Desktop Launcher Setup
# Default: Installs the native GTK3 desktop app from the local repository source
#          and configures DRM capabilities (cap_sys_admin+ep) for gpu-screen-recorder.
# Optional: Pass --release to fetch the prebuilt AppImage from GitHub Releases.
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INSTALL_DIR="$HOME/.local/bin"
CONFIG_DIR="$HOME/.config/null-clips"
REPO="EmberFR/null-clip"
RELEASE_URL="https://github.com/${REPO}/releases/latest/download/null-clips.AppImage"

find_cap_tool() {
  local tool="$1"
  if command -v "$tool" >/dev/null 2>&1; then
    command -v "$tool"
    return 0
  fi
  for p in "/usr/sbin/$tool" "/sbin/$tool" "/usr/bin/$tool" "/bin/$tool"; do
    if [[ -x "$p" ]]; then
      echo "$p"
      return 0
    fi
  done
  return 1
}

apply_gsr_drm_caps() {
  local gsr_bin gsr_real getcap_bin setcap_bin cap_out kms_bin kms_real
  gsr_bin="$(command -v gpu-screen-recorder || true)"
  if [[ -z "$gsr_bin" ]]; then
    echo "==> Note: gpu-screen-recorder is not installed yet."
    echo "    After installing it, run: sudo setcap cap_sys_admin+ep \$(which gpu-screen-recorder)"
    return 0
  fi

  gsr_real="$(readlink -f "$gsr_bin" 2>/dev/null || echo "$gsr_bin")"
  getcap_bin="$(find_cap_tool getcap || true)"
  setcap_bin="$(find_cap_tool setcap || true)"

  if [[ -n "$getcap_bin" ]]; then
    cap_out="$("$getcap_bin" "$gsr_real" 2>/dev/null || true)"
    if [[ "$cap_out" == *"cap_sys_admin"* ]] && [[ "$cap_out" =~ (ep|pe) ]]; then
      echo "==> gpu-screen-recorder already has cap_sys_admin+ep ($gsr_real)"
      return 0
    fi
  fi

  if [[ -z "$setcap_bin" ]]; then
    echo "==> Warning: 'setcap' (libcap) not found. Install libcap and run:"
    echo "    sudo setcap cap_sys_admin+ep $gsr_real"
    return 0
  fi

  echo "==> Applying DRM capture capability (cap_sys_admin+ep) to $gsr_real..."
  if [[ "$(id -u)" -eq 0 ]]; then
    "$setcap_bin" cap_sys_admin+ep "$gsr_real" || echo "==> Warning: setcap failed on $gsr_real"
  else
    sudo "$setcap_bin" cap_sys_admin+ep "$gsr_real" || echo "==> Warning: sudo setcap failed — run manually: sudo setcap cap_sys_admin+ep \$(which gpu-screen-recorder)"
  fi

  # Also ensure gsr-kms-server (if shipped separately by distro) has cap_sys_admin+ep
  kms_bin="$(command -v gsr-kms-server || true)"
  if [[ -n "$kms_bin" ]]; then
    kms_real="$(readlink -f "$kms_bin" 2>/dev/null || echo "$kms_bin")"
    if [[ "$kms_real" != "$gsr_real" ]]; then
      local kms_cap=""
      [[ -n "$getcap_bin" ]] && kms_cap="$("$getcap_bin" "$kms_real" 2>/dev/null || true)"
      if [[ "$kms_cap" != *"cap_sys_admin"* ]]; then
        if [[ "$(id -u)" -eq 0 ]]; then
          "$setcap_bin" cap_sys_admin+ep "$kms_real" || true
        else
          sudo "$setcap_bin" cap_sys_admin+ep "$kms_real" || true
        fi
      fi
    fi
  fi

  if [[ -n "$getcap_bin" ]]; then
    cap_out="$("$getcap_bin" "$gsr_real" 2>/dev/null || true)"
    if [[ "$cap_out" == *"cap_sys_admin"* ]] && [[ "$cap_out" =~ (ep|pe) ]]; then
      echo "==> Verified DRM capability: $cap_out"
    else
      echo "==> Warning: cap_sys_admin+ep not detected on $gsr_real. Run: sudo setcap cap_sys_admin+ep \$(which gpu-screen-recorder)"
    fi
  fi
}

record_install_commit() {
  if command -v git >/dev/null 2>&1 && git -C "$SCRIPT_DIR" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    local head_sha file_sha app_ver
    head_sha="$(git -C "$SCRIPT_DIR" rev-parse HEAD 2>/dev/null || true)"
    file_sha="$(git -C "$SCRIPT_DIR" log -n 1 --format=%H -- null-clips.py 2>/dev/null || true)"
    app_ver="$(sed -nE 's/^APP_VERSION[[:space:]]*=[[:space:]]*"([^"]+)"/\1/p' "$SCRIPT_DIR/null-clips.py" | head -n 1)"
    app_ver="${app_ver:-1.0.1}"
    if [[ -n "$head_sha" ]]; then
      mkdir -p "$CONFIG_DIR"
      cat > "$CONFIG_DIR/update_state.json" <<EOF
{
  "installedVersion": "$app_ver",
  "installedCommit": "$head_sha",
  "installedFileCommit": "${file_sha:-$head_sha}",
  "updatedAt": $(date +%s)
}
EOF
    fi
  fi
}

mkdir -p "$INSTALL_DIR"
mkdir -p "$HOME/.local/share/applications"
mkdir -p "$HOME/.local/share/icons/hicolor/scalable/apps"

# Install icon
cat > "$HOME/.local/share/icons/hicolor/scalable/apps/null-clips.svg" << 'EOF'
<svg xmlns="http://www.w3.org/2000/svg" width="256" height="256" viewBox="0 0 256 256">
  <rect width="256" height="256" rx="56" fill="#0f1115"/>
  <rect x="16" y="16" width="224" height="224" rx="44" fill="#1a1d24" stroke="#5865F2" stroke-width="6"/>
  <circle cx="128" cy="128" r="54" fill="none" stroke="#5865F2" stroke-width="14"/>
  <circle cx="128" cy="128" r="22" fill="#5865F2"/>
</svg>
EOF

# Optional flag: Download prebuilt AppImage from GitHub Releases
if [[ "${1:-}" == "--release" ]]; then
  TMP_APPIMAGE="/tmp/null-clips.AppImage"
  APPIMAGE_DEST="$INSTALL_DIR/null-clips.AppImage"
  echo "==> Downloading prebuilt null-clips.AppImage from GitHub Releases..."
  curl -fL "$RELEASE_URL" -o "$TMP_APPIMAGE"
  chmod +x "$TMP_APPIMAGE"

  apply_gsr_drm_caps

  if command -v shelly >/dev/null 2>&1; then
    echo "==> Registering AppImage with Shelly..."
    shelly install appimage "$TMP_APPIMAGE" && rm -f "$TMP_APPIMAGE" && exit 0
  fi

  mv -f "$TMP_APPIMAGE" "$APPIMAGE_DEST"
  chmod +x "$APPIMAGE_DEST"
  ln -sf "$APPIMAGE_DEST" "$INSTALL_DIR/null-clips"

  cat > "$HOME/.local/share/applications/null-clips.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=null-clips
GenericName=Linux GPU Replay Buffer
Comment=Lightweight Linux GPU Replay Buffer & MP4 Game Clipper
Exec=$APPIMAGE_DEST
Icon=null-clips
Terminal=false
Categories=AudioVideo;Recorder;
StartupWMClass=null-clips
X-AppImage-Version=1.0.1
EOF
  echo "==> Installed release AppImage to $APPIMAGE_DEST"
  exit 0
fi

# Default: Install native GTK3 desktop application directly from source
echo "==> Installing native GTK3 null-clips desktop app from $SCRIPT_DIR/null-clips.py..."
cp "$SCRIPT_DIR/null-clips.py" "$INSTALL_DIR/null-clips"
chmod +x "$INSTALL_DIR/null-clips"

apply_gsr_drm_caps
record_install_commit

cat > "$HOME/.local/share/applications/null-clips.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=null-clips
GenericName=Linux GPU Replay Buffer
Comment=Lightweight Native Linux GPU Replay Buffer & MP4 Game Clipper
Exec=$INSTALL_DIR/null-clips
Icon=null-clips
Terminal=false
Categories=AudioVideo;Video;Recorder;Utility;
StartupWMClass=null-clips
EOF

echo "==> Installed native GTK3 desktop app to $INSTALL_DIR/null-clips"
echo "==> Run 'null-clips' or launch from your Desktop Application Menu."
