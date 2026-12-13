#!/usr/bin/env bash
# archiso profile definition — Arch Linux base
# Format per docs/README.profile.rst (see docs/PITFALLS.zh-CN.md).

iso_name="arch-base"
iso_label="ARCH_MINI"
iso_publisher="arch-mini <https://github.com/mayloglog/arch-mini>"
iso_application="Arch Linux Live base"
iso_version="1.0.0"
install_dir="arch"
buildmodes=('iso')
bootmodes=('bios.syslinux' 'uefi.grub')
arch="x86_64"
packages="packages.x86_64"
bootstrap_packages="bootstrap_packages.x86_64"
pacman_conf="pacman.conf"
airootfs_image_type="squashfs"
airootfs_image_tool_options=('-comp' 'zstd' '-b' '1M')

# Kernel command line used by %KERNEL_PARAMS% in bootloader templates.
kernel_params_x86_64=""

# Files that need explicit ownership/mode (airootfs overlay forces 644/755).
declare -A file_permissions=(
  ["/etc/shadow"]="0:0:400"
  ["/etc/gshadow"]="0:0:400"
  ["/etc/sudoers.d"]="0:0:440"
)
