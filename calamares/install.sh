#!/bin/bash
# install.sh -- install the arch-mini Calamares installer INTO A ROOTFS.
# Run this against new_building_os/ from the Arch/manjaro build host, either:
#   (a) after `make chroot` (rootfs mounted), or
#   (b) from inside a live chroot as: bash /root/calamares-bundle/install.sh
#
# It installs the calamares package, copies config + scripts to their system
# paths, and creates a desktop launcher. You then run `make iso` to bake it in.
#
# Usage:
#   bash install.sh                                   # inside a chroot (auto-detected)
#   bash install.sh --live                            # install into the current Live system (preview)
#   sudo bash calamares/install.sh /path/to/new_building_os
#   sudo bash calamares/install.sh --in-chroot        # from inside the chroot
set -euo pipefail

BUNDLE_DIR="$(cd "$(dirname "$0")" && pwd)"
log()  { printf '\033[1;32m[install]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[warn]\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31m[error]\033[0m %s\n' "$*" >&2; exit 1; }

# --- 0. normalize CRLF -> LF in the whole bundle ----------------------------
# Bundle files are often edited on Windows. A CRLF install.sh itself fails at
# the shebang before this code can run; run `make fix-perms` first in that case.
# Once this script is LF, normalize every other file so Calamares configs and
# helper scripts never carry \r into the target system.
if grep -rlq $'\r' "$BUNDLE_DIR"; then
    log "normalizing CRLF -> LF in $BUNDLE_DIR"
    find "$BUNDLE_DIR" -type f -exec sed -i 's/\r$//' {} + || die "failed to normalize line endings"
fi

IN_CHROOT=0
ROOTFS=""
ARG="${1:-}"
if [[ "$ARG" == "--live" ]]; then
    # Install into the current Live system itself (for previewing the GUI).
    # No chroot guard: the caller explicitly opted in to modifying this system.
    IN_CHROOT=1
    ROOTFS="/"
    [[ $EUID -eq 0 ]] || die "run as root"
elif [[ -z "$ARG" || "$ARG" == "--in-chroot" ]]; then
    # No argument: install into the current chroot. Guard against accidentally
    # running on the build host: /proc/1/root resolves to the chroot root,
    # which differs from "/" when we are actually chrooted.
    if [[ -z "$ARG" ]]; then
        root_id="$(stat -c '%d:%i' / 2>/dev/null || true)"
        pid1_root_id="$(stat -c '%d:%i' /proc/1/root 2>/dev/null || true)"
        [[ -n "$root_id" && -n "$pid1_root_id" && "$root_id" != "$pid1_root_id" ]] || \
            die "not inside a chroot; for host mode pass the rootfs path: sudo bash $0 <rootfs-dir>"
    fi
    IN_CHROOT=1
    ROOTFS="/"
    [[ $EUID -eq 0 ]] || die "run as root inside the chroot"
else
    ROOTFS="$ARG"
    [[ -d "$ROOTFS" ]] || die "usage: $0 [<rootfs-dir> | --in-chroot]"
    [[ $EUID -eq 0 ]] || die "please run with sudo"
    ROOTFS="$(cd "$ROOTFS" && pwd)"
fi

# --- 1. install the calamares package (needs a working keyring in rootfs) ----
log "installing calamares package"
if (( IN_CHROOT )); then
    pacman -S --noconfirm --needed calamares kpmcore
else
    # Reuse the host's pacman cache, like build.sh does.
    chroot "$ROOTFS" /bin/bash -lc \
        'pacman -S --noconfirm --needed calamares kpmcore' || {
        warn "pacman -S calamares failed (keyring/mirror?). Retry with:"
        warn "  chroot $ROOTFS /bin/bash -lc 'pacman-key --init && pacman-key --populate'"
        die "cannot install calamares"
    }
fi

# --- 2. copy configuration -------------------------------------------------
copy_tree() {
    local src="$1" dst="$2"
    if (( IN_CHROOT )); then
        mkdir -p "$dst"; cp -a "$src/." "$dst/"
    else
        mkdir -p "$ROOTFS$dst"
        cp -a "$src/." "$ROOTFS$dst/"
    fi
}

log "copying /etc/calamares config + branding"
copy_tree "$BUNDLE_DIR" /etc/calamares

# --- 3. copy helper scripts ------------------------------------------------
log "copying helper scripts to /usr/local/bin"
for s in calamares-before calamares-final; do
    if (( IN_CHROOT )); then
        install -m 0755 "$BUNDLE_DIR/scripts/$s" "/usr/local/bin/$s"
    else
        install -m 0755 "$BUNDLE_DIR/scripts/$s" "$ROOTFS/usr/local/bin/$s"
    fi
done

# --- 4. single desktop launcher on the live desktop ------------------------
# Manjaro's calamares package ships calamares.desktop ("Install Manjaro Linux").
# Overwrite that single entry instead of adding a second launcher, so the menu
# shows only ONE installer. Keep the package's pkexec wrapper when available.
log "creating single desktop launcher"
if (( IN_CHROOT )); then
    APP_DIR="/usr/share/applications"
    POLKIT_WRAPPER="/usr/bin/calamares_polkit"
else
    APP_DIR="$ROOTFS/usr/share/applications"
    POLKIT_WRAPPER="$ROOTFS/usr/bin/calamares_polkit"
fi
EXEC_LINE='Exec=calamares'
[[ -x "$POLKIT_WRAPPER" ]] && EXEC_LINE='Exec=/usr/bin/calamares_polkit %f'
DESKTOP_FILE="[Desktop Entry]
Type=Application
Name=Install Linux
Comment=Install Linux to disk
$EXEC_LINE
Icon=system-installer
Terminal=false
Categories=System;
"
mkdir -p "$APP_DIR"
rm -f "$APP_DIR/arch-mini-install.desktop"
printf '%s' "$DESKTOP_FILE" > "$APP_DIR/calamares.desktop"

if [[ "$ARG" == "--live" ]]; then
    log "done. Launch 'Install Linux' from the desktop, or run: calamares"
else
    log "done. Now run: make iso  (then boot the ISO and click 'Install Linux')"
fi
