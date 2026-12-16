#!/bin/bash
# Enable SSH access in the Live rootfs so a freshly booted minimal ISO can be
# reached directly over SSH. Runs inside apply_mods(), which both `make` (full
# build) and `make chroot` execute; `make iso` reuses the already-configured
# rootfs and only repacks it.
set -u

print_ok() { echo "[  OK  ] $1"; }
print_info() { echo "[ INFO ] $1"; }

# Host-selected switch, handed in by build.sh's apply_mods() as ssh.conf
# (mods run inside the chroot and cannot see host environment variables).
# 1 (default, y) = full SSH setup + root password "root";
# 0 (n) = console-only, no sshd, root password empty.
MOD_DIR="$(dirname "$(readlink -f "$0")")"
ENABLE_SSH=1
if [[ -f "$MOD_DIR/../ssh.conf" ]]; then
    read -r ENABLE_SSH < "$MOD_DIR/../ssh.conf" || true
fi
[[ "$ENABLE_SSH" == "0" ]] || ENABLE_SSH=1   # anything else means enabled

if [[ "$ENABLE_SSH" == "0" ]]; then
    print_info "SSH disabled (ENABLE_SSH=0): keeping a console-only system"
    # Reused rootfs may have been built with SSH enabled: undo all of it so
    # "n" is authoritative regardless of what the previous build did.
    # 1) drop the root password again (01-base-mod did this first, but a
    #    reused rootfs may already have "root" set from an earlier build).
    passwd -d root >/dev/null 2>&1 || true
    # 2) never start sshd at boot, and stop any current instance.
    systemctl disable sshd.service >/dev/null 2>&1 || true
    systemctl stop sshd.service >/dev/null 2>&1 || true
    # 3) remove the config lines we append in the enabled branch so no
    #    root-password-login settings linger in the shipped system.
    for f in /etc/ssh/sshd_config.d/*.conf; do
        [[ -f "$f" ]] || continue
        sed -i -e '/PermitRootLogin/d' -e '/PasswordAuthentication/d' "$f"
    done
    if [[ -f /etc/ssh/sshd_config ]]; then
        sed -i -e '/PermitRootLogin/d' -e '/PasswordAuthentication/d' /etc/ssh/sshd_config
    fi
    print_ok "SSH disabled: sshd off, root password empty"
    exit 0
fi

# 1. Install openssh. A new rootfs already gets it from packages.<arch>; this
#    branch only runs for a reused, older rootfs that predates the package.
#    Using --needed makes it a no-op when the package is already present.
if pacman -Q openssh >/dev/null 2>&1; then
    print_ok "openssh already installed"
else
    print_info "openssh not found; installing it"
    # A reused rootfs may carry a resolv.conf symlink to a stub that is not
    # running inside chroot; restore static DNS before pacman needs network.
    rm -f /etc/resolv.conf 2>/dev/null || true
    printf 'nameserver 223.5.5.5\nnameserver 8.8.8.8\n' > /etc/resolv.conf
    pacman -S --noconfirm --needed openssh >/dev/null 2>&1 || {
        echo "[FAILED] install openssh" >&2; exit 1;
    }
    print_ok "openssh installed"
fi

# 2. root password. 01-base-mod clears it for console login, but sshd refuses
#    an empty password, so set the documented default ("root"). Numeric order
#    guarantees this mod runs after 01-base-mod.
printf 'root:root\n' | chpasswd >/dev/null 2>&1 || {
    echo "[FAILED] set root password" >&2; exit 1;
}
print_ok "Set root password to 'root'"

# 3. Permit root password login. OpenSSH uses the FIRST effective value, and
#    the main config Includes sshd_config.d/*.conf at the top, so clear any
#    override in drop-ins first, then delete+append on the main config file.
for f in /etc/ssh/sshd_config.d/*.conf; do
    [[ -f "$f" ]] || continue
    sed -i -e '/PermitRootLogin/d' -e '/PasswordAuthentication/d' "$f"
done
sed -i '/PermitRootLogin/d' /etc/ssh/sshd_config
sed -i '/PasswordAuthentication/d' /etc/ssh/sshd_config
# Make sure the file ends with a newline so our lines never glue to the last.
[[ -n "$(tail -c 1 /etc/ssh/sshd_config)" ]] && printf '\n' >> /etc/ssh/sshd_config
printf 'PermitRootLogin yes\n' >> /etc/ssh/sshd_config
printf 'PasswordAuthentication yes\n' >> /etc/ssh/sshd_config
print_ok "Configure sshd (PermitRootLogin yes, PasswordAuthentication yes)"

# 4. Enable sshd at boot. Do NOT use --now: systemd is not PID 1 in chroot.
#    Arch/Manjaro sshd.service Wants=sshdgenkeys.service, so host keys are
#    regenerated on each boot after 99-cleanup-mod removes baked-in ones.
systemctl enable sshd.service >/dev/null 2>&1 || {
    echo "[FAILED] enable sshd.service" >&2; exit 1;
}
print_ok "Enable sshd.service at boot"

# 5. Show the effective config in the build log (non-fatal).
sshd -T 2>/dev/null | grep -iE '^(permitrootlogin|passwordauthentication) ' || true
