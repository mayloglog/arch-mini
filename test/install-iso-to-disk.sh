#!/bin/bash
# =============================================================================
# install-iso-to-disk.sh
# 在 Ubuntu 系宿主上，把 arch-mini 生成的 Live ISO 解包安装到一块磁盘，
# 并改造成可从磁盘直接启动的常规 Arch 系统（去掉 Live 专用的 archiso hook）。
#
# 用法： sudo bash test/install-iso-to-disk.sh
# 警告： 目标磁盘会被【完全清空】，请务必确认不是系统盘！
# =============================================================================
set -euo pipefail

# =============================================================================
# 以下 ①~⑦ 是需要根据你的实际情况修改的部分（已加中文注释）
# =============================================================================

# ① ISO 镜像完整路径：改成你 `make iso` 生成的文件
ISO_PATH="/path/to/arch-base-1.0.0-x86_64.iso"

# ② 目标磁盘设备：整盘，不是分区！该盘所有数据会被清空。
#    用 `lsblk` 查看，例如 /dev/sdb 或 /dev/nvme1n1
TARGET_DISK="/dev/sdb"

# ③ EFI 分区与根分区的设备名（默认是目标盘的第 1、2 分区）
#    注意：NVMe 盘的分区名带 p，例如 /dev/nvme1n1p1、/dev/nvme1n1p2
EFI_PART="${TARGET_DISK}1"          # EFI 系统分区（FAT32，挂到 /boot/efi）
ROOT_PART="${TARGET_DISK}2"         # 根分区（ext4，挂到 /）

# ④ EFI 系统分区大小（MiB），建议 512，一般不用改
EFI_SIZE_MB=512

# ⑤ ISO 内部结构（arch-mini 默认值，一般不用改）
#    squashfs 在  <ISO>/$ISO_INSTALL_DIR/$TARGET_ARCH/airootfs.sfs
#    内核/initramfs 由 rootfs 自带（/boot/vmlinuz-linux + initramfs-linux.img）
ISO_INSTALL_DIR="arch"
TARGET_ARCH="x86_64"

# ⑥ 宿主机上的临时挂载点（脚本会自动创建并在结束时卸载）
#    ISO_MOUNT  = ISO 的 loop 挂载点
#    ROOT_MOUNT = squashfs 的解压目标目录（即"解压驱动器"，安装出的系统根目录）
ISO_MOUNT="/mnt/arch-install-iso"
ROOT_MOUNT="/mnt/arch-install-root"

# ⑦ 安装选项
SET_ROOT_PASSWORD=1                 # 1=结束时交互式设置 root 密码（强烈建议：
                                    #   rootfs 默认是空密码 + pam nullok，不设密码很危险）
KERNEL_PARAMS_EXTRA="quiet"         # 追加到 GRUB 内核行的参数（Live 专用的
                                    #   copytoram/archisobasedir/cow_spacesize 不会带入）

# =============================================================================
# 以下为实现部分，一般不需要修改
# =============================================================================

log()  { printf '\033[1;32m[INFO]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[WARN]\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31m[ERROR]\033[0m %s\n' "$*" >&2; exit 1; }

cleanup() {
    umount "$ROOT_MOUNT/dev/pts"  2>/dev/null || true
    umount "$ROOT_MOUNT/dev"      2>/dev/null || true
    umount "$ROOT_MOUNT/proc"     2>/dev/null || true
    umount "$ROOT_MOUNT/sys"      2>/dev/null || true
    umount "$ROOT_MOUNT/boot/efi" 2>/dev/null || true
    umount "$ROOT_MOUNT"          2>/dev/null || true
    umount "$ISO_MOUNT"           2>/dev/null || true
}
trap cleanup EXIT

