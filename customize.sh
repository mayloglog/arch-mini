#!/bin/bash
# TUI: edit the core identity values in args.sh.
set -u
SCRIPT_DIR="$(dirname "$(readlink -f "$0")")"
cd "$SCRIPT_DIR" || exit 1
source ./shared.sh

ARGS="$SCRIPT_DIR/args.sh"
# Read the saved value from args.sh as a shell would: the file stores defaults
# like "${ISO_LABEL:-ARCH_MINI}", so plain grep/sed would show that expression
# literally in whiptail and fail validation. Source in a subshell with the key
# unset so "${KEY:-default}" resolves to its default instead of an env override.
get_val() { ( unset "$1"; source "$ARGS" >/dev/null 2>&1; printf '%s' "${!1}" ); }
set_val() {
    local key="$1" val="$2" file_tmp="$ARGS.tmp"
    awk -v key="$key" -v val="$val" '
      $0 ~ "^export " key "=" && !done { print "export " key "=\"" val "\""; done=1; next }
      { print }
    ' "$ARGS" > "$file_tmp" && mv "$file_tmp" "$ARGS"
}

command -v whiptail >/dev/null || { print_error "whiptail is required (make bootstrap)"; exit 1; }

distro=$(whiptail --title "arch-mini customize" --menu "Target distribution:" 14 60 2 \
    "archlinux" "Arch Linux (official repos)" \
    "manjaro" "Manjaro (stable/testing/unstable)" 3>&1 1>&2 2>&3) || exit 0

# Manjaro repository branch. Manjaro ships three official branches that hold
# different package snapshots (stable -> tested, testing -> newer, unstable ->
# synced with Arch several times a day). Arch Linux has no such concept, so
# only ask when the manjaro profile was chosen.
if [[ "$distro" == "manjaro" ]]; then
    branch=$(whiptail --title "arch-mini customize" --menu "Manjaro branch:" 14 64 3 \
        "stable" "tested snapshot (default, recommended)" \
        "testing" "newer Manjaro packages, less tested" \
        "unstable" "bleeding edge, synced with Arch daily" 3>&1 1>&2 2>&3) || exit 0
    set_val MANJARO_BRANCH "$branch"
else
    # Keep args.sh tidy: a previously selected branch is irrelevant for Arch.
    branch="(n/a)"
fi
name=$(whiptail --title "arch-mini customize" --inputbox "Lowercase system name:" 10 60 "$(get_val TARGET_NAME)" 3>&1 1>&2 2>&3) || exit 0
bname=$(whiptail --title "arch-mini customize" --inputbox "Human-readable name:" 10 60 "$(get_val TARGET_BUSINESS_NAME)" 3>&1 1>&2 2>&3) || exit 0
ver=$(whiptail --title "arch-mini customize" --inputbox "ISO version:" 10 60 "$(get_val TARGET_BUILD_VERSION)" 3>&1 1>&2 2>&3) || exit 0
label=$(whiptail --title "arch-mini customize" --inputbox "ISO label (uppercase, <=32 chars):" 10 60 "$(get_val ISO_LABEL)" 3>&1 1>&2 2>&3) || exit 0
comp=$(whiptail --title "arch-mini customize" --menu "SquashFS compression:" 14 60 4 \
    "xz" "highest ratio, slowest (default)" \
    "zstd" "fast, good ratio" \
    "gzip" "widest compatibility" \
    "lzo" "fastest, larger" 3>&1 1>&2 2>&3) || exit 0

# SSH access + root password. y (default) installs openssh, enables sshd at
# boot and sets root/root so the ISO is SSH-reachable immediately; n skips all
# of that and leaves root's password empty (console-only Live system).
ssh_yn=$(whiptail --title "arch-mini customize" --menu "Auto-install SSH (reachable out of the box)?" 14 66 2 \
    "y" "yes: openssh + sshd on boot, root password = root (default)" \
    "n" "no: no SSH, root password empty (console only)" 3>&1 1>&2 2>&3) || exit 0
case "$ssh_yn" in
    y) enable_ssh=1 ;;
    n) enable_ssh=0 ;;
    *) print_error "Invalid SSH choice"; exit 1 ;;
esac

# Mirror region. Stored as MIRROR_REGION and used by the in-chroot speed test:
#   archlinux -> reflector --country <region>   (any country name in Arch's mirror status)
#   manjaro   -> pacman-mirrors -c <region>     (comma-separated countries, or "all")
# "all" means no country filter (rank every reachable mirror). Custom is a
# free-text country list so both tools stay usable outside the preset regions.
region=$(whiptail --title "arch-mini customize" --menu "Mirror region for speed test:" 15 62 4 \
    "China" "Chinese mirrors (default)" \
    "all" "All countries, pick fastest" \
    "Asia" "Asian mirrors" \
    "Custom" "Type country name(s) yourself" 3>&1 1>&2 2>&3) || exit 0
if [[ "$region" == "Custom" ]]; then
    region=$(whiptail --title "arch-mini customize" --inputbox \
        "Country name(s), comma-separated (Arch: China; Manjaro: China,Germany; all):" \
        10 68 "$(get_val MIRROR_REGION)" 3>&1 1>&2 2>&3) || exit 0
fi
[[ -n "$region" ]] || { print_error "Mirror region cannot be empty"; exit 1; }

# Multi-select languages. The first selected locale becomes the Live default.
langs=$(whiptail --title "arch-mini customize" --checklist \
    "Select languages to enable in the Live system (SPACE to toggle):" 20 72 10 \
    "en_US.UTF-8" "English (default)" ON \
    "zh_CN.UTF-8" "Chinese (Simplified)" OFF \
    "zh_TW.UTF-8" "Chinese (Traditional)" OFF \
    "ja_JP.UTF-8" "Japanese" OFF \
    "ko_KR.UTF-8" "Korean" OFF \
    "de_DE.UTF-8" "German" OFF \
    "fr_FR.UTF-8" "French" OFF \
    "es_ES.UTF-8" "Spanish" OFF \
    "ru_RU.UTF-8" "Russian" OFF \
    "pt_BR.UTF-8" "Portuguese (Brazil)" OFF 3>&1 1>&2 2>&3) || exit 0
langs=$(printf '%s' "$langs" | tr -d '"')
[[ -n "$langs" ]] || { print_error "Select at least one language"; exit 1; }

[[ "$label" =~ ^[A-Z0-9_]{1,32}$ ]] || { print_error "Invalid ISO label"; exit 1; }

set_val TARGET_DISTRO "$distro"
set_val TARGET_NAME "$name"
set_val TARGET_BUSINESS_NAME "$bname"
set_val TARGET_BUILD_VERSION "$ver"
set_val ISO_LABEL "$label"
set_val SQUASHFS_COMPRESSION "$comp"
set_val ENABLE_SSH "$enable_ssh"
set_val MIRROR_REGION "$region"
set_val LANGUAGES "$langs"
judge "Save configuration to args.sh"
[[ "$enable_ssh" == "1" ]] && ssh_desc="SSH=yes (root/root)" || ssh_desc="SSH=no (root empty)"
if [[ "$distro" == "manjaro" ]]; then
    print_info "Profile: $distro ($branch) | ISO: $name-$ver | compression: $comp | mirror region: $region | languages: $langs | $ssh_desc"
else
    print_info "Profile: $distro | ISO: $name-$ver | compression: $comp | mirror region: $region | languages: $langs | $ssh_desc"
fi
