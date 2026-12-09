#!/usr/bin/env bash
# Arch → complete upstream HyDE → Happ → CoS. Run as the normal user on a fresh minimal Arch.
set -Eeuo pipefail

ASSET_DIR='/mnt/storage/Installers/HyDE-First-Access'
MOUNT='/mnt/storage'
HYDE_URL='https://github.com/HyDE-Project/HyDE.git'
HYDE_DIR="${HOME}/HyDE"
MODE='install'
SKIP_HYDE=0

say() { printf '\n\033[1;36m[bootstrap]\033[0m %s\n' "$*"; }
warn() { printf '\n\033[1;33m[attention]\033[0m %s\n' "$*" >&2; }
fail() { printf '\n\033[1;31m[error]\033[0m %s\n' "$*" >&2; exit 1; }
usage() {
  cat <<'EOF'
Usage: bash install.sh [--dry-run | --check | --skip-hyde]
  --dry-run    Show what would happen without installing or mounting anything.
  --check      Check currently installed components, without changes.
  --skip-hyde  Skip the full HyDE installer (for retrying app installation only).

Run only as an ordinary user on freshly installed Arch Linux, not with sudo.
This script NEVER formats partitions, writes EFI/boot entries, or installs rEFInd.
The upstream HyDE installer itself may modify systemd-boot/GRUB for NVIDIA DRM.
EOF
}
for arg in "$@"; do
  case "$arg" in
    --dry-run) MODE='dry-run' ;;
    --check) MODE='check' ;;
    --skip-hyde) SKIP_HYDE=1 ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; fail "Unknown argument: $arg" ;;
  esac
done

if [[ "$MODE" == 'dry-run' ]]; then
  cat <<'EOF'
DRY RUN — NO WRITES, NO INSTALLATION:
  1. Check Arch, normal user, LinuxData label and local saved installers.
  2. Mount LinuxData by label /dev/disk/by-label/LinuxData (not formatting).
  3. Verify saved Happ, CoS and browser extension against their SHA256SUMS.
  4. Install Chromium, Fuse2, keyring and needed tools via pacman.
  5. Install Happ local Arch package and happd; install CoS AppImage and extension.
  6. Clone official HyDE, run its COMPLETE ./install.sh interactively.
  7. Enable SDDM, optionally mount shared Windows Vault with local UUID.
  8. Print first-login verification and manual account connection steps.
NO DISK FORMATTING, NO BOOTLOADER OR rEFInd COMMANDS IN THIS SCRIPT.
Upstream HyDE installer MAY change Linux boot configuration for NVIDIA DRM.
EOF
  exit 0
fi

[[ "$EUID" -ne 0 ]] || fail 'Do not run with sudo/root. Run as your normal user.'
[[ -f /etc/arch-release ]] || fail 'Arch Linux was not detected.'
[[ -n "${HOME:-}" && -d "$HOME" ]] || fail 'HOME is unavailable.'
command -v pacman >/dev/null || fail 'pacman is missing.'

show_status() {
  say 'Current status'
  if [[ -e /dev/disk/by-label/LinuxData ]]; then
    printf 'LinuxData label: found\n'
  else
    printf 'LinuxData label: NOT FOUND\n'
  fi
  if [[ -f "$ASSET_DIR/SHA256SUMS.txt" ]]; then
    (cd "$ASSET_DIR" && sha256sum -c SHA256SUMS.txt) || return 1
  else
    printf 'Saved installers not mounted at %s\n' "$ASSET_DIR"
  fi
  for exe in happ chromium hyde-shell; do
    if command -v "$exe" >/dev/null; then
      printf '%s: %s\n' "$exe" "$(command -v "$exe")"
    else
      printf '%s: missing\n' "$exe"
    fi
  done
  for path in "$HOME/Applications/Chat-On-Steroids-Linux-x64.AppImage" "$HOME/.local/share/chat-on-steroids-extension/manifest.json"; do
    [[ -f "$path" ]] && printf 'present: %s\n' "$path" || printf 'missing: %s\n' "$path"
  done
  if command -v systemctl >/dev/null; then
    systemctl is-enabled happd 2>/dev/null || true
    systemctl is-enabled sddm 2>/dev/null || true
  fi
  return 0
}
if [[ "$MODE" == 'check' ]]; then
  show_status
  exit $?
