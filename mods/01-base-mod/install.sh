#!/bin/bash
# Base Live fixes for a rootfs created by pacstrap --root.
set -u
source /root/mods/shared.sh 2>/dev/null || true

print_ok() { echo "[  OK  ] $1"; }
judge() { if [[ $? -eq 0 ]]; then print_ok "$1"; else echo "[FAILED] $1" >&2; exit 1; fi; }

# 1. pacstrap --root does not run systemd presets; enable essential units.
systemctl enable systemd-networkd.service >/dev/null 2>&1 || true
systemctl enable systemd-resolved.service >/dev/null 2>&1 || true
systemctl enable getty@tty1.service >/dev/null 2>&1 || true
systemctl enable serial-getty@ttyS0.service >/dev/null 2>&1 || true
judge "Enable network and getty units"

# 1b. Automatic wired DHCP. Without a .network file, systemd-networkd starts
#     but assigns no address, forcing manual `ip addr` / `dhcpcd` in the Live
#     shell. DHCP=yes uses networkd's built-in client, no extra package needed.
mkdir -p /etc/systemd/network
cat > /etc/systemd/network/20-wired.network <<'EOF'
[Match]
Name=en* eth*

[Network]
DHCP=yes
IPv6AcceptRA=yes
EOF
judge "Configure automatic wired DHCP"

# 2. Live root password. Empty password so users can log in on the console.
#    pam_unix needs nullok for an empty password to be accepted.
passwd -d root >/dev/null 2>&1 || true
for pam in /etc/pam.d/system-auth /etc/pam.d/login; do
    [[ -f "$pam" ]] || continue
    grep -Eq 'pam_unix\.so[^#]*nullok' "$pam" || \
        sed -i -E 's/^([[:space:]]*(auth|password)[[:space:]]+[^[:space:]]+[[:space:]]+pam_unix\.so)/\1 nullok/' "$pam"
done
judge "Configure passwordless root login"

# 3. Locale:简体中文
if grep -q '^#zh_CN.UTF-8 UTF-8' /etc/locale.gen 2>/dev/null; then
    sed -i 's/^#zh_CN.UTF-8 UTF-8/zh_CN.UTF-8 UTF-8/' /etc/locale.gen
    locale-gen >/dev/null 2>&1 || true
fi
printf 'LANG=zh_CN.UTF-8\n' > /etc/locale.conf
judge "Set Chinese as default locale"
