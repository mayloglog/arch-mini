#!/bin/bash
set -u
SCRIPT_DIR="$(dirname "$(readlink -f "$0")")"
cd "$SCRIPT_DIR" || exit 1
source ./args.sh

echo "Cleaning build artifacts (package cache is kept)..."

# Unmount anything left behind by an interrupted chroot session first.
# Never delete rootfs while its cache/bind mounts are still active.
for mp in \
    "$BUILD_ROOT/var/cache/pacman/pkg" \
    "$BUILD_ROOT/var/cache/pacman" \
    "$BUILD_ROOT/dev" "$BUILD_ROOT/proc" "$BUILD_ROOT/sys" "$BUILD_ROOT/run" \
    "$BUILD_ROOT/etc/resolv.conf"; do
    mountpoint -q "$mp" 2>/dev/null && sudo umount -lf "$mp" 2>/dev/null || true
done

sudo rm -rf "$BUILD_ROOT" || true
sudo rm -rf "$WORK_DIR" || true
rm -rf "$DIST_DIR" || true
rm -f "$SCRIPT_DIR"/*.iso "$SCRIPT_DIR"/*.sfs "$SCRIPT_DIR"/*.sha512 || true

echo "Clean complete. Kept: $PACMAN_CACHE_DIR"