fi

[[ ! -e "$HOME/.local/share/hypr/hyde.lua" || "$SKIP_HYDE" == 1 ]] || fail \
 'HyDE config already exists. This bootstrap is for a CLEAN Arch install. Use --skip-hyde to install only apps.'

# Never touch the disk layout. All saved apps remain on LinuxData (Seagate ext4).
if [[ ! -d "$ASSET_DIR" ]]; then
  [[ -b /dev/disk/by-label/LinuxData ]] || fail 'LinuxData ext4 label not found. Check lsblk and mount it manually.'
  say 'Mounting existing LinuxData (NO FORMATTING)'
  sudo mkdir -p "$MOUNT"
  if ! findmnt -rn "$MOUNT" >/dev/null; then
    sudo mount /dev/disk/by-label/LinuxData "$MOUNT"
  fi
fi
[[ -d "$ASSET_DIR" ]] || fail "Saved installers missing at $ASSET_DIR"
for filename in 'Happ.linux.x64.pkg.tar.zst' 'Chat-On-Steroids-Linux-x64.AppImage' 'Chat-On-Steroids-Extension.zip'; do
  [[ -f "$ASSET_DIR/$filename" ]] || fail "Missing saved installer: $filename"
done
[[ -f "$ASSET_DIR/SHA256SUMS.txt" ]] || fail 'SHA256SUMS.txt not found'
say 'Verifying saved installers'
(cd "$ASSET_DIR" && sha256sum -c SHA256SUMS.txt) || fail 'Saved installer checksum mismatch; stopping.'

say 'Installing essentials for Happ / Chat On Steroids'
sudo -v
sudo pacman -Syu --needed --noconfirm \
  git base-devel chromium fuse2 gnome-keyring libsecret seahorse unzip xdg-utils

say 'Installing Happ from the checked local Arch package'
if ! pacman -Q happ >/dev/null 2>&1; then
  sudo pacman -U --noconfirm "$ASSET_DIR/Happ.linux.x64.pkg.tar.zst"
else
  say 'Happ is already installed; skipping package reinstall.'
fi
sudo systemctl enable --now happd.service || warn 'happd could not start automatically; check after login.'

say 'Installing Chat On Steroids AppImage'
mkdir -p "$HOME/Applications" "$HOME/.local/share/applications"
appimage="$HOME/Applications/Chat-On-Steroids-Linux-x64.AppImage"
if [[ -f "$appimage" ]]; then
  if ! cmp -s "$appimage" "$ASSET_DIR/Chat-On-Steroids-Linux-x64.AppImage"; then
    fail "An unrelated AppImage already exists at $appimage. Back it up manually first."
  fi
else
  cp -- "$ASSET_DIR/Chat-On-Steroids-Linux-x64.AppImage" "$appimage"
fi
chmod 0755 "$appimage"

extension="$HOME/.local/share/chat-on-steroids-extension"
if [[ ! -f "$extension/manifest.json" ]]; then
  [[ ! -e "$extension" ]] || fail "Extension folder already exists without manifest: $extension"
  mkdir -p "$extension"
  unzip -tq "$ASSET_DIR/Chat-On-Steroids-Extension.zip" >/dev/null || fail 'Browser extension ZIP is invalid.'
  unzip -q "$ASSET_DIR/Chat-On-Steroids-Extension.zip" -d "$extension"
fi
[[ -f "$extension/manifest.json" ]] || fail 'Browser extension manifest.json not found after extraction.'

cat > "$HOME/.local/share/applications/chat-on-steroids.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Chat On Steroids
Comment=ChatGPT desktop integration
Exec=$appimage --password-store=gnome-libsecret
Icon=applications-development
Terminal=false
Categories=Development;Utility;
StartupNotify=true
EOF
chmod 0644 "$HOME/.local/share/applications/chat-on-steroids.desktop"

