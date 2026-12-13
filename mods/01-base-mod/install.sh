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

# 1a. Pre-create LightDM's runtime user and directories. Disk systems built
#     from this ISO often get XFCE/LightDM installed manually later
#     (`pacman -S lightdm ...`). On a minimal pacstrap rootfs the lightdm
#     package's tmpfiles.d entries are not applied (systemd presets are skipped
#     and the alpm hooks may not run in the export flow), so the greeter fails
#     with "Error writing X authority: /var/lib/lightdm/.Xauthority" and
#     "Could not create user data directory /var/lib/lightdm-data", and
#     lightdm.service exits 1 in a restart loop. Creating them here — before
#     anyone installs lightdm — makes the ISO immune regardless of when/how
#     lightdm is installed. systemd-sysusers is idempotent, so a later
#     `pacman -S lightdm` reusing this pre-created user is safe.
if ! id lightdm >/dev/null 2>&1; then
    useradd -r -s /usr/bin/nologin -d /var/lib/lightdm -c "Light Display Manager" lightdm >/dev/null 2>&1 || true
fi
install -d -o lightdm -g lightdm -m 0700 /var/lib/lightdm
install -d -o lightdm -g lightdm -m 0755 /var/lib/lightdm-data
install -d -o lightdm -g lightdm -m 0755 /var/cache/lightdm
judge "Pre-create LightDM user and runtime directories"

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

# 3. Live languages. build.sh writes the selected list to
#    /root/mods/languages.conf; default to English when absent. The first
#    locale in the list becomes the default LANG.
live_locales="en_US.UTF-8"
if [[ -r /root/mods/languages.conf ]]; then
    read -r live_locales < /root/mods/languages.conf || true
fi
[[ -n "$live_locales" ]] || live_locales="en_US.UTF-8"
for loc in $live_locales; do
    esc_loc=$(printf '%s' "$loc" | sed 's/\./\\./g')
    if grep -q "^#[[:space:]]*${esc_loc}" /etc/locale.gen 2>/dev/null; then
        sed -i "s|^#[[:space:]]*${esc_loc}|${loc}|" /etc/locale.gen
    elif ! grep -q "^[[:space:]]*${esc_loc}" /etc/locale.gen 2>/dev/null; then
        printf '%s UTF-8\n' "$loc" >> /etc/locale.gen
    fi
done
locale-gen >/dev/null 2>&1 || true
default_locale="${live_locales%% *}"
printf 'LANG=%s\n' "$default_locale" > /etc/locale.conf
judge "Enable Live languages ($live_locales)"
