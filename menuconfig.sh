#!/bin/bash
# TUI: toggles for optional build behaviour.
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

choices=$(whiptail --title "arch-mini menuconfig" --checklist "Build options (space to toggle):" 14 70 2 \
    "KEEP_DOWNLOADED_PKGS" "Keep pacman package cache between builds" \
    "$(get_val KEEP_DOWNLOADED_PKGS)" "optional" 3>&1 1>&2 2>&3) || exit 0

if echo "$choices" | grep -q KEEP_DOWNLOADED_PKGS; then
    set_val KEEP_DOWNLOADED_PKGS 1
else
    set_val KEEP_DOWNLOADED_PKGS 0
fi
judge "Save build options"