if [[ "$SKIP_HYDE" != 1 ]]; then
  say 'Installing COMPLETE official HyDE from HyDE-Project'
  if [[ -d "$HYDE_DIR" && ! -d "$HYDE_DIR/.git" ]]; then
    fail "$HYDE_DIR exists but is not a Git repo. Remove or rename it manually."
  fi
  if [[ ! -d "$HYDE_DIR/.git" ]]; then
    if ! git clone --depth 1 "$HYDE_URL" "$HYDE_DIR"; then
      warn 'GitHub clone failed. Checking preserved official HyDE source on LinuxData.'
      [[ ! -e "$HYDE_DIR" ]] || fail 'Partial ~/HyDE exists. Inspect the incomplete checkout before retrying.'
      fallback="$MOUNT/Linux/HyDE-upstream"
      [[ -d "$fallback/.git" ]] || fail 'No preserved upstream HyDE source; internet is required to fetch it.'
      fallback_origin="$(git -C "$fallback" remote get-url origin)"
      case "$fallback_origin" in
        https://github.com/HyDE-Project/HyDE|https://github.com/HyDE-Project/HyDE.git|git@github.com:HyDE-Project/HyDE.git) ;;
        *) fail 'Preserved HyDE checkout is not the official upstream.' ;;
      esac
      git -C "$fallback" fsck --no-reflogs --no-progress >/dev/null || fail 'Preserved HyDE checkout fails integrity check.'
      git clone "$fallback" "$HYDE_DIR" || fail 'Cannot clone preserved upstream HyDE source.'
      git -C "$HYDE_DIR" remote set-url origin "$HYDE_URL"
    fi
  fi
  actual_origin="$(git -C "$HYDE_DIR" remote get-url origin)"
  case "$actual_origin" in
    https://github.com/HyDE-Project/HyDE|https://github.com/HyDE-Project/HyDE.git|git@github.com:HyDE-Project/HyDE.git) ;;
    *) fail "Unexpected HyDE Git origin: $actual_origin" ;;
  esac
  [[ -f "$HYDE_DIR/Scripts/install.sh" ]] || fail 'HyDE install.sh not found in official repository.'
  say 'HyDE installer is INTERACTIVE: approve its sudo prompts and select themes.'
  (cd "$HYDE_DIR/Scripts" && bash ./install.sh) || fail 'Official HyDE installer failed. Inspect its log and rerun after fixing the error.'
fi

say 'Enabling desktop login'
if ! systemctl is-enabled sddm.service >/dev/null 2>&1; then
  sudo systemctl enable sddm.service || warn 'SDDM could not be enabled; inspect the installation logs.'
fi

# Optional machine-local mapping; never committed to GitHub. Safely read a plain UUID line.
local_config="$ASSET_DIR/local.conf"
if [[ -f "$local_config" ]]; then
  windows_uuid="$(sed -nE 's/^WINDOWS_DATA_UUID=([A-Za-z0-9-]+)$/\1/p' "$local_config" | head -n 1)"
  if [[ -n "$windows_uuid" && -e "/dev/disk/by-uuid/$windows_uuid" ]]; then
    sudo mkdir -p /mnt/data
    if ! findmnt -rn /mnt/data >/dev/null; then
      sudo mount -t ntfs3 -o "uid=$(id -u),gid=$(id -g),umask=022" "/dev/disk/by-uuid/$windows_uuid" /mnt/data \
        || warn 'Windows data could not mount (possibly Windows Fast Startup). This does not block Happ/CoS.'
    fi
  fi
fi

say 'READY: reboot and select HyDE/Hyprland in SDDM.'
cat <<'EOF'
First GUI login:
  - Open Happ in the app menu; import/activate your VPN subscription.
  - Open Chromium and sign into ChatGPT.
  - Open Chat On Steroids from the app menu; connect the browser extension.
  - In chrome://extensions enable Developer mode → Load unpacked and select:
       ~/.local/share/chat-on-steroids-extension
  - Authorize the required CoS folders manually. Do NOT copy old Hyprland configs.
  - If needed: systemctl status happd; command -v hyde-shell
  - No EFI/rEFInd changes were performed by this script itself.
EOF
