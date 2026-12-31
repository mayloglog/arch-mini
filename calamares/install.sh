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

# --- 0b. detect distro to adapt the installer branding ----------------------
# /etc/os-release is authoritative; the *-release files are a fallback.
# arch-mini -> arch-mini, manjaro-mini -> manjaro-mini (Calamares requires
# componentName, the branding directory name and settings.conf to match).
detect_distro() {
    local osrel="${ROOTFS%/}/etc/os-release"
    local id=""
    [[ -f "$osrel" ]] && id="$(sed -n 's/^ID=//p' "$osrel" | head -1 | tr -d '"')"
    if [[ "$id" == "manjaro" || -f "${ROOTFS%/}/etc/manjaro-release" ]]; then
        DISTRO="manjaro"
        BRAND="manjaro-mini"
    elif [[ "$id" == "arch" || -f "${ROOTFS%/}/etc/arch-release" ]]; then
        DISTRO="arch"
        BRAND="arch-mini"
    else
        die "cannot detect distro: expected ID=arch|manjaro in $osrel"
    fi
    log "detected distro: $DISTRO (branding: $BRAND)"
}
detect_distro

# --- 1. install the calamares package (needs a working keyring in rootfs) ----
# A cleaned rootfs (see docs/iso-cleanup.zh-CN.md) has no /var/lib/pacman/sync
# database, so plain `pacman -S` fails with "target not found". Sync first.
if ! compgen -G "${ROOTFS%/}/var/lib/pacman/sync/*.db" >/dev/null; then
    log "pacman sync database missing, running pacman -Sy"
    if (( IN_CHROOT )); then
        pacman -Sy --noconfirm || die "pacman -Sy failed (check mirrorlist / network)"
    else
        chroot "$ROOTFS" /bin/bash -lc 'pacman -Sy --noconfirm' || \
            die "pacman -Sy failed (check mirrorlist / network)"
    fi
fi
# KPMCore only lists a filesystem in the manual partitioner when its mkfs tool
# exists. dosfstools (FAT32), xfsprogs, btrfs-progs and f2fs-tools are merely
# optional dependencies of kpmcore, so plain `pacman -S calamares kpmcore`
# leaves fat32 (and hence the EFI System Partition) unavailable. Keep this list
# in sync with userFilesystems in modules/partition.conf.
# parted is used by calamares-final to create a bios_grub partition on GPT
# disks when installing in Legacy/BIOS mode; efibootmgr registers the UEFI
# NVRAM boot entry when efivarfs is writable in the chroot.
CALAMARES_PKGS="calamares kpmcore dosfstools e2fsprogs xfsprogs btrfs-progs f2fs-tools parted efibootmgr"
log "installing calamares package + filesystem tools ($CALAMARES_PKGS)"
if (( IN_CHROOT )); then
    pacman -S --noconfirm --needed $CALAMARES_PKGS || {
        warn "pacman -S calamares failed (keyring/mirror?). Retry with:"
        warn "  pacman -Sy && pacman-key --init && pacman-key --populate"
        die "cannot install calamares"
    }
else
    # Reuse the host's pacman cache, like build.sh does.
    chroot "$ROOTFS" /bin/bash -lc \
        "pacman -S --noconfirm --needed $CALAMARES_PKGS" || {
        warn "pacman -S calamares failed (keyring/mirror?). Retry with:"
        warn "  chroot $ROOTFS /bin/bash -lc 'pacman -Sy && pacman-key --init && pacman-key --populate'"
        die "cannot install calamares"
    }
fi
# Guard against a broken/partial install: without mkfs.fat KPMCore hides FAT32;
# without parted calamares-final cannot add bios_grub on a BIOS+GPT disk.
if (( IN_CHROOT )); then
    command -v mkfs.fat >/dev/null || die "mkfs.fat missing; FAT32/EFI partition cannot be created"
    command -v parted >/dev/null || die "parted missing; BIOS+GPT install cannot create bios_grub"
else
    [[ -x "$ROOTFS/usr/bin/mkfs.fat" || -x "$ROOTFS/usr/sbin/mkfs.fat" ]] || \
        die "mkfs.fat missing in $ROOTFS; FAT32/EFI partition cannot be created"
    [[ -x "$ROOTFS/usr/bin/parted" || -x "$ROOTFS/usr/sbin/parted" ]] || \
        die "parted missing in $ROOTFS; BIOS+GPT install cannot create bios_grub"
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

log "copying /etc/calamares config + branding ($BRAND)"
copy_tree "$BUNDLE_DIR" /etc/calamares

# Replace the bundled arch-mini branding with the one matching the detected
# distro. Remove any branding dir left by a previous install first, otherwise
# settings.conf and componentName would point at different directories.
if (( IN_CHROOT )); then
    CAL_CONF_DIR="/etc/calamares"
else
    CAL_CONF_DIR="$ROOTFS/etc/calamares"
fi
rm -rf "$CAL_CONF_DIR/branding"/*
mkdir -p "$CAL_CONF_DIR/branding/$BRAND"
sed "s/arch-mini/$BRAND/g" "$BUNDLE_DIR/branding/arch-mini/branding.desc" \
    > "$CAL_CONF_DIR/branding/$BRAND/branding.desc"
cp -a "$BUNDLE_DIR/branding/arch-mini/icon.svg" "$CAL_CONF_DIR/branding/$BRAND/icon.svg"
sed -i "s/^branding: .*/branding: $BRAND/" "$CAL_CONF_DIR/settings.conf"

# --- 2b. point unpackfs at the real squashfs location ----------------------
# build.sh packs the rootfs into <ISO>/$INSTALL_DIR/$TARGET_ARCH/airootfs.sfs
# (kernel/initrd live under $INSTALL_DIR/boot/$TARGET_ARCH, NOT the squashfs).
# The archiso hook mounts the ISO at /run/archiso/bootmnt at boot. Rewrite the
# template source here so changing INSTALL_DIR / TARGET_ARCH never leaves a
# stale hardcoded path in the built ISO.
INSTALL_DIR="${INSTALL_DIR:-arch}"
TARGET_ARCH="${TARGET_ARCH:-$(uname -m)}"
SFS_SOURCE="/run/archiso/bootmnt/$INSTALL_DIR/$TARGET_ARCH/airootfs.sfs"
sed -i "s|^[[:space:]]*-[[:space:]]*source: .*|  - source: \"$SFS_SOURCE\"|" \
    "$CAL_CONF_DIR/modules/unpackfs.conf"
log "unpackfs source: $SFS_SOURCE"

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
