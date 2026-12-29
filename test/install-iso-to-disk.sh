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
ISO_PATH="/mnt/E/arch-base-1.0.0-2612131425-x86_64.iso"

# ② 目标磁盘设备：整盘，不是分区！该盘所有数据会被清空。
#    你的场景：VDI 经 qemu-nbd 挂到实体机，填 /dev/nbd0
#    （若换回普通 SATA/SCSI 盘则填 /dev/sdb；NVMe 填 /dev/nvme1n1）
TARGET_DISK="/dev/nbd3"

# ③ EFI 分区与根分区的设备名（脚本会在此盘上新建第 1、2 分区）
#    nbd / NVMe / loop 这类"设备名以数字结尾"的盘，分区名要带 p：
#      /dev/nbd0p1、/dev/nbd0p2
#    普通 sda/sdb/vda 这类"以字母结尾"的盘才是 /dev/sdb1、/dev/sdb2
#    注意：nbd 写入分区表后内核常不自动生成分区节点，脚本里已加显式重读兜底
EFI_PART="/dev/nbd3p1"              # EFI 系统分区（FAT32，挂到 /boot/efi）
ROOT_PART="/dev/nbd3p2"             # 根分区（ext4，挂到 /）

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
    for tool in sgdisk partprobe blockdev mkfs.fat mkfs.ext4 unsquashfs blkid mount chroot; do
        command -v "$tool" >/dev/null 2>&1 || missing+=("$tool")
    done
    if ((${#missing[@]})); then
        die "缺少宿主工具：${missing[*]}"
        # Ubuntu 上补齐（partprobe 来自 parted，blockdev 来自 util-linux）：
        #   sudo apt install -y gdisk parted dosfstools e2fsprogs squashfs-tools util-linux
    fi

    # nbd 专项提示：确认是 qemu-nbd 正常连接（而不是残留的空节点）
    if [[ "$TARGET_DISK" == /dev/nbd* ]]; then
        log "检测到 nbd 设备，请确认它是用 'qemu-nbd -c $TARGET_DISK xxx.vdi'（不带 -N）连接的"
        [[ -r "/sys/block/${TARGET_DISK##*/}/pid" ]] || \
            warn "/sys/block/${TARGET_DISK##*/}/pid 不可读：qemu-nbd 可能未连接，请检查"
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

    # nbd / loop 这类设备，sgdisk 写完分区表后内核不一定自动生成分区节点
    # （普通 SATA 盘 partprobe 就够了）。依次尝试多种重读方式，最多等 5 秒。
    local i
    for i in 1 2 3 4 5; do
        partprobe "$TARGET_DISK" 2>/dev/null || true
        blockdev --rereadpt "$TARGET_DISK" 2>/dev/null || true
        udevadm settle 2>/dev/null || true
        [[ -b "$EFI_PART" && -b "$ROOT_PART" ]] && break
        sleep 1
    done
    [[ -b "$EFI_PART" && -b "$ROOT_PART" ]] || \
        die "分区设备 $EFI_PART / $ROOT_PART 仍未出现。nbd 设备请确认用 qemu-nbd -c（不带 -N）挂载，且 ③ 的分区名带 p"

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

    # 离线安装：grub / efibootmgr / dosfstools 已由包清单（packages.x86_64）
    # 预装进 rootfs（dosfstools 提供 mkfs.fat，供 ISO 内手动分区或 Calamares
    # 创建 FAT32 EFI 分区），无需 pacman 联网。这里只校验工具确实存在，缺失时
    # 给出明确提示。宿主侧格式化 EFI 分区所需的 mkfs.fat 见 check_tools()。
    for tool in grub-install grub-mkconfig mkinitcpio; do
        [[ -x "$ROOT_MOUNT/usr/bin/$tool" ]] || \
            die "rootfs 缺少 $tool：请用包含 grub/efibootmgr 的新包清单重新 make iso"
    done

    mount --bind /dev  "$ROOT_MOUNT/dev"
    mount --bind /proc "$ROOT_MOUNT/proc"
    mount --bind /sys  "$ROOT_MOUNT/sys"

    # heredoc 故意不加引号：需要外层展开 ${KERNEL_PARAMS_EXTRA}。
    # 其余给 chroot 内 bash / GRUB 用的 $ 变量必须写成 \$，
    # 否则外层 set -u 会把 $tool / $root / $prefix 当未绑定变量并中断。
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

echo "[chroot] 离线自包含检查：确认 grub / efibootmgr / mkinitcpio 都在 rootfs 中"
for tool in grub-install grub-mkconfig mkinitcpio; do
    command -v "\$tool" >/dev/null 2>&1 || {
        echo "[chroot] 缺少 \$tool，无法离线安装；请用含 grub/efibootmgr 的包清单重建 ISO" >&2
        exit 1
    }
done

echo "[chroot] 重建 initramfs"
mkinitcpio -p linux

echo "[chroot] 安装 UEFI GRUB（--removable 生成固件通用 fallback 路径）"
# 关键坑：VBox / 多数 UEFI 固件在没有 NVRAM 启动项时，只扫描 EFI/BOOT/BOOTX64.EFI。
# 原来的 --bootloader-id=arch-mini --no-nvram 只写 EFI/arch-mini/grubx64.efi，
# VDI 搬到 VBox 后固件找不到 fallback，报 "failed to load Boot0001 ... Not Found"。
# --removable 让 grub-install 把引导器装到 EFI/BOOT/BOOTX64.EFI，且不碰宿主 NVRAM
# （正适合要在宿主机上经 nbd 制作、再搬进虚拟机启动的磁盘镜像）。
grub-install --target=x86_64-efi --efi-directory=/boot/efi --removable --recheck

# 兜底：确保固件标准 fallback 文件确实存在（有些 grub 版本只生成 grubx64.efi）
if [[ ! -f /boot/efi/EFI/BOOT/BOOTX64.EFI && -f /boot/efi/EFI/BOOT/grubx64.efi ]]; then
    cp /boot/efi/EFI/BOOT/grubx64.efi /boot/efi/EFI/BOOT/BOOTX64.EFI
fi
[[ -f /boot/efi/EFI/BOOT/BOOTX64.EFI ]] || {
    echo "[chroot] 缺少 EFI/BOOT/BOOTX64.EFI，UEFI 固件将无法引导此磁盘" >&2
    exit 1
}
echo "[chroot] fallback 引导器已就绪：EFI/BOOT/BOOTX64.EFI"

sed -i 's/^#\?GRUB_CMDLINE_LINUX_DEFAULT=.*/GRUB_CMDLINE_LINUX_DEFAULT="${KERNEL_PARAMS_EXTRA}"/' /etc/default/grub
grub-mkconfig -o /boot/grub/grub.cfg

# 保险：--removable 通常会生成 EFI/BOOT/grub.cfg（BOOTX64.EFI 内嵌 prefix 指向它），
# 但个别 grub 版本只放引导器不放这个小配置；固件能加载 BOOTX64.EFI 却会掉进
# "grub rescue>"。按文件搜索定位根分区补建一个，不依赖分区 UUID。
if [[ ! -f /boot/efi/EFI/BOOT/grub.cfg ]]; then
    cat > /boot/efi/EFI/BOOT/grub.cfg <<'GRUBCFG'
search --no-floppy --file --set=root /boot/grub/grub.cfg
set prefix=(\$root)/boot/grub
configfile \$prefix/grub.cfg
GRUBCFG
    echo "[chroot] 已补建 EFI/BOOT/grub.cfg"
fi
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
    log "完成！后续步骤："
    log "  1. 卸载残留挂载：sudo umount -R $ROOT_MOUNT $ISO_MOUNT 2>/dev/null"
    log "  2. 断开 nbd：sudo qemu-nbd -d $TARGET_DISK"
    log "  3. 把这块 VDI 挂回目标虚拟机，移除 ISO 光驱，以 UEFI 启动"
    log "登录：root + 你设置的密码（若跳过则为空密码，请立即 passwd）。"
    log "提示：若需 BIOS 启动，把 grub-install 改为 --target=i386-pc 并去掉 --efi-directory。"
}

main "$@"
