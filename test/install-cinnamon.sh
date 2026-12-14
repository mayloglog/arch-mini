#!/bin/bash
# Install a minimal Cinnamon desktop into an arch-mini rootfs.
# Run INSIDE the chroot (e.g. via `make chroot`, or `chroot new_building_os
# /bin/bash /root/install-cinnamon.sh --zh-CN`).
#
# Usage:
#   install-cinnamon.sh          # English UI (default)
#   install-cinnamon.sh --zh-CN  # Simplified Chinese UI
#
# See docs/cinnamon-installation.zh-CN.md. Packages are also listed in
# profiles/<distro>/packages.x86_64 so a fresh rootfs gets them automatically;
# this script is for adding the desktop to an EXISTING rootfs and for applying
# the locale/autologin setup.
set -u

ZH_CN=0
for arg in "$@"; do
    case "$arg" in
        --zh-CN|--zh|--chinese) ZH_CN=1 ;;
        *) echo "Unknown option: $arg" >&2; exit 1 ;;
    esac
done

ok() { echo "[  OK  ] $1"; }

# 1. Packages. Idempotent: already-installed packages are left untouched.
#    velocitty = terminal emulator; baobab = graphical disk-usage analyzer;
#    gnome-disk-utility = disk management. network-manager-applet is pulled in
#    by the base profile and is needed for the tray network icon.
for pkg in xorg-server cinnamon lightdm lightdm-gtk-greeter wqy-zenhei fontconfig \
           velocitty baobab gnome-disk-utility networkmanager network-manager-applet; do
    pacman -S --noconfirm --needed "$pkg" >/dev/null 2>&1 || {
        echo "[FAILED] pacman -S $pkg" >&2; exit 1;
    }
done
fc-cache -fv >/dev/null 2>&1 || true
[[ -f /usr/share/xsessions/cinnamon.desktop ]] || {
    echo "[FAILED] cinnamon.desktop missing" >&2; exit 1;
}
ok "Install Cinnamon + LightDM + wqy-zenhei + velocitty + baobab + gnome-disk-utility"

# 1b. NetworkManager. GNOME/Cinnamon's network settings panel talks to
#     NetworkManager over D-Bus; with only systemd-networkd enabled it shows
#     "NetworkManager is required" (see screenshot in docs). Both daemons
#     managing the same NIC conflicts, so switch to NetworkManager: enable it,
#     disable systemd-networkd and drop its .network file so NM owns DHCP.
systemctl enable NetworkManager.service >/dev/null 2>&1 || true
systemctl disable systemd-networkd.service >/dev/null 2>&1 || true
rm -f /etc/systemd/network/20-wired.network
ok "Switch network management to NetworkManager (fixed GNOME network panel)"

# 2. Locale. --zh-CN makes Simplified Chinese the default UI language;
#    without it the rootfs keeps its existing LANG (normally en_US.UTF-8).
if [[ "$ZH_CN" -eq 1 ]]; then
    if grep -q '^#[[:space:]]*zh_CN.UTF-8' /etc/locale.gen 2>/dev/null; then
        sed -i 's|^#[[:space:]]*zh_CN.UTF-8|zh_CN.UTF-8|' /etc/locale.gen
    elif ! grep -q '^[[:space:]]*zh_CN.UTF-8' /etc/locale.gen 2>/dev/null; then
        printf 'zh_CN.UTF-8 UTF-8\n' >> /etc/locale.gen
    fi
    locale-gen >/dev/null 2>&1 || true
    printf 'LANG=zh_CN.UTF-8\nLANGUAGE=zh_CN:zh\n' > /etc/locale.conf
    ok "Set default locale to zh_CN.UTF-8"
else
    ok "Keep existing locale ($(cat /etc/locale.conf 2>/dev/null || echo unset))"
fi

# 3. liveuser created at boot, not baked into the ISO.
cat > /usr/local/bin/create-liveuser <<'EOF_CLU'
#!/bin/bash
set -u
id liveuser >/dev/null 2>&1 && exit 0
useradd -m -s /bin/bash liveuser
passwd -d liveuser
usermod -aG wheel,audio,video,network,storage liveuser
echo 'liveuser ALL=(ALL:ALL) NOPASSWD: ALL' > /etc/sudoers.d/liveuser
chmod 440 /etc/sudoers.d/liveuser
EOF_CLU
chmod +x /usr/local/bin/create-liveuser
cat > /etc/systemd/system/create-liveuser.service <<'EOF_SVC'
[Unit]
Description=Create liveuser for Live desktop autologin
Before=lightdm.service

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/local/bin/create-liveuser

[Install]
WantedBy=multi-user.target
EOF_SVC
mkdir -p /etc/lightdm/lightdm.conf.d
cat > /etc/lightdm/lightdm.conf.d/99-autologin.conf <<'EOF_LDM'
[Seat:*]
autologin-user=liveuser
autologin-user-timeout=0
EOF_LDM
systemctl daemon-reload 2>/dev/null || true
systemctl enable create-liveuser.service >/dev/null 2>&1 || true
systemctl enable lightdm.service >/dev/null 2>&1 || true
systemctl set-default graphical.target >/dev/null 2>&1 || true
ok "Configure liveuser autologin + graphical.target"

echo "=== Cinnamon install done (zh_CN=$ZH_CN) ==="
