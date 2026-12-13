#!/usr/bin/env bash
# archiso profile definition — Manjaro base
iso_name="manjaro-base"
iso_label="MANJARO_MINI"
iso_publisher="arch-mini <https://github.com/mayloglog/arch-mini>"
iso_application="Manjaro Live base"
iso_version="1.0.0"
install_dir="manjaro"
buildmodes=('iso')
bootmodes=('bios.syslinux' 'uefi.grub')
arch="x86_64"
packages="packages.x86_64"
bootstrap_packages="bootstrap_packages.x86_64"
pacman_conf="pacman.conf"
airootfs_image_type="squashfs"
airootfs_image_tool_options=('-comp' 'zstd' '-b' '1M')
kernel_params_x86_64=""
declare -A file_permissions=(
  ["/etc/shadow"]="0:0:400"
  ["/etc/gshadow"]="0:0:400"
)
