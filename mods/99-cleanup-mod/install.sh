#!/bin/bash
# Final cleanup before the rootfs is exported into the Live payload.
set -u

# Drop pacman package cache unless the builder opted to keep it in the host
# cache (which lives outside the rootfs anyway).
pacman -Scc --noconfirm >/dev/null 2>&1 || true
rm -rf /var/cache/pacman/pkg/* 2>/dev/null || true

# Remove ssh host keys so every boot generates its own.
rm -f /etc/ssh/ssh_host_* 2>/dev/null || true

# Clean shell history.
: > /root/.bash_history 2>/dev/null || true
export HISTSIZE=0

echo "[  OK  ] Final cleanup succeeded"
