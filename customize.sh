#!/bin/bash
# TUI: edit the core identity values in args.sh.
set -u
SCRIPT_DIR="$(dirname "$(readlink -f "$0")")"
cd "$SCRIPT_DIR" || exit 1
source ./shared.sh

ARGS="$SCRIPT_DIR/args.sh"
get_val() { grep -E "^export $1=" "$ARGS" | tail -1 | sed -E 's/^[^=]*=//; s/^"//; s/"$//'; }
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
    "manjaro" "Manjaro (stable branches)" 3>&1 1>&2 2>&3) || exit 0
name=$(whiptail --title "arch-mini customize" --inputbox "Lowercase system name:" 10 60 "$(get_val TARGET_NAME)" 3>&1 1>&2 2>&3) || exit 0
bname=$(whiptail --title "arch-mini customize" --inputbox "Human-readable name:" 10 60 "$(get_val TARGET_BUSINESS_NAME)" 3>&1 1>&2 2>&3) || exit 0
ver=$(whiptail --title "arch-mini customize" --inputbox "ISO version:" 10 60 "$(get_val TARGET_BUILD_VERSION)" 3>&1 1>&2 2>&3) || exit 0
label=$(whiptail --title "arch-mini customize" --inputbox "ISO label (uppercase, <=32 chars):" 10 60 "$(get_val ISO_LABEL)" 3>&1 1>&2 2>&3) || exit 0
comp=$(whiptail --title "arch-mini customize" --menu "SquashFS compression:" 14 60 4 \
    "zstd" "fast, good ratio (default)" \
    "xz" "highest ratio, slowest" \
    "gzip" "widest compatibility" \
    "lzo" "fastest, larger" 3>&1 1>&2 2>&3) || exit 0

[[ "$label" =~ ^[A-Z0-9_]{1,32}$ ]] || { print_error "Invalid ISO label"; exit 1; }

set_val TARGET_DISTRO "$distro"
set_val TARGET_NAME "$name"
set_val TARGET_BUSINESS_NAME "$bname"
set_val TARGET_BUILD_VERSION "$ver"
set_val ISO_LABEL "$label"
set_val SQUASHFS_COMPRESSION "$comp"
judge "Save configuration to args.sh"
print_info "Profile: $distro | ISO: $name-$ver | compression: $comp"