preflight() {
    [[ $EUID -eq 0 ]] || die "请用 sudo 运行本脚本（例如 sudo bash $0）"
    [[ -f "$ISO_PATH" ]] || die "ISO 不存在：$ISO_PATH（请修改 ①）"
    [[ -b "$TARGET_DISK" ]] || die "目标磁盘不是块设备：$TARGET_DISK（请修改 ②）"

    # 拒绝把系统盘当目标盘
    local root_src
    root_src="$(findmnt -n -o SOURCE / 2>/dev/null | awk '{print $1}')"
    if [[ -n "$root_src" && "$root_src" == *"${TARGET_DISK##*/}"* ]]; then
        die "目标盘 $TARGET_DISK 疑似当前系统盘（根分区在 $root_src），拒绝继续"
    fi

    local missing=()
    for tool in sgdisk mkfs.fat mkfs.ext4 unsquashfs blkid mount chroot; do
        command -v "$tool" >/dev/null 2>&1 || missing+=("$tool")
    done
    if ((${#missing[@]})); then
        die "缺少宿主工具：${missing[*]}"
        # Ubuntu 上补齐： sudo apt install -y gdisk dosfstools e2fsprogs squashfs-tools
    fi

    # 卸载目标盘上可能残留的挂载（仅限本盘分区）
    swapoff   "${TARGET_DISK}"* 2>/dev/null || true
    umount -R "${TARGET_DISK}"* 2>/dev/null || true

    log "目标磁盘信息（确认无误后再继续）："
    lsblk -o NAME,SIZE,TYPE,MOUNTPOINT "$TARGET_DISK"
    printf '\033[1;31m警告：将清空 %s 上所有数据！确认请输入 YES：\033[0m ' "$TARGET_DISK"
    local answer
    read -r answer || die "未得到确认"
    [[ "$answer" == "YES" ]] || die "用户取消"
}

partition_and_format() {
    log "清空分区表，创建 EFI(${EFI_SIZE_MB}M) + 根分区"
    sgdisk --zap-all "$TARGET_DISK"
    sgdisk -n "1:0:+${EFI_SIZE_MB}M" -t 1:ef00 -c 1:"EFI System" "$TARGET_DISK"
    sgdisk -n "2:0:0"                -t 2:8300 -c 2:"Arch Root"   "$TARGET_DISK"
    partprobe "$TARGET_DISK" 2>/dev/null || true
    udevadm settle 2>/dev/null || true
    [[ -b "$EFI_PART" && -b "$ROOT_PART" ]] || \
        die "分区设备 $EFI_PART / $ROOT_PART 未出现，请检查 ③ 的分区名"

    log "格式化 EFI(FAT32) 与根分区(ext4)"
    mkfs.fat -F32 -n ARCHEFI  "$EFI_PART"  >/dev/null
    mkfs.ext4 -F  -L ARCHROOT "$ROOT_PART" >/dev/null

    mkdir -p "$ROOT_MOUNT" "$ISO_MOUNT"
    mount "$ROOT_PART" "$ROOT_MOUNT"
}

unpack_rootfs() {
    log "挂载 ISO 并解包 squashfs 到 $ROOT_MOUNT"
    mount -o loop,ro "$ISO_PATH" "$ISO_MOUNT"
    local sfs="$ISO_MOUNT/$ISO_INSTALL_DIR/$TARGET_ARCH/airootfs.sfs"
    [[ -f "$sfs" ]] || die "ISO 内找不到 $sfs，请检查 ⑤ 的 ISO_INSTALL_DIR / TARGET_ARCH"
    unsquashfs -f -d "$ROOT_MOUNT" "$sfs" >/dev/null

    mkdir -p "$ROOT_MOUNT/boot/efi"
    mount "$EFI_PART" "$ROOT_MOUNT/boot/efi"
}

write_fstab() {
    log "生成 /etc/fstab（按分区 UUID）"
    local root_uuid efi_uuid
    root_uuid="$(blkid -s UUID -o value "$ROOT_PART")"
    efi_uuid="$(blkid -s UUID -o value "$EFI_PART")"
    cat > "$ROOT_MOUNT/etc/fstab" <<EOF
# Generated by install-iso-to-disk.sh
UUID=$root_uuid /          ext4  rw,relatime 0 1
UUID=$efi_uuid  /boot/efi  vfat  umask=0077  0 2
EOF
}

configure_system() {
    log "在 chroot 内改造为磁盘系统（去 archiso hook、重建 initramfs、装 GRUB）"

    # chroot 里没有 systemd-resolved 在跑，先给临时 DNS 用于 pacman
    printf 'nameserver 223.5.5.5\nnameserver 8.8.8.8\n' > "$ROOT_MOUNT/etc/resolv.conf"

    mount --bind /dev  "$ROOT_MOUNT/dev"
    mount --bind /proc "$ROOT_MOUNT/proc"
    mount --bind /sys  "$ROOT_MOUNT/sys"

    chroot "$ROOT_MOUNT" /bin/bash <<CHROOT_EOF
set -e

echo "[chroot] 去掉 Live 专用的 archiso hook（否则磁盘启动会找不到 root）"
if grep -q ' archiso)' /etc/mkinitcpio.conf; then
    sed -i 's/ archiso)/)/' /etc/mkinitcpio.conf
fi

echo "[chroot] 创建常规 linux preset，删除 archiso preset"
rm -f /etc/mkinitcpio.d/archiso.preset
cat > /etc/mkinitcpio.d/linux.preset <<'PRESET_EOF'
PRESETS=('default')
ALL_config='/etc/mkinitcpio.conf'
ALL_kver='/boot/vmlinuz-linux'
default_image='/boot/initramfs-linux.img'
PRESET_EOF

echo "[chroot] 安装 GRUB / efibootmgr（需要网络与可用 mirrorlist）"
pacman -Sy --noconfirm --needed grub efibootmgr

echo "[chroot] 重建 initramfs"
mkinitcpio -p linux

echo "[chroot] 安装 UEFI GRUB 并生成菜单"
grub-install --target=x86_64-efi --efi-directory=/boot/efi --bootloader-id=arch-mini --no-nvram --recheck
sed -i 's/^#\?GRUB_CMDLINE_LINUX_DEFAULT=.*/GRUB_CMDLINE_LINUX_DEFAULT="${KERNEL_PARAMS_EXTRA}"/' /etc/default/grub
grub-mkconfig -o /boot/grub/grub.cfg

# 恢复软链，交给磁盘系统里的 systemd-resolved 管理
ln -sfn /run/systemd/resolve/stub-resolv.conf /etc/resolv.conf
CHROOT_EOF

    if [[ "$SET_ROOT_PASSWORD" == "1" ]]; then
        log "请设置 root 密码"
        chroot "$ROOT_MOUNT" passwd root
    else
        warn "未设置 root 密码！rootfs 默认空密码 + pam nullok，请务必进系统后执行 passwd"
    fi
}

main() {
    preflight
    partition_and_format
    unpack_rootfs
    write_fstab
    configure_system
    log "完成。请关闭虚拟机、移除 ISO 虚拟光驱，然后从 $TARGET_DISK 启动。"
    log "登录：root + 你设置的密码（若跳过则为空密码，请立即 passwd）。"
    log "提示：若需 BIOS 启动，把 grub-install 改为 --target=i386-pc 并去掉 --efi-directory。"
}

main "$@"
