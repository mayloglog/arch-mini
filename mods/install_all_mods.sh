#!/bin/bash
# Executed inside the chroot by build.sh. Modules run in numeric order.
set -u
export DEBIAN_FRONTEND=noninteractive

SCRIPT_DIR="$(dirname "$(readlink -f "$0")")"

for d in "$SCRIPT_DIR"/*-mod; do
    [[ -d "$d" ]] || continue
    install_script="$d/install.sh"
    [[ -f "$install_script" ]] || continue
    chmod +x "$install_script"
    printf '\n=== Running mod: %s ===\n' "$(basename "$d")"
    bash "$install_script" || {
        printf '[FAILED] mod %s failed\n' "$(basename "$d")" >&2
        exit 1
    }
done

printf '\n[  OK  ] All mods applied.\n'
