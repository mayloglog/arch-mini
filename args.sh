#!/bin/bash

#=================================================
#           PLEASE READ THIS BEFORE EDITING
#=================================================
# Build configuration for a minimal Arch-family Live base intended for further
# customization (make chroot -> customize -> make iso). Sourced by build.sh;
# never execute it directly. Use `make customize` or edit by hand.

SCRIPT_DIR="$(dirname "$(readlink -f "$0")")"
export SCRIPT_DIR

# Deterministic, English-only build output.
export LC_ALL=C
export LANG=C.UTF-8
export LANGUAGE=en_US:en

#==========================
# Distribution profile
#==========================
# Selects profiles/<TARGET_DISTRO>/ (archlinux or manjaro).
export TARGET_DISTRO="${TARGET_DISTRO:-archlinux}"

# Manjaro repository branch. Only used when TARGET_DISTRO=manjaro; ignored for
# Arch Linux (which has no equivalent branch concept). Valid values:
#   stable   - tested snapshot, default and recommended
#   testing  - newer Manjaro packages, less tested
#   unstable - synced with Arch several times a day, bleeding edge
# It drives the /manjaro/<branch>/$repo/$arch mirror paths in the build-time
# mirrorlist, the installed rootfs mirrorlist, and the in-chroot mirror sort.
# The branch is pinned locally (no network) via a local sed on the mirrorlist
# and /etc/pacman-mirrors.conf.
# Select it in `make customize` after choosing the manjaro profile.
export MANJARO_BRANCH="${MANJARO_BRANCH:-stable}"

#==========================
# SSH access / root password
#==========================
# 1 (y, default): install openssh, enable sshd at boot, allow root password
#   login and set the root password to "root" -- a freshly booted ISO is
#   SSH-reachable out of the box (mods/02-ssh-mod).
# 0 (n): no SSH setup and no root password: openssh is left out of the package
#   list, sshd is not enabled, and root keeps the empty password set by
#   mods/01-base-mod for console login (PAM nullok). The ISO is console-only.
# Selected in `make customize`; passed into the chroot by build.sh via ssh.conf.
export ENABLE_SSH="${ENABLE_SSH:-1}"

# Lowercase system name (used for ISO file name and hostname).
export TARGET_NAME="${TARGET_NAME:-arch-base}"

# Human-readable system name shown in the boot menu and ISO metadata.
export TARGET_BUSINESS_NAME="${TARGET_BUSINESS_NAME:-Arch Linux Base}"

#==========================
# Live system languages
#==========================
# Space-separated UTF-8 locales enabled in the Live rootfs. The first locale
# becomes /etc/locale.conf LANG (default English). Use `make customize` to
# select multiple languages; CI passes a single locale via workflow input.
export LANGUAGES="${LANGUAGES:-en_US.UTF-8}"

# Extra kernel command line parameters injected into every bootloader menu via
# the %KERNEL_PARAMS% placeholder. Default raises the Live CoW overlay from
# archiso's 256M default to 4G (ArchWiki recommendation), so packages can be
# installed in the Live session without running out of space. Override with an
# environment variable (e.g. KERNEL_PARAMS="cow_spacesize=2G quiet").
export KERNEL_PARAMS="${KERNEL_PARAMS:-cow_spacesize=4G}"

# Version string for the generated ISO.
export TARGET_BUILD_VERSION="${TARGET_BUILD_VERSION:-1.0.0}"

# Target architecture: x86_64 or aarch64. Must match a packages.<arch> file.
export TARGET_ARCH="${TARGET_ARCH:-$(uname -m 2>/dev/null || printf 'x86_64')}"

# ISO 9660 volume label. Uppercase letters, digits and underscores only,
# max 32 characters. Kept short for syslinux/grub template substitution.
export ISO_LABEL="${ISO_LABEL:-ARCH_MINI}"

#==========================
# Downloaded package cache
#==========================
# Set to 1 to keep downloaded .pacman packages between builds. LOCAL BUILDS
# ONLY: ./pacman-cache is bind-mounted onto the chroot's /var/cache/pacman,
# and pacstrap uses a temporary pacman.conf pointing CacheDir at
# ./pacman-cache/pkg, so every download lands there directly. Packages already
# inside the rootfs are moved out before the bind (one copy on disk, never
# overwritten), and the cache is excluded from the ISO squashfs. CI sets CI=1
# and keeps the original host-cache behaviour (fresh cache on every runner).
export KEEP_DOWNLOADED_PKGS="${KEEP_DOWNLOADED_PKGS:-1}"
export PACMAN_CACHE_DIR="$SCRIPT_DIR/pacman-cache"

# A flaky mirror can time out on a single .sig and roll back the whole
# pacstrap transaction. Retry a few times; cached packages are reused on each
# attempt, so a retry only re-fetches what actually failed. Set to 1 to disable.
export PACSTRAP_RETRIES="${PACSTRAP_RETRIES:-3}"

#==========================
# pacman mirror benchmarking
#==========================
# Mirrors are ranked from INSIDE the built rootfs (after pacstrap, before
# mods), so the shipped system and any in-chroot pacman calls use the fastest
# mirrors. Arch uses `reflector`; Manjaro uses `pacman-mirrors`, so each distro
# keeps its own repo layout (mixing them would point the system at wrong repos).
# MIRROR_REGION: country filter for the in-chroot ranker. "China" (default),
# "all" (no country filter), or a comma-separated country list from Custom in
# `make customize`.
export MIRROR_REGION="${MIRROR_REGION:-China}"
# Set to 0 to skip in-chroot benchmarking and keep the profile mirrorlist.
export MIRROR_RANK="${MIRROR_RANK:-1}"

#==========================
# SquashFS compression
#==========================
# xz    - highest ratio, slowest (default)
# zstd  - fast with a good ratio
# gzip  - widest compatibility
# lzo   - fastest, larger image
export SQUASHFS_COMPRESSION="${SQUASHFS_COMPRESSION:-xz}"

# Build timestamp used in the ISO file name.
export BUILD_DATE="${BUILD_DATE:-$(date +%y%m%d%H%M)}"

#==========================
# Derived paths (do not edit)
#==========================
# The live rootfs is built and customized here; make iso repacks it.
export BUILD_ROOT="$SCRIPT_DIR/new_building_os"
export WORK_DIR="$SCRIPT_DIR/work"
export DIST_DIR="$SCRIPT_DIR/dist"
export PROFILE_DIR="$SCRIPT_DIR/profiles/$TARGET_DISTRO"
export MODS_DIR="$SCRIPT_DIR/mods"
