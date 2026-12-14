#!/bin/bash
# install.sh -- install the arch-mini Calamares installer INTO A ROOTFS.
# Run this against new_building_os/ from the Arch/manjaro build host, either:
#   (a) after `make chroot` (rootfs mounted), or
#   (b) from inside a live chroot as: /root/calamares-bundle/install.sh --in-chroot
#
# It installs the calamares package, copies config + scripts to their system
# paths, and creates a desktop launcher. You then run `make iso` to bake it in.
#
# Usage:
#   sudo bash calamares/install.sh /path/to/new_building_os
#   sudo bash calamares/install.sh --in-chroot        # from inside the chroot
set -euo pipefail

BUNDLE_DIR="$(cd "$(dirname "$0")" && pwd)"
log()  { printf '\033[1;32m[install]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[warn]\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31m[error]\033[0m %s\n' "$*" >&2; exit 1; }

IN_CHROOT=0
ROOTFS=""
if [[ "${1:-}" == "--in-chroot" ]]; then
    IN_CHROOT=1
    ROOTFS="/"
    [[ $EUID -eq 0 ]] || die "run as root inside the chroot"
else
    ROOTFS="${1:-}"
    [[ -n "$ROOTFS" && -d "$ROOTFS" ]] || die "usage: $0 <rootfs-dir> | --in-chroot"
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

# --- 4. desktop launcher on the live desktop -------------------------------
log "creating desktop launcher"
DESKTOP_FILE='[Desktop Entry]
Type=Application
Name=Install arch-mini
Comment=Install arch-mini to disk
Exec=calamares
Icon=system-installer
Terminal=false
Categories=System;
'
if (( IN_CHROOT )); then
    printf '%s' "$DESKTOP_FILE" > /usr/share/applications/arch-mini-install.desktop
else
    printf '%s' "$DESKTOP_FILE" > "$ROOTFS/usr/share/applications/arch-mini-install.desktop"
fi

log "done. Now run: make iso  (then boot the ISO and click 'Install arch-mini')"
